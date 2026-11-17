/// Account-owned Supabase relay backend for Connect's remote transport.
///
/// The relay identity is the signed-in Spotilark account, not an anonymous
/// session. The PC owns one channel per (account, PC device); a phone redeems a
/// short-lived, single-use pairing token into a `pending` membership and the PC
/// approves it. Only `active` members pass the database policies that guard the
/// private Realtime topic, so this file stores no long-lived secret at all.
///
/// The account layer owns the [SupabaseClient] and its auth subscription. This
/// file only borrows the client through [AccountGateway.client] and never
/// disposes it.
///
/// This file is pure Dart (no Flutter widgets): it runs on Windows and Android
/// and can be exercised without a camera or a LAN socket.
library;

import 'package:supabase/supabase.dart';

import '../../../core/auth/account_gateway.dart';
import '../domain/connect_relay_models.dart';
import 'connect_store.dart';

/// A relay failure with a message safe to show in the Connect UI.
class ConnectRelayException implements Exception {
  const ConnectRelayException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The relay operations the transports and controllers depend on.
///
/// Kept free of Supabase types so tests can fake it without a network or an
/// account. The concrete [ConnectRelay] is the only implementation in the app.
abstract interface class ConnectRelayApi {
  /// Whether this build has account/Supabase configuration.
  bool get isConfigured;

  /// Stable per-install device id used for LAN pairing and relay membership.
  Future<String> deviceId();

  /// Loads the PC's channel or creates/reuses the one for this account.
  Future<ConnectRelayChannel> ensureHostChannel({
    required String deviceId,
    required String displayName,
  });

  /// Mints a 10-minute, single-use token for the pairing QR.
  Future<String> createPairingToken(ConnectRelayChannel channel);

  /// Redeems a QR token into a pending membership for this account/device.
  Future<ConnectRelayChannel> redeemPairing({
    required String token,
    required String deviceId,
    required String displayName,
  });

  /// This device's membership status on [channel], or null when it has none.
  Future<String?> memberStatus(ConnectRelayChannel channel, String deviceId);

  /// Every membership row the current account may read.
  Future<List<ConnectRelayMember>> listMembers(ConnectRelayChannel channel);

  /// Approves a pending phone.
  Future<void> approveMember(ConnectRelayChannel channel, String deviceId);

  /// Marks a pending phone blocked.
  Future<void> denyMember(ConnectRelayChannel channel, String deviceId);

  /// Deletes one member row (owner unpair). May throw.
  Future<void> removeMember(ConnectRelayChannel channel, String deviceId);

  /// Deletes this phone's own member row (best effort).
  Future<void> leaveChannel(ConnectRelayChannel channel, String deviceId);

  /// Releases this service's resources. Never disposes the account gateway.
  void dispose();
}

/// Talks to the `connect_relay_*` RPCs and tables of a signed-in account.
class ConnectRelay implements ConnectRelayApi {
  ConnectRelay({
    required AccountGateway account,
    required this.store,
    required String platform,
  }) : _account = account,
       _platform = platform;

  final AccountGateway _account;

  /// Persistence for this install's device id and relay host channel.
  ///
  /// Public so the relay host transport can keep its paired-device list in the
  /// same place without opening a second store.
  final ConnectStore store;

  final String _platform;
  bool _disposed = false;

  @override
  bool get isConfigured => _account.isConfigured;

  /// The signed-in account's Supabase client.
  ///
  /// Throws a friendly [ConnectRelayException] when the build has no account
  /// configuration or nobody is signed in. The client itself is owned by the
  /// account gateway; callers must not dispose it.
  Future<SupabaseClient> client() async {
    if (_disposed) throw const ConnectRelayException('Relay is closed.');
    try {
      return await _account.client();
    } on AccountException {
      throw const ConnectRelayException('Sign in to use remote control.');
    }
  }

  @override
  Future<String> deviceId() => store.deviceId();

  @override
  Future<ConnectRelayChannel> ensureHostChannel({
    required String deviceId,
    required String displayName,
  }) {
    return _guard((client) async {
      final user = _account.currentUser;
      if (user == null) {
        throw const ConnectRelayException('Sign in to use remote control.');
      }

      final saved = await store.loadRelayHostChannel();
      if (saved != null &&
          saved.isValid &&
          saved.ownerId == user.id &&
          saved.hostDeviceId == deviceId) {
        // Only reuse the stored channel when it still belongs to this account
        // and still exists in the database (project reset, manual revoke).
        final row = await client
            .from('connect_relay_channels')
            .select('id')
            .eq('id', saved.channelId)
            .maybeSingle();
        if (row != null) {
          await _ensureHostMember(
            client,
            channel: saved,
            deviceId: deviceId,
            displayName: displayName,
          );
          return saved;
        }
      }

      final raw = await client.rpc(
        'connect_relay_create_channel',
        params: {
          'p_device_id': deviceId,
          'p_display_name': displayName,
          'p_platform': _platform,
        },
      );
      if (raw is! String || !connectRelayUuidPattern.hasMatch(raw)) {
        throw const ConnectRelayException(
          'The relay did not return a usable channel. Try again.',
        );
      }

      final channel = ConnectRelayChannel(
        channelId: raw,
        ownerId: user.id,
        hostDeviceId: deviceId,
      );
      await store.saveRelayHostChannel(channel);
      // The create RPC already upserts the host row; this repairs channels
      // created before the host-member rule existed. Best effort.
      await _ensureHostMember(
        client,
        channel: channel,
        deviceId: deviceId,
        displayName: displayName,
      );
      return channel;
    });
  }

  Future<void> _ensureHostMember(
    SupabaseClient client, {
    required ConnectRelayChannel channel,
    required String deviceId,
    required String displayName,
  }) async {
    try {
      await client.rpc(
        'connect_relay_ensure_host_member',
        params: {
          'p_channel_id': channel.channelId,
          'p_device_id': deviceId,
          'p_display_name': displayName,
          'p_platform': _platform,
        },
      );
    } catch (_) {
      // The channel is still usable; the host row is retried on the next start.
    }
  }

  @override
  Future<String> createPairingToken(ConnectRelayChannel channel) async {
    final token = await _guard(
      (client) => client.rpc(
        'connect_relay_create_pairing',
        params: {'p_channel_id': channel.channelId},
      ),
    );
    if (token is! String || !connectRelayPairingTokenPattern.hasMatch(token)) {
      throw const ConnectRelayException(
        'The relay did not return a usable pairing code. Try again.',
      );
    }
    return token;
  }

  @override
  Future<ConnectRelayChannel> redeemPairing({
    required String token,
    required String deviceId,
    required String displayName,
  }) {
    return _guard((client) async {
      final raw = await client.rpc(
        'connect_relay_redeem_pairing',
        params: {
          'p_token': token,
          'p_device_id': deviceId,
          'p_display_name': displayName,
          'p_platform': _platform,
        },
      );
      if (raw is! String || !connectRelayUuidPattern.hasMatch(raw)) {
        throw const ConnectRelayException(
          'This remote code did not return a PC. Scan a fresh QR code on the '
          'PC and try again.',
        );
      }
      return ConnectRelayChannel(
        channelId: raw,
        ownerId: _account.currentUser?.id,
      );
    });
  }

  @override
  Future<String?> memberStatus(ConnectRelayChannel channel, String deviceId) {
    return _guard((client) async {
      final row = await client
          .from('connect_relay_members')
          .select('status')
          .eq('channel_id', channel.channelId)
          .eq('device_id', deviceId)
          .maybeSingle();
      if (row == null) return null;
      final status = row['status'];
      return status is String && status.isNotEmpty ? status : null;
    });
  }

  @override
  Future<List<ConnectRelayMember>> listMembers(ConnectRelayChannel channel) {
    return _guard((client) async {
      final rows = await client
          .from('connect_relay_members')
          .select(
            'device_id, user_id, email, display_name, platform, role, status',
          )
          .eq('channel_id', channel.channelId);
      return [
        for (final row in rows)
          ConnectRelayMember.fromJson(row.cast<String, dynamic>()),
      ];
    });
  }

  @override
  Future<void> approveMember(ConnectRelayChannel channel, String deviceId) {
    return _setMemberAllowed(channel, deviceId, allow: true);
  }

  @override
  Future<void> denyMember(ConnectRelayChannel channel, String deviceId) {
    return _setMemberAllowed(channel, deviceId, allow: false);
  }

  Future<void> _setMemberAllowed(
    ConnectRelayChannel channel,
    String deviceId, {
    required bool allow,
  }) {
    return _guard((client) async {
      await client.rpc(
        'connect_relay_approve_member',
        params: {
          'p_channel_id': channel.channelId,
          'p_device_id': deviceId,
          'p_allow': allow,
        },
      );
    });
  }

  @override
  Future<void> removeMember(ConnectRelayChannel channel, String deviceId) {
    return _deleteMember(channel, deviceId);
  }

  @override
  Future<void> leaveChannel(
    ConnectRelayChannel channel,
    String deviceId,
  ) async {
    try {
      await _deleteMember(channel, deviceId);
    } catch (_) {
      // Unpairing is best effort: the local pairing is cleared regardless.
    }
  }

  Future<void> _deleteMember(ConnectRelayChannel channel, String deviceId) {
    return _guard((client) async {
      await client
          .from('connect_relay_members')
          .delete()
          .eq('channel_id', channel.channelId)
          .eq('device_id', deviceId);
    });
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    // The account gateway owns the Supabase client and its auth subscription.
  }

  Future<T> _guard<T>(Future<T> Function(SupabaseClient client) action) async {
    final client = await this.client();
    try {
      return await action(client);
    } on ConnectRelayException {
      rethrow;
    } on PostgrestException catch (error) {
      throw ConnectRelayException(_friendlyError(error.message));
    } on AuthException catch (error) {
      throw ConnectRelayException(_friendlyError(error.message));
    } on AccountException {
      throw const ConnectRelayException('Sign in to use remote control.');
    }
  }

  /// Maps database/RPC failures to text the Connect UI can show.
  ///
  /// The migration prefixes every raised message with `connect_relay_...`; the
  /// substrings below are the stable part. Raw SQL detail never reaches the UI.
  static String _friendlyError(String raw) {
    final lower = raw.toLowerCase();

    if (lower.contains('not signed in') ||
        lower.contains('jwt') ||
        lower.contains('unauthori') ||
        lower.contains('permission denied')) {
      return 'Sign in to use remote control.';
    }
    if (lower.contains('different account') || lower.contains('not owner')) {
      return 'This remote code belongs to a different account. Sign in with '
          'the account used on the PC.';
    }
    if (lower.contains('blocked') || lower.contains('denied')) {
      return 'The PC denied this phone.';
    }
    if (lower.contains('channel is full')) {
      return 'This PC has reached its remote-device limit. Unpair a phone on '
          'the PC and try again.';
    }
    if (lower.contains('expired') ||
        lower.contains('used') ||
        lower.contains('invalid')) {
      return 'This remote code has expired or was already used. Scan a fresh '
          'QR code on the PC.';
    }
    if (lower.contains('unknown channel')) {
      return 'This remote code is no longer valid. Scan a fresh QR code on '
          'the PC.';
    }
    if (lower.contains('member not found') || lower.contains('removed')) {
      return 'The PC removed this phone from remote control. Pair again.';
    }
    if (lower.contains('channel limit')) {
      return 'This account has reached its PC limit for remote control.';
    }
    if (lower.contains('cannot deny the host')) {
      return 'The PC that hosts the relay cannot be denied.';
    }
    if (lower.contains('device id is required')) {
      return 'This device could not identify itself. Restart Spotilark and try '
          'again.';
    }
    return 'Remote control is unavailable right now. Try again in a moment.';
  }
}
