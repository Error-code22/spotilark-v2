/// Desktop-side Connect host: LAN listener and account relay, pairing,
/// authentication and remote command execution.
///
/// The controller is a Riverpod [Notifier] (never a static singleton), and it
/// only talks to playback through [ConnectPlaybackBridge]. Every socket event
/// is handled asynchronously, so a slow yt-dlp resolve can never block local
/// playback or the next remote command.
library;

import 'dart:async';
import 'dart:math';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../core/auth/account_gateway.dart';
import '../../../core/auth/account_providers.dart';
import '../../../core/db/database_provider.dart';
import '../../library/data/cover_art_providers.dart';
import '../../library/data/cover_art_service.dart';
import '../../library/data/library_providers.dart';
import '../../identify/data/identify_settings.dart';
import '../data/connect_providers.dart';
import '../data/connect_store.dart';
import '../data/connect_transport.dart';
import '../data/media_request_router.dart';
import '../data/recognize_service.dart';
import '../../streaming/streaming_providers.dart';
import '../../streaming/youtube_match.dart';
import 'connect_models.dart';
import 'connect_playback_bridge.dart';
import 'connect_protocol.dart';
import 'connect_relay_models.dart';
import 'media_access.dart';

import '../../../features/playback/data/playback_providers.dart';

/// How often the host pushes a playback snapshot to authenticated LAN peers.
const Duration connectStateTick = Duration(seconds: 1);

/// Relay messages are the free-tier scarce resource, so remote phones get at
/// most one state frame per interval. Commands force an immediate frame.
const Duration connectRelayStateInterval = Duration(seconds: 4);

enum ConnectHostStatus { stopped, starting, listening, error }

/// One socket session. A peer stays unauthenticated until a valid token or a
/// successful pairing promotes it. Relay peers arrive already authenticated.
class _HostSession {
  _HostSession({required this.peer});

  final ConnectPeer peer;
  StreamSubscription<Map<String, dynamic>>? subscription;
  bool authenticated = false;

  /// True when relay membership already proved this device, so the LAN
  /// token/code handshake is skipped.
  bool relay = false;

  /// Last state frame sent to this session, for the relay throttle.
  DateTime? lastStateSentAt;

  String? deviceId;
  String? deviceName;
}

/// A connected peer, exposed to the host UI.
class ConnectHostPeer {
  const ConnectHostPeer({
    required this.peerId,
    required this.label,
    required this.deviceName,
    required this.authenticated,
  });

  final String peerId;
  final String label;
  final String deviceName;
  final bool authenticated;

  @override
  bool operator ==(Object other) =>
      other is ConnectHostPeer &&
      other.peerId == peerId &&
      other.label == label &&
      other.deviceName == deviceName &&
      other.authenticated == authenticated;

  @override
  int get hashCode => Object.hash(peerId, label, deviceName, authenticated);
}

class ConnectHostState {
  const ConnectHostState({
    this.status = ConnectHostStatus.stopped,
    this.error,
    this.hostId = '',
    this.port = connectDefaultPort,
    this.addresses = const <String>[],
    this.pairingCode,
    this.pairingCodeExpiresAt,
    this.attemptsRemaining = connectMaxPairingAttempts,
    this.pairedDevices = const <ConnectPairedDevice>[],
    this.peers = const <ConnectHostPeer>[],
    this.playback = ConnectPlaybackSnapshot.idle,
    this.relay,
    this.relayToken,
    this.relayError,
    this.relayStarting = false,
    this.relayPending = const <ConnectRelayMember>[],
  });

  final ConnectHostStatus status;
  final String? error;

  /// Stable Connect device id of this PC, embedded in the QR so the phone can
  /// verify it reached the right machine.
  final String hostId;
  final int port;
  final List<String> addresses;
  final String? pairingCode;
  final DateTime? pairingCodeExpiresAt;
  final int attemptsRemaining;
  final List<ConnectPairedDevice> pairedDevices;
  final List<ConnectHostPeer> peers;
  final ConnectPlaybackSnapshot playback;

  /// Relay channel the PC is reachable on, when its relay is running.
  final ConnectRelayChannel? relay;

  /// Short-lived, single-use token for the relay QR. Null until the relay is
  /// ready.
  final String? relayToken;

  /// Why the relay could not start. LAN control is unaffected.
  final String? relayError;

  /// True while the relay is being established in the background.
  final bool relayStarting;

  /// Phones that redeemed the current token and wait for PC approval.
  final List<ConnectRelayMember> relayPending;

  bool get isListening => status == ConnectHostStatus.listening;
  bool get isStarting => status == ConnectHostStatus.starting;
  bool get hasRelay => relay != null;

  List<ConnectHostPeer> get connectedPeers =>
      peers.where((peer) => peer.authenticated).toList(growable: false);

  ConnectHostState copyWith({
    ConnectHostStatus? status,
    String? error,
    bool clearError = false,
    String? hostId,
    int? port,
    List<String>? addresses,
    String? pairingCode,
    DateTime? pairingCodeExpiresAt,
    int? attemptsRemaining,
    List<ConnectPairedDevice>? pairedDevices,
    List<ConnectHostPeer>? peers,
    ConnectPlaybackSnapshot? playback,
    ConnectRelayChannel? relay,
    bool clearRelay = false,
    String? relayToken,
    bool clearRelayToken = false,
    String? relayError,
    bool clearRelayError = false,
    bool? relayStarting,
    List<ConnectRelayMember>? relayPending,
    bool clearRelayPending = false,
  }) {
    return ConnectHostState(
      status: status ?? this.status,
      error: clearError ? null : error ?? this.error,
      hostId: hostId ?? this.hostId,
      port: port ?? this.port,
      addresses: addresses ?? this.addresses,
      pairingCode: pairingCode ?? this.pairingCode,
      pairingCodeExpiresAt: pairingCodeExpiresAt ?? this.pairingCodeExpiresAt,
      attemptsRemaining: attemptsRemaining ?? this.attemptsRemaining,
      pairedDevices: pairedDevices ?? this.pairedDevices,
      peers: peers ?? this.peers,
      playback: playback ?? this.playback,
      relay: clearRelay ? null : relay ?? this.relay,
      relayToken: clearRelayToken ? null : relayToken ?? this.relayToken,
      relayError: clearRelayError ? null : relayError ?? this.relayError,
      relayStarting: relayStarting ?? this.relayStarting,
      relayPending: clearRelayPending
          ? const <ConnectRelayMember>[]
          : relayPending ?? this.relayPending,
    );
  }
}

class ConnectHostController extends Notifier<ConnectHostState> {
  final Map<String, _HostSession> _sessions = <String, _HostSession>{};

  ConnectHostTransport? _transport;
  StreamSubscription<ConnectPeer>? _peerSubscription;
  StreamSubscription<void>? _relaySubscription;
  StreamSubscription<AccountUser?>? _accountSubscription;
  Timer? _ticker;

  String? _code;
  DateTime? _codeExpiresAt;
  int _failedAttempts = 0;
  int _stateSeq = 0;
  int _pairedReloadGeneration = 0;
  String _hostId = '';

  /// Captured in [build] because [_disposeSync] and late stream callbacks may
  /// run after the provider is disposed, where `ref.read` is illegal.
  MediaTokenStore _mediaTokens = MediaTokenStore();

  /// Host settings loaded at start and refreshed by [reloadHostSettings].
  /// The router re-reads these callbacks before each request so changes apply
  /// immediately; [reloadHostSettings] also re-sends `welcome` so live sessions
  /// pick up the new capabilities.
  bool _shareLibrary = true; // default ON while testing (matches store default)
  bool _allowOfflineSaves = false;
  bool _identifyAllowed = false;

  /// Recognize service for handling `recognize` requests. One per controller
  /// instance, reset on stop/dispose.
  RecognizeService? _recognizeService;

  /// In-memory cover cache for the /artwork endpoint.
  ///
  /// Keyed by track id so repeated player/list requests never hit MediaStore
  /// twice. Misses are cached too for the lifetime of the host session.
  final Map<int, Future<Uint8List?>> _artworkCache =
      <int, Future<Uint8List?>>{};

  static const int _artworkCacheMaxEntries = 300;

  @override
  ConnectHostState build() {
    _mediaTokens = ref.read(connectMediaTokenStoreProvider);
    ref.onDispose(_disposeSync);
    _subscribeAccountChanges();
    _subscribePlaybackErrors();
    return const ConnectHostState();
  }

  /// Listens to playback errors on the PC and propagates them back to every
  /// connected phone so the user sees a clear error instead of nothing
  /// happening.
  void _subscribePlaybackErrors() {
    ref.listen(
      playbackStateProvider,
      (previous, next) {
        if (next.hasError) {
          final message = next.error.toString();
          _sendPlaybackErrorToAllSessions(message);
        }
      },
      fireImmediately: true,
    );
  }

  void _sendPlaybackErrorToAllSessions(String message) {
    final requestId = _generateRequestId();
    for (final session in _sessions.values) {
      _send(
        session,
        ConnectPlayTrackFailed(
          requestId: requestId,
          code: ConnectPlayTrackFailed.unavailable,
          message: message,
        ),
      );
    }
  }

  /// Cover bytes for the /artwork endpoint, memoized per track.
  ///
  /// Tries MediaStore first, then the app-data cover cache, and finally a
  /// public catalog (MusicBrainz → iTunes) so phone-hosted tracks without
  /// embedded art still show a cover on a paired PC. Never throws.
  Future<Uint8List?> _artworkForTrack(int trackId) {
    final existing = _artworkCache[trackId];
    if (existing != null) return existing;

    final future = _loadArtwork(trackId);
    if (_artworkCache.length >= _artworkCacheMaxEntries) {
      _artworkCache.remove(_artworkCache.keys.first);
    }
    _artworkCache[trackId] = future;
    return future;
  }

  Future<Uint8List?> _loadArtwork(int trackId) async {
    try {
      final db = ref.read(databaseProvider);
      final info = await db.fetchTrackArtworkInfo(trackId);
      if (info == null) return null;

      final albumId = info.albumId;
      if (albumId != null) {
        // MediaStore art is the most accurate; the app cache may already hold
        // a catalog fallback written by an earlier request.
        final local = await ref.read(albumArtSourceProvider).albumArt(albumId);
        if (local != null && local.isNotEmpty) return local;

        final cached = await ref.read(albumArtCacheProvider).read(albumId);
        if (cached != null && cached.isNotEmpty) return cached;
      }

      final album = info.album.trim();
      if (album.isEmpty) return null;

      final service = ref.read(coverArtServiceProvider);
      final url = await service.fetchCoverUrl(
        album,
        info.artist.trim().isEmpty ? null : info.artist.trim(),
      );
      if (url == null) return null;

      final response = await http
          .get(Uri.parse(url), headers: {'User-Agent': CoverArtService.userAgent})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }

      // Persist the fetched cover so the phone UI benefits too, and the next
      // request skips the catalog round-trip.
      if (albumId != null) {
        await ref.read(albumArtCacheProvider).write(
          albumId,
          response.bodyBytes,
          mimeType: response.headers['content-type'],
        );
      }
      return response.bodyBytes;
    } catch (_) {
      // A missing cover is a normal miss — never fail the media request.
      return null;
    }
  }

  void _disposeSync() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(_peerSubscription?.cancel());
    _peerSubscription = null;
    unawaited(_relaySubscription?.cancel());
    _relaySubscription = null;
    unawaited(_accountSubscription?.cancel());
    _accountSubscription = null;
    _pairedReloadGeneration++;
    final transport = _transport;
    _transport = null;
    if (transport != null) unawaited(transport.stop());
    for (final session in _sessions.values) {
      _mediaTokens.revokePeer(session.peer.id);
      unawaited(session.subscription?.cancel());
      unawaited(_closeQuietly(session.peer));
    }
    _mediaTokens.revokeAll();
    _sessions.clear();
    _recognizeService?.reset();
    _recognizeService = null;
  }

  /// Watches account sign-in/out so the relay can restart without touching the
  /// LAN listener. The subscription is re-created after a stop.
  void _subscribeAccountChanges() {
    if (_accountSubscription != null) return;
    _accountSubscription = ref
        .read(accountGatewayProvider)
        ?.changes
        .listen(
          (_) => _onAccountChanged(),
          onError: (Object _) {
            // Sign-in and token failures surface in the account UI. The host
            // keeps listening, and the next successful change restarts relay.
          },
        );
  }

  void _onAccountChanged() {
    if (!ref.mounted || !state.isListening) return;
    final relay = _relayInfo;
    if (relay == null) return;
    unawaited(_restartRelay(relay));
  }

  Future<void> _restartRelay(ConnectRelayHostInfo relay) async {
    try {
      await relay.restartRelay();
    } catch (error) {
      if (!ref.mounted || !state.isListening || !identical(_relayInfo, relay)) {
        return;
      }
      // Refresh the starting/pending fields first, then keep the failure in
      // the relay slot rather than the host-wide error.
      _syncRelay();
      state = state.copyWith(relayError: _relayMessage(error));
      return;
    }
    if (!ref.mounted || !state.isListening || !identical(_relayInfo, relay)) {
      return;
    }
    _syncRelay();
    unawaited(_reloadPairedDevices());
  }

  ConnectRelayHostInfo? get _relayInfo {
    final transport = _transport;
    return transport is ConnectRelayHostInfo
        ? transport as ConnectRelayHostInfo
        : null;
  }

  /// Binds the LAN listener, starts the relay when the transport offers one,
  /// and shows a pairing code.
  Future<void> start() async {
    if (state.status == ConnectHostStatus.starting ||
        state.status == ConnectHostStatus.listening) {
      return;
    }

    _subscribeAccountChanges();
    final store = ref.read(connectStoreProvider);
    final transport = ref.read(connectHostTransportFactoryProvider)();
    var port = state.port;
    state = state.copyWith(
      status: ConnectHostStatus.starting,
      clearError: true,
      clearRelay: true,
      clearRelayToken: true,
      clearRelayError: true,
      clearRelayPending: true,
      relayStarting: false,
    );

    try {
      port = await store.loadHostPort();
      final devices = await store.loadPairedDevices();
      final hostId = await store.deviceId();
      // Load host settings (sharing + offline saves + identify). Re-read before
      // each media request so changes apply immediately; welcome capabilities
      // refresh on next connection.
      _shareLibrary = await store.loadShareLibrary();
      _allowOfflineSaves = await store.loadAllowOfflineSaves();
      _identifyAllowed = await IdentifySettings(
        store.settingsStore,
      ).allowPairedDevices();
      // Create recognize service for this controller instance.
      _recognizeService = ref.read(recognizeServiceProvider);
      await transport.start(port: port);
      if (!ref.mounted) {
        await transport.stop();
        return;
      }

      _transport = transport;
      _hostId = hostId;
      // Set up the /media/ handler if the transport supports it.
      if (transport case ConnectMediaHostTransport mediaTransport) {
        mediaTransport.setMediaHandler(
          MediaRequestRouter(
            tokens: _mediaTokens,
            lookup: (id) => ref.read(databaseProvider).fetchTrackLocation(id),
            artwork: _artworkForTrack,
            sharingEnabled: () => _shareLibrary,
            downloadsAllowed: () => _allowOfflineSaves,
          ).handle,
        );
      }
      final relay = transport is ConnectRelayHostInfo
          ? transport as ConnectRelayHostInfo
          : null;
      if (relay != null) {
        _relaySubscription = relay.relayChanges.listen(
          (_) => _onRelayChanged(),
          onError: (Object _) {
            // Mirror whatever error the transport now reports; LAN stays up.
            _onRelayChanged();
          },
          onDone: _onRelayChanged,
        );
      }
      _peerSubscription = transport.peers.listen(
        _onPeer,
        onError: (Object _) {
          // A failed accept is transient; the listener stays up.
        },
      );
      _code = generatePairingCode(random: ref.read(connectRandomProvider));
      _codeExpiresAt = _now().add(connectPairingCodeTtl);
      _failedAttempts = 0;
      _ticker = Timer.periodic(connectStateTick, (_) => _onTick());

      // On Android, start the foreground service so the host survives Doze/backgrounding.
      if (Platform.isAndroid) {
        unawaited(_startConnectHostForegroundService());
      }

      state = ConnectHostState(
        status: ConnectHostStatus.listening,
        hostId: hostId,
        port: transport.port,
        addresses: List<String>.unmodifiable(transport.addresses),
        pairingCode: _code,
        pairingCodeExpiresAt: _codeExpiresAt,
        attemptsRemaining: connectMaxPairingAttempts,
        pairedDevices: List<ConnectPairedDevice>.unmodifiable(devices),
        playback: _snapshot(),
        relay: relay?.relayChannel,
        relayToken: relay?.pairingToken,
        relayError: relay?.relayError,
        relayStarting: relay?.relayStarting ?? false,
        relayPending: List<ConnectRelayMember>.unmodifiable(
          relay?.pendingMembers ?? const <ConnectRelayMember>[],
        ),
      );
      if (relay != null) {
        // The relay may have written `viaRelay` rows while starting, after the
        // pre-start device read above.
        unawaited(_reloadPairedDevices());
      }
    } catch (error) {
      _ticker?.cancel();
      _ticker = null;
      final peerSubscription = _peerSubscription;
      _peerSubscription = null;
      unawaited(peerSubscription?.cancel());
      final relaySubscription = _relaySubscription;
      _relaySubscription = null;
      unawaited(relaySubscription?.cancel());
      _transport = null;
      await transport.stop();
      if (!ref.mounted) return;
      state = state.copyWith(
        status: ConnectHostStatus.error,
        error: _startError(error, port),
      );
    }
  }

  /// Stops listening and disconnects every peer. Pairings are kept.
  Future<void> stop() async {
    _ticker?.cancel();
    _ticker = null;

    // Detach first so queued relay/account callbacks cannot restart the relay
    // or repopulate relay state while the transport is shutting down.
    final transport = _transport;
    _transport = null;

    final subscription = _peerSubscription;
    _peerSubscription = null;
    // Cancel is synchronous for broadcast streams; don't make stop() depend on
    // the returned future. Some test zones complete it only after the test body,
    // which left the switch visually stuck on "listening".
    unawaited(subscription?.cancel() ?? Future<void>.value());

    final relaySubscription = _relaySubscription;
    _relaySubscription = null;
    unawaited(relaySubscription?.cancel() ?? Future<void>.value());

    final accountSubscription = _accountSubscription;
    _accountSubscription = null;
    unawaited(accountSubscription?.cancel() ?? Future<void>.value());

    final sessions = _sessions.values.toList(growable: false);
    _sessions.clear();
    for (final session in sessions) {
      _mediaTokens.revokePeer(session.peer.id);
      await session.subscription?.cancel();
      await _closeQuietly(session.peer);
    }
    _mediaTokens.revokeAll();
    await transport?.stop();

    // On Android, stop the foreground service.
    if (Platform.isAndroid) {
      unawaited(_stopConnectHostForegroundService());
    }

    _code = null;
    _codeExpiresAt = null;
    _failedAttempts = 0;
    _stateSeq = 0;
    _recognizeService?.reset();
    _recognizeService = null;
    if (!ref.mounted) return;
    // A fresh state clears relay channel/token/error/pending but keeps the
    // host id and paired devices for the next start.
    state = ConnectHostState(
      status: ConnectHostStatus.stopped,
      hostId: state.hostId,
      port: state.port,
      pairedDevices: state.pairedDevices,
    );
  }

  /// Persists [port] and restarts the listener when it is running.
  Future<void> setPort(int port) async {
    if (port < 1024 || port > 65535) {
      state = state.copyWith(error: 'Port must be between 1024 and 65535.');
      return;
    }
    final store = ref.read(connectStoreProvider);
    await store.saveHostPort(port);
    if (state.status == ConnectHostStatus.listening) {
      await stop();
      await start();
    } else {
      state = state.copyWith(port: port, clearError: true);
    }
  }

  /// Loads stored pairings without starting the listener, so the host screen
  /// can list revoked devices even while Connect is off.
  Future<void> loadPairings() async {
    final devices = await ref.read(connectStoreProvider).loadPairedDevices();
    if (!ref.mounted) return;
    state = state.copyWith(
      pairedDevices: List<ConnectPairedDevice>.unmodifiable(devices),
    );
  }

  /// Reloads host settings (share library, allow offline saves, identify) from
  /// the store. Called when the user toggles a setting in the UI. The router
  /// re-reads the sharing/download callbacks before each request, so media
  /// requests immediately reflect the new values. The `welcome` capabilities
  /// only refresh for new connections (next `hello`/`pair`).
  /// Reloads the toggles the router reads before each request.
  ///
  /// Also re-sends `welcome` to every live session so the advertised
  /// capabilities (sharing, Identify) change without a reconnect.
  Future<void> reloadHostSettings() async {
    final store = ref.read(connectStoreProvider);
    _shareLibrary = await store.loadShareLibrary();
    _allowOfflineSaves = await store.loadAllowOfflineSaves();
    _identifyAllowed = await IdentifySettings(
      store.settingsStore,
    ).allowPairedDevices();
    if (!ref.mounted) return;
    for (final session in _sessions.values) {
      _sendWelcome(session);
    }
  }

  /// Burns the current pairing code and the relay QR token; the host UI shows
  /// the new values. The relay token arrives asynchronously via relayChanges.
  void refreshPairingCode() {
    _rotateCode();
    if (!ref.mounted) return;
    state = state.copyWith(clearError: true);
  }

  /// Approves a pending relay phone, then refreshes the approved-device list.
  Future<void> approveRelayDevice(String deviceId) =>
      _reviewRelayDevice(deviceId, approve: true);

  /// Denies a pending relay phone. It needs a fresh QR and approval to return.
  Future<void> denyRelayDevice(String deviceId) =>
      _reviewRelayDevice(deviceId, approve: false);

  Future<void> _reviewRelayDevice(
    String deviceId, {
    required bool approve,
  }) async {
    final relay = _relayInfo;
    if (relay == null) {
      if (!ref.mounted) return;
      state = state.copyWith(
        relayError: 'Remote access is not available on this host.',
      );
      return;
    }

    try {
      if (approve) {
        await relay.approveMember(deviceId);
      } else {
        await relay.denyMember(deviceId);
      }
    } catch (error) {
      // Approval failures belong to the relay card, not the whole host. A
      // call that finishes after stop must not repopulate the relay slot.
      if (!ref.mounted || !identical(_relayInfo, relay)) return;
      _syncRelay();
      state = state.copyWith(relayError: _relayMessage(error));
      return;
    }

    await _reloadPairedDevices();
    _syncRelay();
  }

  /// Revokes one phone's LAN token and relay membership, and drops any live
  /// session it holds.
  Future<void> unpairDevice(String deviceId) async {
    final store = ref.read(connectStoreProvider);

    // Best effort: kick the relay peer and delete its membership first, so a
    // cached relay session cannot keep sending. A network failure must not
    // leave the phone paired locally.
    String? relayFailure;
    final relay = _relayInfo;
    if (relay != null) {
      try {
        await relay.removeMember(deviceId);
      } catch (error) {
        relayFailure = _relayMessage(error);
      }
      if (relayFailure != null && !identical(_relayInfo, relay)) {
        // The host stopped while the call was in flight; the fresh stop state
        // must not inherit a stale relay error.
        relayFailure = null;
      }
    }

    await store.removePairedDevice(deviceId);
    // Invalidate reloads that may have read the list before the removal.
    _pairedReloadGeneration++;
    final devices = await store.loadPairedDevices();

    final doomed = _sessions.values
        .where((session) => session.deviceId == deviceId)
        .toList(growable: false);
    for (final session in doomed) {
      _sessions.remove(session.peer.id);
      _mediaTokens.revokePeer(session.peer.id);
      await session.subscription?.cancel();
      _send(
        session,
        const ConnectError(
          code: 'unpaired',
          message: 'This device was unpaired by the PC.',
        ),
      );
      await _closeQuietly(session.peer);
    }

    if (!ref.mounted) return;
    state = state.copyWith(
      pairedDevices: List<ConnectPairedDevice>.unmodifiable(devices),
      peers: _peerList(),
      clearError: true,
      relayError: relayFailure,
      clearRelayError: relayFailure == null,
    );
    if (relayFailure == null) {
      // A successful membership delete also refreshes the pending list.
      _syncRelay();
    }
  }

  // ── Pairing ─────────────────────────────────────────────────────────────

  void _rotateCode() {
    _code = generatePairingCode(random: ref.read(connectRandomProvider));
    _codeExpiresAt = _now().add(connectPairingCodeTtl);
    _failedAttempts = 0;
    if (!ref.mounted) return;
    state = state.copyWith(
      pairingCode: _code,
      pairingCodeExpiresAt: _codeExpiresAt,
      attemptsRemaining: connectMaxPairingAttempts,
    );
    // The QR carries both the LAN code and the relay token, so a new code also
    // mints a new single-use relay token. The token arrives via relayChanges.
    final relay = _relayInfo;
    if (relay != null) unawaited(_refreshRelayToken(relay));
  }

  Future<void> _refreshRelayToken(ConnectRelayHostInfo relay) async {
    try {
      await relay.refreshPairingToken();
    } catch (error) {
      if (!ref.mounted || !identical(_relayInfo, relay)) return;
      _syncRelay();
      state = state.copyWith(relayError: _relayMessage(error));
      return;
    }
    _syncRelay();
  }

  void _onRelayChanged() {
    if (!ref.mounted) return;
    _syncRelay();
    // The relay transport also writes `viaRelay` rows for approved phones.
    unawaited(_reloadPairedDevices());
  }

  /// Mirrors the transport's relay status into the host UI.
  void _syncRelay() {
    if (!ref.mounted) return;
    final relay = _relayInfo;
    if (relay == null) return;

    final channel = relay.relayChannel;
    final token = relay.pairingToken;
    final error = relay.relayError;
    state = state.copyWith(
      relay: channel,
      clearRelay: channel == null,
      relayToken: token,
      clearRelayToken: token == null,
      relayError: error,
      clearRelayError: error == null,
      relayStarting: relay.relayStarting,
      relayPending: List<ConnectRelayMember>.unmodifiable(relay.pendingMembers),
    );
  }

  Future<void> _reloadPairedDevices() async {
    final generation = ++_pairedReloadGeneration;
    try {
      final devices = await ref.read(connectStoreProvider).loadPairedDevices();
      if (!ref.mounted || generation != _pairedReloadGeneration) return;
      state = state.copyWith(
        pairedDevices: List<ConnectPairedDevice>.unmodifiable(devices),
      );
    } catch (_) {
      // A storage hiccup must not take a live session down.
    }
  }

  int _codeSecondsLeft() {
    final expires = _codeExpiresAt;
    if (expires == null) return connectPairingCodeTtl.inSeconds;
    return expires
        .difference(_now())
        .inSeconds
        .clamp(0, connectPairingCodeTtl.inSeconds);
  }

  void _sendPairRequired(_HostSession session, {required String reason}) {
    _send(
      session,
      ConnectPairRequired(
        codeLength: connectPairingCodeLength,
        ttlSeconds: _codeSecondsLeft(),
        maxAttempts: connectMaxPairingAttempts,
        attemptsRemaining: (connectMaxPairingAttempts - _failedAttempts).clamp(
          0,
          connectMaxPairingAttempts,
        ),
        reason: reason,
      ),
    );
  }

  // ── Socket sessions ─────────────────────────────────────────────────────

  void _onPeer(ConnectPeer peer) {
    if (!ref.mounted) {
      unawaited(_closeQuietly(peer));
      return;
    }
    final trusted = peer is ConnectTrustedPeer ? peer : null;
    final session = _HostSession(peer: peer);
    if (trusted != null) {
      // Relay membership already proved this device. A LAN token/code would be
      // a downgrade, so the session starts authenticated.
      session.authenticated = true;
      session.relay = true;
      session.deviceId = trusted.trustedDeviceId;
      session.deviceName = peer.label.isEmpty
          ? trusted.trustedDeviceId
          : peer.label;
    }
    _sessions[peer.id] = session;
    session.subscription = peer.messages.listen(
      (frame) => unawaited(_onFrame(session, frame)),
      onError: (Object _) => _dropSession(session),
      onDone: () => _dropSession(session),
      cancelOnError: true,
    );
    _publishPeers();
    if (trusted != null) {
      // The relay transport writes the paired-device row before exposing a
      // trusted peer, so approved phones appear without waiting for a tick.
      unawaited(_reloadPairedDevices());
    }
  }

  void _dropSession(_HostSession session) {
    if (_sessions.remove(session.peer.id) == null) return;
    // The grant is per connection, keyed by the peer id that minted it.
    _mediaTokens.revokePeer(session.peer.id);
    unawaited(session.subscription?.cancel());
    unawaited(_closeQuietly(session.peer));
    _publishPeers();
  }

  void _publishPeers() {
    if (!ref.mounted) return;
    state = state.copyWith(peers: _peerList());
  }

  List<ConnectHostPeer> _peerList() {
    return [
      for (final session in _sessions.values)
        ConnectHostPeer(
          peerId: session.peer.id,
          label: session.peer.label,
          deviceName: session.deviceName?.isNotEmpty == true
              ? session.deviceName!
              : session.peer.label,
          authenticated: session.authenticated,
        ),
    ];
  }

  Future<void> _onFrame(
    _HostSession session,
    Map<String, dynamic> frame,
  ) async {
    if (!_sessions.containsKey(session.peer.id)) return;

    ConnectMessage message;
    try {
      message = ConnectMessage.decode(frame);
    } on ConnectProtocolException catch (error) {
      _send(session, ConnectError(code: 'badFrame', message: error.message));
      return;
    }

    switch (message) {
      case final ConnectHello hello:
        await _onHello(session, hello);
      case final ConnectPairRequest request:
        await _onPair(session, request);
      case final ConnectCommand command:
        if (!_requireAuth(session)) return;
        await _onCommand(session, command);
      case final ConnectPlayOnline request:
        if (!_requireAuth(session)) return;
        await _onPlayOnline(session, request);
      case final ConnectPlayTrack request:
        if (!_requireAuth(session)) return;
        await _onPlayTrack(session, request);
      case final ConnectOpenTrack request:
        if (!_requireAuth(session)) return;
        await _onOpenTrack(session, request);
      case final ConnectResolve request:
        if (!_requireAuth(session)) return;
        await _onResolve(session, request);
      case final ConnectLibraryPage request:
        if (!_requireAuth(session)) return;
        await _onLibraryPage(session, request);
      case final ConnectRecognize request:
        if (!_requireAuth(session)) return;
        if (_recognizeService != null) {
          final reply = await _recognizeService!.handle(request);
          _send(session, reply);
        } else {
          _send(
            session,
            ConnectRecognizeFailed(
              id: request.id,
              code: ConnectRecognizeFailed.unavailable,
              message: 'Recognition service not available.',
            ),
          );
        }
      case final ConnectPing ping:
        _send(session, ConnectPong(sentAtMs: ping.sentAtMs));
      default:
        // pong, state, paired/welcome from a confused peer: harmless.
        break;
    }
  }

  Future<void> _onHello(_HostSession session, ConnectHello hello) async {
    if (session.relay) {
      // The relay already authenticated this phone. Neither a missing token
      // nor a stale one may trigger the LAN code handshake.
      session.authenticated = true;
      if ((session.deviceName ?? '').isEmpty && hello.deviceName.isNotEmpty) {
        session.deviceName = hello.deviceName;
      }
      _publishPeers();
      _sendWelcome(session);
      return;
    }

    if (hello.token != null) {
      final devices = await ref.read(connectStoreProvider).loadPairedDevices();
      if (!ref.mounted || !_sessions.containsKey(session.peer.id)) return;

      ConnectPairedDevice? paired;
      for (final device in devices) {
        if (device.deviceId == hello.deviceId &&
            _secureEquals(device.token, hello.token!)) {
          paired = device;
          break;
        }
      }
      if (paired != null) {
        session.authenticated = true;
        session.deviceId = paired.deviceId;
        session.deviceName = paired.deviceName;
        _publishPeers();
        _sendWelcome(session);
        return;
      }
    }

    session.authenticated = false;
    session.deviceId = hello.deviceId;
    session.deviceName = hello.deviceName;
    _publishPeers();
    _sendPairRequired(
      session,
      reason: hello.token == null ? 'pairingRequired' : 'invalidToken',
    );
  }

  Future<void> _onPair(_HostSession session, ConnectPairRequest request) async {
    if (session.authenticated) return;

    final code = _code;
    final expires = _codeExpiresAt;
    if (code == null || expires == null || !_now().isBefore(expires)) {
      _rotateCode();
      _sendPairRequired(session, reason: 'codeExpired');
      return;
    }

    if (!_secureEquals(code, request.code.trim())) {
      _failedAttempts++;
      if (_failedAttempts >= connectMaxPairingAttempts) {
        _rotateCode();
        _sendPairRequired(session, reason: 'tooManyAttempts');
      } else {
        _sendPairRequired(session, reason: 'invalidCode');
      }
      return;
    }

    final store = ref.read(connectStoreProvider);
    final token = generateConnectToken();
    final device = ConnectPairedDevice(
      deviceId: request.deviceId,
      deviceName: request.deviceName,
      token: token,
      pairedAt: _now(),
    );
    await store.addPairedDevice(device);
    // Invalidate reloads that may have read the list before the new pairing.
    _pairedReloadGeneration++;
    if (!ref.mounted || !_sessions.containsKey(session.peer.id)) return;

    session.authenticated = true;
    session.deviceId = request.deviceId;
    session.deviceName = request.deviceName;

    // Single-use: a successful pairing burns the displayed code.
    _rotateCode();
    final devices = await store.loadPairedDevices();
    if (!ref.mounted) return;
    state = state.copyWith(
      pairedDevices: List<ConnectPairedDevice>.unmodifiable(devices),
      peers: _peerList(),
      clearError: true,
    );

    _send(
      session,
      ConnectPaired(token: token, hostId: _hostId, hostName: _hostName()),
    );
    _sendWelcome(session);
  }

  void _sendWelcome(_HostSession session) {
    // Advertise capabilities based on current settings and platform.
    // - `remote-library` only when sharing is ON.
    // - `recognize` only on desktop with Identify enabled
    //   (IdentifySettings.allowPairedDevices); Android has no Shazamio.
    // - `play-local-track` and `open-track` only on desktop (Windows/Linux/macOS).
    //   Android never advertises them (no local audio engine for PC playback).
    final isDesktop =
        Platform.isWindows || Platform.isLinux || Platform.isMacOS;

    final capabilities = <String>[
      for (final c in ConnectCapabilities.all)
        if (c != ConnectCapabilities.remoteLibrary || _shareLibrary)
          if (c != ConnectCapabilities.recognize || (_identifyAllowed && isDesktop))
            if (c != ConnectCapabilities.playLocalTrack || isDesktop)
              if (c != ConnectCapabilities.openTrack || isDesktop) c,
    ];

    _send(
      session,
      ConnectWelcome(
        hostId: _hostId,
        hostName: _hostName(),
        capabilities: capabilities,
        playback: _snapshot(),
      ),
    );
    // Mint and send a media grant for authenticated LAN peers (not relay).
    // The grant is per connection, so it is keyed by the peer id, not the
    // paired device id: revocation must target the same key.
    if (session.authenticated && !session.relay) {
      final grant = _mediaTokens.mint(session.peer.id);
      _send(
        session,
        ConnectMediaGrant(token: grant.token, expiresAtMs: grant.expiresAtMs),
      );
    }
  }

  // ── Commands / delegation ───────────────────────────────────────────────

  Future<void> _onCommand(_HostSession session, ConnectCommand command) async {
    try {
      await ref.read(connectPlaybackBridgeProvider).execute(command);
    } catch (error) {
      _send(
        session,
        ConnectError(code: 'commandFailed', message: _message(error)),
      );
    }
    _broadcastState(force: true);
  }

  Future<void> _onPlayOnline(
    _HostSession session,
    ConnectPlayOnline request,
  ) async {
    final label = request.title.trim().isEmpty
        ? 'the track'
        : '"${request.title.trim()}"';
    _notice(
      ConnectHostNoticeKind.received,
      'Receiving a track from your phone…',
    );
    _noticeAfter(
      const Duration(seconds: 1),
      ConnectHostNoticeKind.working,
      'Opening $label on YouTube…',
    );
    try {
      await ref.read(connectPlaybackBridgeProvider).playOnline(request);
      _notice(ConnectHostNoticeKind.playing, 'Playing $label.');
    } catch (error) {
      _notice(
        ConnectHostNoticeKind.failed,
        'Could not play: ${_message(error)}',
      );
      _send(
        session,
        ConnectError(code: 'playOnlineFailed', message: _message(error)),
      );
    }
    _broadcastState(force: true);
  }

  /// Increments for every toast so a delayed "fetching" notice cannot
  /// overwrite a newer "playing" or "failed" notice.
  int _noticeGeneration = 0;

  void _notice(ConnectHostNoticeKind kind, String message) {
    _noticeGeneration++;
    if (!ref.mounted) return;
    ref
        .read(connectHostNoticeProvider.notifier)
        .show(ConnectHostNotice(kind: kind, message: message));
  }

  /// Shows a "still working" notice after [delay], unless playback already
  /// reached a newer state. This lets the "receiving" toast appear first even
  /// when yt-dlp answers quickly.
  void _noticeAfter(
    Duration delay,
    ConnectHostNoticeKind kind,
    String message,
  ) {
    // Scheduling a newer step invalidates any older delayed notice, so a
    // failed direct video cannot flash "Fetching…" after the search started.
    final generation = ++_noticeGeneration;
    unawaited(
      Future<void>.delayed(delay, () {
        if (!ref.mounted || generation != _noticeGeneration) return;
        _notice(kind, message);
      }),
    );
  }

  String _trackLabel(Map<String, dynamic> trackRef) {
    final title = (trackRef['title'] as String? ?? '').trim();
    return title.isEmpty ? 'the track' : '"$title"';
  }

  Future<void> _onPlayTrack(
    _HostSession session,
    ConnectPlayTrack request,
  ) async {
    try {
      var trackRef = Map<String, dynamic>.from(request.trackRef);
      var kind = trackRef['kind'] as String? ?? '';

      _notice(
        ConnectHostNoticeKind.received,
        'Receiving a track from your phone…',
      );

      // url: play the direct audio URL the phone resolved. If direct playback
      // fails and we know the video id, fall through to yt-dlp so the song
      // still plays.
      if (kind == 'url') {
        _noticeAfter(
          const Duration(seconds: 1),
          ConnectHostNoticeKind.working,
          'Using the link from your phone…',
        );
        try {
          await ref
              .read(connectPlaybackBridgeProvider)
              .playTrack(request, peerId: session.peer.id);
          _notice(
            ConnectHostNoticeKind.playing,
            'Playing ${_trackLabel(trackRef)}.',
          );
          _broadcastState(force: true);
          return;
        } catch (error) {
          final videoId = trackRef['videoId'] as String? ?? '';
          if (videoId.isNotEmpty) {
            kind = 'youtube';
            trackRef['kind'] = 'youtube';
            trackRef['id'] = videoId;
            // Fall through to the youtube branch below so yt-dlp retries.
          } else {
            rethrow;
          }
        }
      }

      // youtube: play the exact video Shazam matched. If that video cannot be
      // resolved (removed, region-blocked, wrong song), fall back to a search
      // so the song can still play.
      // youtube-search: search YouTube and play the result that matches.
      if (kind == 'youtube' || kind == 'youtube-search') {
        final videoId = trackRef['id'] as String? ?? '';
        final query = trackRef['query'] as String? ?? '';
        final artist = trackRef['artist'] as String? ?? '';
        final title = trackRef['title'] as String? ?? '';
        final canSearch =
            query.isNotEmpty || (artist.isNotEmpty && title.isNotEmpty);

        if (kind == 'youtube' && videoId.isNotEmpty) {
          _noticeAfter(
            const Duration(seconds: 1),
            ConnectHostNoticeKind.working,
            'Fetching ${_trackLabel(trackRef)} from YouTube…',
          );
          try {
            await ref
                .read(connectPlaybackBridgeProvider)
                .playTrack(
                  ConnectPlayTrack(
                    trackRef: trackRef,
                    quality: request.quality,
                  ),
                  peerId: session.peer.id,
                );
            _notice(
              ConnectHostNoticeKind.playing,
              'Playing ${_trackLabel(trackRef)}.',
            );
            _broadcastState(force: true);
            return;
          } on ConnectPlayTrackFailed {
            if (!canSearch) rethrow;
          } on Exception {
            if (!canSearch) rethrow;
          }
        }

        final searchQuery = query.isNotEmpty
            ? query
            : (canSearch ? '$artist $title'.trim() : '');
        if (searchQuery.isEmpty) {
          throw ConnectPlayTrackFailed(
            requestId: _generateRequestId(),
            code: ConnectPlayTrackFailed.notFound,
            message: 'Empty search query.',
          );
        }
        _noticeAfter(
          const Duration(seconds: 1),
          ConnectHostNoticeKind.working,
          'Searching YouTube for "$searchQuery"…',
        );
        final search = ref.read(onlineSearchProvider);
        final results = await search.search(searchQuery);
        if (results.isEmpty) {
          throw ConnectPlayTrackFailed(
            requestId: _generateRequestId(),
            code: ConnectPlayTrackFailed.notFound,
            message: 'No YouTube results for "$searchQuery".',
          );
        }
        final match = artist.isNotEmpty && title.isNotEmpty
            ? bestYouTubeMatch(results, artist: artist, title: title)
            : results.first;
        if (match == null) {
          throw ConnectPlayTrackFailed(
            requestId: _generateRequestId(),
            code: ConnectPlayTrackFailed.notFound,
            message:
                'Could not find "$artist - $title" on YouTube. '
                'Use Find on YouTube to pick a result.',
          );
        }
        await ref
            .read(connectPlaybackBridgeProvider)
            .playOnline(
              ConnectPlayOnline(
                videoId: match.videoId,
                title: match.title,
                uploader: match.uploader,
                durationMs: match.duration.inMilliseconds,
                thumbnailUrl: match.thumbnailUrl,
              ),
            );
        _notice(
          ConnectHostNoticeKind.playing,
          'Playing "${match.title}".',
        );
        _broadcastState(force: true);
        return;
      }

      _noticeAfter(
        const Duration(seconds: 1),
        ConnectHostNoticeKind.working,
        'Opening ${_trackLabel(trackRef)} on this PC…',
      );
      // Call the bridge's playTrack method with the peer ID for media token
      await ref
          .read(connectPlaybackBridgeProvider)
          .playTrack(request, peerId: session.peer.id);

      _notice(
        ConnectHostNoticeKind.playing,
        'Playing ${_trackLabel(trackRef)}.',
      );
      // On success, broadcast the new state
      _broadcastState(force: true);
    } on ConnectPlayTrackFailed catch (error) {
      _notice(
        ConnectHostNoticeKind.failed,
        'Could not play: ${error.message}',
      );
      _send(
        session,
        ConnectPlayTrackFailed(
          requestId: error.requestId,
          code: error.code,
          message: error.message,
        ),
      );
    } catch (error) {
      // Wrap unexpected errors
      _notice(
        ConnectHostNoticeKind.failed,
        'Could not play: ${_message(error)}',
      );
      final requestId = _generateRequestId();
      _send(
        session,
        ConnectPlayTrackFailed(
          requestId: requestId,
          code: ConnectPlayTrackFailed.unavailable,
          message: _message(error),
        ),
      );
    }
  }

  Future<void> _onOpenTrack(
    _HostSession session,
    ConnectOpenTrack request,
  ) async {
    try {
      final target = request.target;

      if (target == 'host') {
        // Open track detail on host: navigate to /media/:id route
        // The host UI handles this via the existing route.
        // For v1, we succeed silently; the phone UI expects the PC to show
        // the track detail via the existing media detail screen.
      } else if (target == 'client') {
        // Host doesn't run phone UI; return notSupported
        final requestId = _generateRequestId();
        _send(
          session,
          ConnectError(
            code: 'notSupported',
            message: 'Opening track on client not supported from host.',
            requestId: requestId,
          ),
        );
        return;
      }
    } catch (error) {
      final requestId = _generateRequestId();
      _send(
        session,
        ConnectError(
          code: 'openTrackFailed',
          message: _message(error),
          requestId: requestId,
        ),
      );
    }
  }

  String _generateRequestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _onResolve(_HostSession session, ConnectResolve request) async {
    try {
      final resolution = await ref
          .read(connectPlaybackBridgeProvider)
          .resolve(request);
      _send(
        session,
        ConnectResolved(requestId: request.requestId, resolution: resolution),
      );
    } catch (error) {
      _send(
        session,
        ConnectResolved(requestId: request.requestId, error: _message(error)),
      );
    }
  }

  Future<void> _onLibraryPage(
    _HostSession session,
    ConnectLibraryPage request,
  ) async {
    // Validate limit per protocol limits (clamp 1..200, default 100).
    final limit = request.limit.clamp(1, 200);

    // Validate query length (max 64 chars per protocol limits).
    final query = request.query.length > 64
        ? request.query.substring(0, 64)
        : request.query;

    // Fetch the page from the database.
    final db = ref.read(databaseProvider);
    final (total, items, nextCursor) = await db.fetchLibraryPage(
      cursor: request.cursor,
      limit: limit,
      query: query,
    );

    // Only send total on the first page (cursor == null).
    final replyTotal = request.cursor == null ? total : 0;

    // Convert Track objects to ConnectLibraryItem (no file paths!).
    final libraryItems = items
        .map(
          (track) => ConnectLibraryItem(
            id: track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            durationMs: track.durationMs,
            sizeBytes: track.sizeBytes,
            mimeType: track.mimeType,
          ),
        )
        .toList(growable: false);

    _send(
      session,
      ConnectLibraryPageResult(
        requestId: request.requestId,
        total: replyTotal,
        nextCursor: nextCursor,
        items: libraryItems,
      ),
    );
  }

  // ── State broadcast ─────────────────────────────────────────────────────

  void _onTick() {
    if (!ref.mounted || state.status != ConnectHostStatus.listening) return;

    final expires = _codeExpiresAt;
    if (expires != null && !_now().isBefore(expires)) {
      _rotateCode();
    }

    final snapshot = _snapshot();
    if (snapshot != state.playback) {
      state = state.copyWith(playback: snapshot);
    }
    if (_sessions.values.any((session) => session.authenticated)) {
      _broadcastState();
    }
  }

  void _broadcastState({bool force = false}) {
    if (!ref.mounted) return;
    final snapshot = _snapshot();
    final now = _now();
    final recipients = <_HostSession>[];
    for (final session in _sessions.values.toList(growable: false)) {
      if (!session.authenticated) continue;
      if (session.relay && !force) {
        final last = session.lastStateSentAt;
        if (last != null && now.difference(last) < connectRelayStateInterval) {
          continue;
        }
      }
      recipients.add(session);
    }

    if (recipients.isNotEmpty) {
      _stateSeq++;
      final message = ConnectState(stateSeq: _stateSeq, playback: snapshot);
      for (final session in recipients) {
        session.lastStateSentAt = now;
        _send(session, message);
      }
    }

    // The local snapshot always reflects the player, even when every relay
    // peer is throttled on this tick.
    if (state.playback != snapshot) {
      state = state.copyWith(playback: snapshot);
    }
  }

  // ── Helpers ─────────────────────────────────────────────────────────────

  bool _requireAuth(_HostSession session) {
    if (session.authenticated) return true;
    _send(
      session,
      const ConnectError(
        code: 'authRequired',
        message: 'Pair with this PC first.',
      ),
    );
    return false;
  }

  void _send(_HostSession session, ConnectMessage message) {
    try {
      session.peer.send(message.toJson());
    } catch (_) {
      _dropSession(session);
    }
  }

  ConnectPlaybackSnapshot _snapshot() {
    try {
      return ref.read(connectPlaybackBridgeProvider).snapshot();
    } catch (_) {
      return ConnectPlaybackSnapshot.idle;
    }
  }

  DateTime _now() => ref.read(connectClockProvider)();

  String _hostName() => ref.read(connectDeviceNameProvider);

  static Future<void> _closeQuietly(ConnectPeer peer) async {
    try {
      await peer.close();
    } catch (_) {
      // Sockets can already be gone; closing twice is harmless.
    }
  }

  static String _startError(Object error, int port) {
    final detail = switch (error) {
      final SocketException socket => socket.osError?.message ?? socket.message,
      _ => '$error',
    };
    return 'Could not start Connect on port $port. $detail '
        'Another app may be using the port; try a different one.';
  }

  static String _message(Object error) {
    return switch (error) {
      final ConnectProtocolException protocol => protocol.message,
      _ => '$error',
    };
  }

  /// Relay failures are shown next to the relay card, so account errors keep
  /// their friendly text instead of leaking the exception type.
  static String _relayMessage(Object error) {
    return switch (error) {
      final AccountException account => account.message,
      _ => _message(error),
    };
  }

  /// Starts the Android foreground service for the Connect host.
  /// Best-effort: failures are logged but don't fail the host start.
  Future<void> _startConnectHostForegroundService() async {
    try {
      const channel = MethodChannel('spotilark/connectHost');
      await channel.invokeMethod('startConnectHost');
    } catch (error) {
      // Foreground service start is best-effort; the host continues without it.
      // This can happen if the platform channel isn't ready or the service fails.
    }
  }

  /// Stops the Android foreground service for the Connect host.
  /// Best-effort: failures are ignored.
  Future<void> _stopConnectHostForegroundService() async {
    try {
      const channel = MethodChannel('spotilark/connectHost');
      await channel.invokeMethod('stopConnectHost');
    } catch (_) {
      // Ignore errors; the service may already be stopped.
    }
  }
}

/// Constant-time comparison so a local attacker cannot time-guess a pairing
/// code or bearer token byte by byte.
bool _secureEquals(String a, String b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var index = 0; index < a.length; index++) {
    difference |= a.codeUnitAt(index) ^ b.codeUnitAt(index);
  }
  return difference == 0;
}
