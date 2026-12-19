/// Supabase Realtime relay for cross-network live rooms.
///
/// Mirrors the Connect relay pattern but scoped to the `live:<roomId>` topic.
/// Keeps ConnectRelayApi untouched per the task requirements.
library;

import 'dart:async';

import 'package:supabase/supabase.dart';

import '../../../core/auth/account_gateway.dart';
import '../domain/connect_protocol.dart';
import 'connect_store.dart';

/// A live room invite code + room id pair returned by create.
class LiveRoomCreateResult {
  const LiveRoomCreateResult({
    required this.roomId,
    required this.code,
  });

  final String roomId;
  final String code;
}

/// A live room row (for browse list).
class LiveRoomListItem {
  const LiveRoomListItem({
    required this.roomId,
    required this.code,
    required this.name,
    required this.hostUserId,
    required this.createdAt,
    required this.hostName,
    required this.guestCount,
  });

  final String roomId;
  final String code;
  final String name;
  final String hostUserId;
  final DateTime createdAt;
  final String hostName;
  final int guestCount;
}

/// Error with a message safe to show in the Live UI.
class LiveRoomRelayException implements Exception {
  const LiveRoomRelayException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Operations the Live host/guest controllers depend on.
///
/// Kept free of Supabase types so tests can fake it without a network or an
/// account. The concrete [LiveRoomRelay] is the only implementation in the app.
abstract interface class LiveRoomRelayApi {
  /// Whether this build has account/Supabase configuration.
  bool get isConfigured;

  /// Stable per-install device id used for join attempts.
  Future<String> deviceId();

  /// Creates a new live room. Returns roomId and the 43-char invite code.
  Future<LiveRoomCreateResult> createRoom({
    required String name,
    required bool isPrivate,
  });

  /// Fetches the room row (to learn the invite code after create).
  Future<LiveRoomListItem?> fetchRoom(String roomId);

  /// Joins a room by invite code. Returns the room id.
  Future<String> joinRoom({
    required String code,
    required String deviceId,
  });

  /// Leaves a room (best effort).
  Future<void> leaveRoom(String roomId);

  /// Kicks a guest from a room (host only).
  Future<void> kickGuest(String roomId, String guestUserId);

  /// Ends a room (host only).
  Future<void> endRoom(String roomId);

  /// Sends a heartbeat for the caller in this room.
  Future<void> heartbeat(String roomId);

  /// Subscribes to the private `live:<roomId>` topic and completes once the
  /// channel is joined, so the first [sendFrame] cannot race the subscription.
  /// The returned broadcast stream emits envelopes `{from, to?, frame}`.
  Future<Stream<Map<String, dynamic>>> subscribe(String roomId);

  /// Sends a broadcast frame on the `live:<roomId>` topic.
  /// Envelope: {from, to?, frame}.
  Future<void> sendFrame({
    required String roomId,
    required String from,
    String? to,
    required Map<String, dynamic> frame,
  });

  /// Sends a kick event on the topic directed at [guestUserId], carrying a
  /// `roomClosed` (reason `kicked`) frame so the guest leaves immediately.
  Future<void> sendKick(String roomId, String guestUserId);

  /// Unsubscribes from the topic.
  Future<void> unsubscribe(String roomId);

  /// Lists open public rooms for the "Live now" section.
  Future<List<LiveRoomListItem>> browseRooms();

  /// Releases this service's resources.
  void dispose();
}

/// Concrete Supabase implementation of [LiveRoomRelayApi].
class LiveRoomRelay implements LiveRoomRelayApi {
  LiveRoomRelay({
    required AccountGateway account,
    required this.store,
  }) : _account = account;

  final AccountGateway _account;
  final ConnectStore store;

  SupabaseClient? _cachedClient;
  final Map<String, RealtimeChannel> _topics = <String, RealtimeChannel>{};
  final Map<String, StreamController<Map<String, dynamic>>> _controllers =
      <String, StreamController<Map<String, dynamic>>>{};
  bool _disposed = false;

  @override
  bool get isConfigured => _account.isConfigured;

  /// The signed-in account's Supabase client.
  Future<SupabaseClient> _getClient() async {
    if (_disposed) throw const LiveRoomRelayException('Relay is closed.');
    final cached = _cachedClient;
    if (cached != null) return cached;
    try {
      final client = await _account.client();
      _cachedClient = client;
      return client;
    } on AccountException {
      throw const LiveRoomRelayException('Sign in to use live rooms.');
    }
  }

  @override
  Future<String> deviceId() => store.deviceId();

  @override
  Future<LiveRoomCreateResult> createRoom({
    required String name,
    required bool isPrivate,
  }) async {
    final client = await _getClient();
    final roomId = await client.rpc('live_room_create', params: {
      'p_name': name,
      'p_is_private': isPrivate,
    });
    if (roomId is! String) {
      throw const LiveRoomRelayException(
        'The relay did not return a usable room. Try again.',
      );
    }
    // Fetch the row to get the invite code (create only returns uuid).
    final room = await fetchRoom(roomId);
    if (room == null) {
      throw const LiveRoomRelayException(
        'The room was created but could not be read. Try again.',
      );
    }
    return LiveRoomCreateResult(roomId: roomId, code: room.code);
  }

  @override
  Future<LiveRoomListItem?> fetchRoom(String roomId) async {
    final client = await _getClient();
    final row = await client
        .from('live_rooms')
        .select('id, code, name, host_user_id, created_at')
        .eq('id', roomId)
        .maybeSingle();
    if (row == null) return null;

    // Host display name: the host passes its device name as the room name on
    // create, which is readable through RLS without touching auth.users.
    final hostName = (row['name'] as String?) ?? '';

    // Guest count (best effort; the function is entitled for signed-in users).
    int guestCount = 0;
    try {
      final countRow = await client.rpc('live_room_guest_count', params: {
        'p_room_id': roomId,
      });
      guestCount = (countRow as num?)?.toInt() ?? 0;
    } catch (_) {
      // Non-fatal.
    }

    return LiveRoomListItem(
      roomId: row['id'] as String,
      code: row['code'] as String,
      name: hostName,
      hostUserId: row['host_user_id'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      hostName: hostName,
      guestCount: guestCount,
    );
  }

  @override
  Future<String> joinRoom({
    required String code,
    required String deviceId,
  }) async {
    final client = await _getClient();
    final roomId = await client.rpc('live_room_join', params: {
      'p_code': code,
      'p_device_id': deviceId,
    });
    if (roomId is! String) {
      throw const LiveRoomRelayException(
        'The relay did not return a usable room. Try again.',
      );
    }
    return roomId;
  }

  @override
  Future<void> leaveRoom(String roomId) async {
    final client = await _getClient();
    try {
      await client.rpc('live_room_leave', params: {'p_room_id': roomId});
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> kickGuest(String roomId, String guestUserId) async {
    final client = await _getClient();
    await client.rpc('live_room_kick', params: {
      'p_room_id': roomId,
      'p_guest_user_id': guestUserId,
    });
  }

  @override
  Future<void> endRoom(String roomId) async {
    final client = await _getClient();
    try {
      await client.rpc('live_room_end', params: {'p_room_id': roomId});
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> heartbeat(String roomId) async {
    final client = await _getClient();
    try {
      await client.rpc('live_room_heartbeat', params: {'p_room_id': roomId});
    } catch (_) {
      // Best effort; the next state tick will surface failures.
    }
  }

  @override
  Future<Stream<Map<String, dynamic>>> subscribe(String roomId) async {
    final existing = _controllers[roomId];
    if (existing != null) return existing.stream;

    final controller = StreamController<Map<String, dynamic>>.broadcast();
    _controllers[roomId] = controller;

    try {
      final client = await _getClient();
      if (_disposed) {
        throw const LiveRoomRelayException('Relay is closed.');
      }
      final topic = client.channel(
        'live:$roomId',
        opts: const RealtimeChannelConfig(private: true),
      );
      _topics[roomId] = topic;

      topic.onBroadcast(event: 'live_frame', callback: (payload) {
        if (!controller.isClosed) controller.add(payload);
      });

      await _subscribeTopic(topic);
      return controller.stream;
    } catch (error) {
      _topics.remove(roomId);
      _controllers.remove(roomId);
      if (!controller.isClosed) await controller.close();
      if (error is LiveRoomRelayException) rethrow;
      throw const LiveRoomRelayException(
        'Could not join the room. Check the internet connection and try again.',
      );
    }
  }

  Future<void> _subscribeTopic(RealtimeChannel topic) async {
    final subscribed = Completer<void>();
    topic.subscribe((status, error) {
      if (subscribed.isCompleted) return;
      switch (status) {
        case RealtimeSubscribeStatus.subscribed:
          subscribed.complete();
          break;
        case RealtimeSubscribeStatus.channelError:
          subscribed.completeError(
            LiveRoomRelayException(_subscribeMessage(error)),
          );
          break;
        case RealtimeSubscribeStatus.timedOut:
          subscribed.completeError(
            const LiveRoomRelayException(
              'The relay did not answer in time. Check the internet '
              'connection and try again.',
            ),
          );
          break;
        case RealtimeSubscribeStatus.closed:
          subscribed.completeError(
            const LiveRoomRelayException(
              'The relay connection closed before it was ready.',
            ),
          );
          break;
      }
    });

    await subscribed.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw const LiveRoomRelayException(
        'The relay did not answer in time. Check the internet connection.',
      ),
    );
  }

  static String _subscribeMessage(Object? error) {
    final raw = error?.toString() ?? '';
    if (raw.toLowerCase().contains('unauthori')) {
      return 'You are no longer a member of this room.';
    }
    if (raw.isEmpty) {
      return 'Could not join the room.';
    }
    return 'Could not join the room. Try again.';
  }

  @override
  Future<void> sendFrame({
    required String roomId,
    required String from,
    String? to,
    required Map<String, dynamic> frame,
  }) async {
    final topic = _topics[roomId];
    if (topic == null) return;
    try {
      await topic.sendBroadcastMessage(
        event: 'live_frame',
        payload: {'from': from, 'to': to, 'frame': frame},
      );
    } catch (_) {
      // Lost connection, timeout or channel not joined: the next frame or the
      // host's state tick will surface the failure.
    }
  }

  @override
  Future<void> sendKick(String roomId, String guestUserId) {
    // Routed as a directed roomClosed frame so the guest's normal frame
    // handler shows the kicked copy and tears the session down.
    return sendFrame(
      roomId: roomId,
      from: '',
      to: guestUserId,
      frame: const ConnectRoomClosed(reason: 'kicked').toJson(),
    );
  }

  @override
  Future<void> unsubscribe(String roomId) async {
    final topic = _topics.remove(roomId);
    final controller = _controllers.remove(roomId);
    final client = _cachedClient;
    if (topic != null && client != null) {
      try {
        await client.removeChannel(topic).timeout(const Duration(seconds: 3));
      } catch (_) {
        // Already gone.
      }
    }
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
  }

  @override
  Future<List<LiveRoomListItem>> browseRooms() async {
    final client = await _getClient();
    final rows = await client.rpc('live_room_browse_typed');
    if (rows is! List) return const <LiveRoomListItem>[];
    return [
      for (final row in rows)
        if (row is Map)
          LiveRoomListItem(
            roomId: row['room_id'] as String,
            code: row['code'] as String,
            name: row['name'] as String? ?? '',
            hostUserId: row['host_user_id'] as String,
            createdAt: DateTime.parse(row['created_at'] as String),
            hostName: row['host_name'] as String? ?? '',
            guestCount: (row['guest_count'] as num?)?.toInt() ?? 0,
          ),
    ];
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final client = _cachedClient;
    _cachedClient = null;
    for (final topic in _topics.values) {
      if (client == null) break;
      try {
        unawaited(
          client.removeChannel(topic).timeout(const Duration(seconds: 3)),
        );
      } catch (_) {
        // Already gone.
      }
    }
    _topics.clear();
    for (final controller in _controllers.values) {
      if (!controller.isClosed) unawaited(controller.close());
    }
    _controllers.clear();
  }
}