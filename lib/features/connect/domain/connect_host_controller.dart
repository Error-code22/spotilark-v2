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
import '../data/live_room_relay.dart';
import '../data/media_request_router.dart';
import '../data/recognize_service.dart';
import '../../streaming/streaming_providers.dart';
import '../../streaming/youtube_match.dart';
import 'connect_models.dart';
import 'connect_playback_bridge.dart';
import 'connect_protocol.dart';
import 'connect_relay_models.dart';
import 'media_access.dart';
import 'room_code.dart';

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

  /// Role of this session. Paired peers are fully authenticated; room guests
  /// are scoped to the live room and may only send roomJoin/ping/pong/roomLeave.
  ConnectHostSessionRole role = ConnectHostSessionRole.unauthenticated;

  /// Last state frame sent to this session, for the relay throttle.
  DateTime? lastStateSentAt;

  String? deviceId;
  String? deviceName;

  /// Set when [role] is [ConnectHostSessionRole.roomGuest]: the display name
  /// the guest sent in roomJoin, and the room id they joined.
  String? roomGuestName;
  String? roomId;

  bool get isRoomGuest => role == ConnectHostSessionRole.roomGuest;
  bool get isPaired => authenticated && role == ConnectHostSessionRole.paired;
}

/// A fake peer for online (relay) room guests.
///
/// Implements [ConnectPeer] so the host controller treats online guests
/// the same as LAN guests. Frames are sent via the relay topic.
class _OnlineRelayPeer implements ConnectPeer {
  _OnlineRelayPeer({
    required this.id,
    required this.label,
    required this.guestUserId,
    required this.roomId,
    required this.relay,
    required this.hostId,
  });

  @override
  final String id;

  @override
  final String label;

  final String guestUserId;
  final String roomId;
  final LiveRoomRelayApi relay;
  final String hostId;

  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  bool _closed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  void send(Map<String, dynamic> message) {
    if (_closed) return;
    // Wrap in envelope and send via relay.
    unawaited(relay.sendFrame(
      roomId: roomId,
      from: hostId,
      to: guestUserId,
      frame: message,
    ));
  }

  /// Delivers an inbound frame from the relay to this peer's message stream.
  void deliver(Map<String, dynamic> frame) {
    if (_closed) return;
    _messages.add(frame);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _messages.close();
  }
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
    this.liveRoom,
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

  /// The open live room, if this host is currently hosting one. Null when no
  /// room is open. Room guests connect over a fresh LAN WebSocket and are
  /// scoped to the room; they are not paired peers.
  final LiveRoomInfo? liveRoom;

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
    LiveRoomInfo? liveRoom,
    bool clearLiveRoom = false,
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
      liveRoom: clearLiveRoom ? null : liveRoom ?? this.liveRoom,
    );
  }
}

/// The role of a Connect host session. Paired peers are fully authenticated
/// and may send paired-peer frames; room guests are scoped to the live room
/// and may only send roomJoin/ping/pong/roomLeave.
enum ConnectHostSessionRole { unauthenticated, paired, roomGuest }

/// Snapshot of an open live room, exposed in [ConnectHostState.liveRoom].
class LiveRoomInfo {
  const LiveRoomInfo({
    required this.roomId,
    required this.code,
    required this.isOpen,
    required this.listeners,
    this.port,
    this.hostName,
    // Online (relay) fields — null when not hosting online.
    this.onlineRoomId,
    this.onlineCode,
    this.onlineError,
    this.onlineStarting = false,
    this.allowRemote = false,
  });

  /// Stable room id (opaque; never the code).
  final String roomId;

  /// The current 6-character invite code carried by discovery/QR.
  final String code;

  final bool isOpen;

  /// Host first, then joined guests.
  final List<RoomListener> listeners;

  /// LAN port the host listens on for room guest WebSockets.
  final int? port;

  /// Human-readable host name advertised in discovery responses.
  final String? hostName;

  // ─── Online (relay) fields ────────────────────────────────────────────────

  /// The Supabase live_rooms row id (UUID), when hosting online.
  final String? onlineRoomId;

  /// The 43-char base64url invite code for online joining.
  final String? onlineCode;

  /// Error from the online room lifecycle (create/heartbeat/broadcast).
  /// LAN room continues unaffected.
  final String? onlineError;

  /// True while the online room is being created/subscribed.
  final bool onlineStarting;

  /// Whether "Allow remote friends" is on (persisted setting).
  final bool allowRemote;

  LiveRoomInfo copyWith({
    String? roomId,
    String? code,
    bool? isOpen,
    List<RoomListener>? listeners,
    int? port,
    String? hostName,
    bool clearPort = false,
    bool clearHostName = false,
    String? onlineRoomId,
    bool clearOnlineRoomId = false,
    String? onlineCode,
    bool clearOnlineCode = false,
    String? onlineError,
    bool clearOnlineError = false,
    bool? onlineStarting,
    bool? allowRemote,
  }) {
    return LiveRoomInfo(
      roomId: roomId ?? this.roomId,
      code: code ?? this.code,
      isOpen: isOpen ?? this.isOpen,
      listeners: listeners ?? this.listeners,
      port: clearPort ? null : port ?? this.port,
      hostName: clearHostName ? null : hostName ?? this.hostName,
      onlineRoomId: clearOnlineRoomId ? null : onlineRoomId ?? this.onlineRoomId,
      onlineCode: clearOnlineCode ? null : onlineCode ?? this.onlineCode,
      onlineError: clearOnlineError ? null : onlineError ?? this.onlineError,
      onlineStarting: onlineStarting ?? this.onlineStarting,
      allowRemote: allowRemote ?? this.allowRemote,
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
  int _roomStateSeq = 0;
  int _pairedReloadGeneration = 0;
  String _hostId = '';

  /// The open live room, if any. Source of truth for room hosting; mirrored
  /// into [ConnectHostState.liveRoom].
  LiveRoomInfo? _liveRoom;

  /// Last allowed-track set pushed to room guests, to avoid re-minting grants
  /// on every tick when nothing changed.
  Set<int>? _lastRoomAllowed;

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

  /// Whether "Allow remote friends" is on (persisted setting).
  bool _allowRemoteFriends = false;

  /// Live room relay API for online rooms.
  LiveRoomRelayApi? _liveRoomRelay;

  /// Online room subscription stream subscription.
  StreamSubscription<Map<String, dynamic>>? _onlineRoomSubscription;

  /// Online room heartbeat timer.
  Timer? _onlineHeartbeatTimer;

  /// Online room broadcast timer (throttled to ~4s for relay guests).
  Timer? _onlineBroadcastTimer;

  /// Last time we broadcast room state to online guests.
  DateTime? _lastOnlineBroadcastAt;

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
    ref.listen(playbackStateProvider, (previous, next) {
      if (next.hasError) {
        final message = next.error.toString();
        _sendPlaybackErrorToAllSessions(message);
      }
    }, fireImmediately: true);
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
          .get(
            Uri.parse(url),
            headers: {'User-Agent': CoverArtService.userAgent},
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }

      // Persist the fetched cover so the phone UI benefits too, and the next
      // request skips the catalog round-trip.
      if (albumId != null) {
        await ref
            .read(albumArtCacheProvider)
            .write(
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

    // Clean up online room resources.
    _onlineHeartbeatTimer?.cancel();
    _onlineHeartbeatTimer = null;
    _onlineBroadcastTimer?.cancel();
    _onlineBroadcastTimer = null;
    unawaited(_onlineRoomSubscription?.cancel());
    _onlineRoomSubscription = null;
    _liveRoomRelay?.dispose();
    _liveRoomRelay = null;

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
      // Load host settings (sharing + offline saves + identify + remote friends).
      // Re-read before each media request so changes apply immediately; welcome
      // capabilities refresh on next connection.
      _shareLibrary = await store.loadShareLibrary();
      _allowOfflineSaves = await store.loadAllowOfflineSaves();
      _allowRemoteFriends = await store.loadAllowRemoteFriends();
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

    // Stop online room first.
    await _stopOnlineRoom();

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
    _roomStateSeq = 0;
    _liveRoom = null;
    _lastRoomAllowed = null;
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
  ///
  /// If "Allow remote friends" changes while a room is open, starts/stops
  /// the online room accordingly.
  Future<void> reloadHostSettings() async {
    final store = ref.read(connectStoreProvider);
    _shareLibrary = await store.loadShareLibrary();
    _allowOfflineSaves = await store.loadAllowOfflineSaves();
    final allowRemoteFriends = await store.loadAllowRemoteFriends();
    _identifyAllowed = await IdentifySettings(
      store.settingsStore,
    ).allowPairedDevices();

    final wasRemote = _allowRemoteFriends;
    _allowRemoteFriends = allowRemoteFriends;

    if (!ref.mounted) return;
    for (final session in _sessions.values) {
      _sendWelcome(session);
    }

    // If the setting changed while a room is open, start/stop the online part.
    if (_liveRoom != null && _liveRoom!.isOpen) {
      if (allowRemoteFriends && !wasRemote) {
        _liveRoom = _liveRoom!.copyWith(allowRemote: true);
        state = state.copyWith(liveRoom: _liveRoom);
        unawaited(_startOnlineRoom());
      } else if (!allowRemoteFriends && wasRemote) {
        _liveRoom = _liveRoom!.copyWith(allowRemote: false);
        state = state.copyWith(liveRoom: _liveRoom);
        unawaited(_stopOnlineRoom());
      } else if (allowRemoteFriends && wasRemote) {
        // Setting stayed on; keep the flag in sync with the store.
        _liveRoom = _liveRoom!.copyWith(allowRemote: true);
        state = state.copyWith(liveRoom: _liveRoom);
      }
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
      session.role = ConnectHostSessionRole.paired;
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
    if (_liveRoom != null) {
      state = state.copyWith(
        liveRoom: _liveRoom?.copyWith(listeners: _roomListeners()),
      );
      _broadcastRoomState(force: true);
    }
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
      case final ConnectDiscoveryProbe probe:
        await _onDiscoveryProbe(session, probe);
      case final ConnectHello hello:
        await _onHello(session, hello);
      case final ConnectRoomJoin request:
        await _onRoomJoin(session, request);
      case ConnectRoomLeave():
        if (!session.isRoomGuest) return;
        await _onRoomLeave(session);
      case final ConnectPairRequest request:
        await _onPair(session, request);
      case final ConnectCommand command:
        if (!_requirePaired(session)) return;
        await _onCommand(session, command);
      case final ConnectPlayOnline request:
        if (!_requirePaired(session)) return;
        await _onPlayOnline(session, request);
      case final ConnectPlayTrack request:
        if (!_requirePaired(session)) return;
        await _onPlayTrack(session, request);
      case final ConnectOpenTrack request:
        if (!_requirePaired(session)) return;
        await _onOpenTrack(session, request);
      case final ConnectResolve request:
        if (!_requirePaired(session)) return;
        await _onResolve(session, request);
      case final ConnectLibraryPage request:
        if (!_requirePaired(session)) return;
        await _onLibraryPage(session, request);
      case final ConnectRecognize request:
        if (!_requirePaired(session)) return;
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
        _send(
          session,
          ConnectPong(
            sentAtMs: ping.sentAtMs,
            serverTimeMs: _now().millisecondsSinceEpoch,
          ),
        );
      default:
        // pong, state, paired/welcome from a confused peer: harmless.
        break;
    }
  }

  // ── Live room (LAN) ───────────────────────────────────────────────────

  /// Opens (or rotates into) a live room. Starts the LAN Connect listener if
  /// it is not already running. One active room per host.
  Future<void> openLiveRoom() async {
    if (_liveRoom != null && _liveRoom!.isOpen) return;
    if (state.status != ConnectHostStatus.listening) await start();
    if (!ref.mounted) return;
    final roomId = generateConnectToken(
      random: ref.read(connectRandomProvider),
    );
    final code = RoomCode(random: ref.read(connectRandomProvider)).generate();
    _liveRoom = LiveRoomInfo(
      roomId: roomId,
      code: code,
      isOpen: true,
      listeners: _roomListeners(),
      port: state.port,
      hostName: ref.read(connectDeviceNameProvider),
      allowRemote: _allowRemoteFriends,
    );
    _roomStateSeq = 0;
    _lastRoomAllowed = null;
    state = state.copyWith(liveRoom: _liveRoom);
    _broadcastRoomState(force: true);

    // Start online room if enabled and signed in.
    if (_allowRemoteFriends) {
      unawaited(_startOnlineRoom());
    }
  }

  /// Ends the room: notifies guests, revokes their media grants, closes guest
  /// sessions, and clears the room state. Paired peers are unaffected.
  Future<void> closeLiveRoom() async {
    final room = _liveRoom;
    if (room == null) return;

    // Stop online room first (broadcasts roomClosed to online guests).
    await _stopOnlineRoom();

    final guests = _sessions.values.where((s) => s.isRoomGuest).toList();
    for (final session in guests) {
      _send(session, const ConnectRoomClosed(reason: 'ended'));
      _mediaTokens.revokePeer(session.peer.id);
      await session.subscription?.cancel();
      await _closeQuietly(session.peer);
      _sessions.remove(session.peer.id);
    }
    _liveRoom = null;
    _lastRoomAllowed = null;
    if (!ref.mounted) return;
    state = state.copyWith(liveRoom: null, clearLiveRoom: true);
    _publishPeers();
  }

  // ── Live room (Online/Relay) ────────────────────────────────────────────

  /// Starts the online (relay) room: creates the Supabase room, subscribes to
  /// the topic, starts heartbeat and broadcast timers.
  Future<void> _startOnlineRoom() async {
    if (!ref.mounted || _liveRoom == null || !_liveRoom!.isOpen) return;
    if (_liveRoomRelay != null) return; // Already starting or started.

    // Check account is configured and signed in.
    final account = ref.read(accountGatewayProvider);
    if (account == null || !account.isConfigured || account.currentUser == null) {
      _setOnlineError('Sign in to join rooms from anywhere.');
      return;
    }

    final store = ref.read(connectStoreProvider);
    final relay = LiveRoomRelay(account: account, store: store);
    _liveRoomRelay = relay;
    _liveRoom = _liveRoom!.copyWith(
      onlineStarting: true,
      allowRemote: true,
      clearOnlineError: true,
    );
    state = state.copyWith(liveRoom: _liveRoom);

    String? createdRoomId;
    try {
      final result = await relay.createRoom(
        name: _liveRoom!.hostName ?? _hostName(),
        isPrivate: false,
      );
      createdRoomId = result.roomId;

      // The room was closed or the toggle flipped while create was in flight.
      if (!ref.mounted ||
          _liveRoom == null ||
          !_liveRoom!.isOpen ||
          !identical(_liveRoomRelay, relay)) {
        await _endOrphanedOnlineRoom(account, store, result.roomId);
        relay.dispose();
        return;
      }

      _liveRoom = _liveRoom!.copyWith(
        onlineRoomId: result.roomId,
        onlineCode: result.code,
        onlineStarting: false,
        allowRemote: true,
        clearOnlineError: true,
      );
      state = state.copyWith(liveRoom: _liveRoom);

      // Wait for the topic join before sending roomJoin/welcome traffic.
      final stream = await relay.subscribe(result.roomId);
      if (!ref.mounted ||
          _liveRoom == null ||
          !_liveRoom!.isOpen ||
          !identical(_liveRoomRelay, relay)) {
        await _endOrphanedOnlineRoom(account, store, result.roomId);
        relay.dispose();
        return;
      }

      const lostMessage =
          'Lost connection to the relay. Online guests disconnected.';
      _onlineRoomSubscription = stream.listen(
        _onOnlineFrame,
        onError: (Object _) {
          if (identical(_liveRoomRelay, relay)) {
            unawaited(_failOnlineRoom(lostMessage));
          }
        },
        onDone: () {
          if (identical(_liveRoomRelay, relay)) {
            unawaited(_failOnlineRoom(lostMessage));
          }
        },
      );

      // Send immediate heartbeat, then every ~15s.
      await relay.heartbeat(result.roomId);
      _onlineHeartbeatTimer?.cancel();
      _onlineHeartbeatTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _onlineHeartbeat(),
      );

      // Broadcast room state to online guests immediately, then throttled.
      _lastOnlineBroadcastAt = null;
      _broadcastOnlineRoomState(force: true);
      _onlineBroadcastTimer?.cancel();
      _onlineBroadcastTimer = Timer.periodic(
        connectRelayStateInterval,
        (_) => _broadcastOnlineRoomState(),
      );
    } catch (error) {
      // A room created before the failure must not stay joinable.
      if (createdRoomId != null) {
        await _endOrphanedOnlineRoom(account, store, createdRoomId);
      }
      relay.dispose();
      if (!identical(_liveRoomRelay, relay)) return;
      _liveRoomRelay = null;
      if (!ref.mounted || _liveRoom == null) return;
      _setOnlineError(_friendlyOnlineError(error));
    }
  }

  /// Ends a Supabase room row with a short-lived relay (used when startup
  /// failed or raced with closing/toggling the room off).
  Future<void> _endOrphanedOnlineRoom(
    AccountGateway account,
    ConnectStore store,
    String roomId,
  ) async {
    final cleanup = LiveRoomRelay(account: account, store: store);
    try {
      await cleanup.endRoom(roomId);
    } catch (_) {
      // Best effort: the host heartbeat ages out of browse within 60s.
    } finally {
      cleanup.dispose();
    }
  }

  /// Stops the online room: unsubscribes, ends the Supabase room, cleans up.
  /// When [error] is non-null the failed state stays visible in the host UI.
  Future<void> _stopOnlineRoom({String? error}) async {
    _onlineHeartbeatTimer?.cancel();
    _onlineHeartbeatTimer = null;
    _onlineBroadcastTimer?.cancel();
    _onlineBroadcastTimer = null;

    final roomId = _liveRoom?.onlineRoomId;
    final relay = _liveRoomRelay;
    _liveRoomRelay = null;

    await _onlineRoomSubscription?.cancel();
    _onlineRoomSubscription = null;

    if (roomId != null && relay != null) {
      // Broadcast roomClosed to online guests before ending.
      try {
        await relay.sendFrame(
          roomId: roomId,
          from: _hostId,
          frame: const ConnectRoomClosed(reason: 'ended').toJson(),
        );
      } catch (_) {}
      try {
        await relay.endRoom(roomId);
      } catch (_) {}
      try {
        await relay.unsubscribe(roomId);
      } catch (_) {}
    }
    relay?.dispose();

    // Online peer sessions are backed by the topic that just went away.
    _dropOnlineGuests();

    if (_liveRoom != null) {
      _liveRoom = _liveRoom!.copyWith(
        allowRemote: _allowRemoteFriends,
        onlineStarting: false,
        clearOnlineRoomId: true,
        clearOnlineCode: true,
        onlineError: error,
        clearOnlineError: error == null,
      );
      if (ref.mounted) {
        state = state.copyWith(liveRoom: _liveRoom);
      }
    }
  }

  /// Handles a relay subscription failure: keeps the LAN room alive, shows the
  /// error in the host UI and tears the online side down.
  Future<void> _failOnlineRoom(String message) async {
    if (!ref.mounted || _liveRoom == null) return;
    await _stopOnlineRoom(error: message);
    _broadcastRoomState(force: true);
  }

  /// Removes all relay-backed guest sessions (topic failed or stopped).
  void _dropOnlineGuests() {
    final onlineIds = [
      for (final entry in _sessions.entries)
        if (entry.value.peer is _OnlineRelayPeer) entry.key,
    ];
    if (onlineIds.isEmpty) return;
    for (final id in onlineIds) {
      final session = _sessions.remove(id);
      if (session == null) continue;
      _mediaTokens.revokePeer(id);
      unawaited(session.subscription?.cancel());
      unawaited(_closeQuietly(session.peer));
    }
    _publishPeers();
  }

  /// Sends a heartbeat for the online room.
  Future<void> _onlineHeartbeat() async {
    final roomId = _liveRoom?.onlineRoomId;
    final relay = _liveRoomRelay;
    if (roomId == null || relay == null) return;
    try {
      await relay.heartbeat(roomId);
    } catch (error) {
      _setOnlineError(_friendlyOnlineError(error));
    }
  }

  /// Broadcasts room state to online guests via the relay topic.
  /// Throttled to connectRelayStateInterval (~4s) unless forced.
  void _broadcastOnlineRoomState({bool force = false}) {
    if (!ref.mounted) return;
    final room = _liveRoom;
    final relay = _liveRoomRelay;
    if (room == null || !room.isOpen || room.onlineRoomId == null || relay == null) {
      return;
    }
    final now = _now();
    if (!force) {
      final last = _lastOnlineBroadcastAt;
      if (last != null && now.difference(last) < connectRelayStateInterval) {
        return;
      }
    }
    _lastOnlineBroadcastAt = now;

    // Signed YouTube URLs never cross the Supabase relay: online guests
    // resolve the track on their own connection. LAN guests get the URL via
    // `_roomState(includeStream: true)` so a cold join starts immediately.
    final roomState = _roomState(seq: ++_roomStateSeq, includeStream: false);
    final frame = _roomStateMessage(roomState).toJson();

    // Send to all online guests (broadcast without 'to' field).
    unawaited(relay.sendFrame(
      roomId: room.onlineRoomId!,
      from: _hostId,
      frame: frame,
    ));
  }

  /// Handles incoming frames from the online room topic.
  /// Frames have envelope {from, to?, frame}.
  void _onOnlineFrame(Map<String, dynamic> payload) {
    if (!ref.mounted || _liveRoom == null || !_liveRoom!.isOpen) return;

    final from = payload['from'] as String?;
    final to = payload['to'] as String?;
    final frameMap = payload['frame'] as Map<String, dynamic>?;

    if (from == null || frameMap == null) return;
    // Ignore our own echoes.
    if (from == _hostId) return;
    // Ignore frames addressed to another guest.
    if (to != null && to.isNotEmpty && to != _hostId) return;

    ConnectMessage message;
    try {
      message = ConnectMessage.decode(frameMap);
    } on ConnectProtocolException {
      return;
    }

    switch (message) {
      case final ConnectRoomJoin join:
        _onOnlineRoomJoin(from, join);
        break;
      case final ConnectPing ping:
        _onOnlinePing(from, ping);
        break;
      case ConnectPong():
        // Guest pong; we don't need to track guest clock offset.
        break;
      case ConnectRoomLeave():
        _onOnlineRoomLeave(from);
        break;
      default:
        // Drop other frames (command, playTrack, etc.) from room guests.
        break;
    }
  }

  /// Handles an online guest joining.
  /// Creates a fake peer session backed by the relay topic.
  void _onOnlineRoomJoin(String guestUserId, ConnectRoomJoin join) {
    if (!ref.mounted || _liveRoom == null || !_liveRoom!.isOpen) return;
    final relay = _liveRoomRelay;
    if (relay == null || _liveRoom!.onlineRoomId == null) return;

    // Create a fake peer for this online guest.
    final peerId = 'live:$guestUserId';
    final displayName =
        join.displayName.isNotEmpty ? join.displayName : 'Listener';
    final existing = _sessions[peerId];
    if (existing != null) {
      // Duplicate roomJoin (e.g. reconnect): refresh the name and resend
      // welcome + media grant instead of leaking the old session.
      existing.roomGuestName = displayName;
      existing.deviceName = displayName;
      _sendRoomWelcome(existing);
      final grant = _mediaTokens.mint(
        peerId,
        allowedTrackIds: _currentAllowedTrackIds(),
      );
      _send(
        existing,
        ConnectMediaGrant(token: grant.token, expiresAtMs: grant.expiresAtMs),
      );
      _broadcastOnlineRoomState(force: true);
      return;
    }

    // Enforce max 8 online guests (DB enforces too, but check early).
    final onlineGuestCount = _sessions.values
        .where((s) => s.isRoomGuest && s.peer is _OnlineRelayPeer)
        .length;
    if (onlineGuestCount >= 8) {
      // Send roomFull error to this guest.
      unawaited(relay.sendFrame(
        roomId: _liveRoom!.onlineRoomId!,
        from: _hostId,
        to: guestUserId,
        frame: const ConnectError(
          code: 'roomFull',
          message: 'This room is full.',
        ).toJson(),
      ));
      return;
    }

    final peer = _OnlineRelayPeer(
      id: peerId,
      label: 'Online · ${join.displayName.isNotEmpty ? join.displayName : 'Listener'}',
      guestUserId: guestUserId,
      roomId: _liveRoom!.onlineRoomId!,
      relay: relay,
      hostId: _hostId,
    );

    final session = _HostSession(peer: peer);
    session.role = ConnectHostSessionRole.roomGuest;
    session.roomGuestName = displayName;
    session.roomId = _liveRoom!.roomId;
    session.deviceName = session.roomGuestName;
    session.relay = true;
    session.authenticated = true; // Topic membership proves identity.

    _sessions[peerId] = session;

    // Send welcome + media grant.
    _sendRoomWelcome(session);
    final grant = _mediaTokens.mint(
      session.peer.id,
      allowedTrackIds: _currentAllowedTrackIds(),
    );
    _send(
      session,
      ConnectMediaGrant(token: grant.token, expiresAtMs: grant.expiresAtMs),
    );

    _publishPeers();
    state = state.copyWith(
      liveRoom: _liveRoom!.copyWith(listeners: _roomListeners()),
    );
    _broadcastRoomState(force: true);
    _broadcastOnlineRoomState(force: true);
  }

  /// Handles an online guest ping: replies with pong including serverTimeMs.
  void _onOnlinePing(String guestUserId, ConnectPing ping) {
    final roomId = _liveRoom?.onlineRoomId;
    final relay = _liveRoomRelay;
    if (roomId == null || relay == null) return;
    unawaited(relay.sendFrame(
      roomId: roomId,
      from: _hostId,
      to: guestUserId,
      frame: ConnectPong(
        sentAtMs: ping.sentAtMs,
        serverTimeMs: _now().millisecondsSinceEpoch,
      ).toJson(),
    ));
  }

  /// Handles an online guest leaving.
  void _onOnlineRoomLeave(String guestUserId) {
    final peerId = 'live:$guestUserId';
    final session = _sessions.remove(peerId);
    if (session != null) {
      _mediaTokens.revokePeer(peerId);
      unawaited(session.subscription?.cancel());
      unawaited(_closeQuietly(session.peer));
    }
    _publishPeers();
    if (_liveRoom != null) {
      _liveRoom = _liveRoom!.copyWith(listeners: _roomListeners());
      if (ref.mounted) {
        state = state.copyWith(liveRoom: _liveRoom);
      }
    }
    _broadcastRoomState(force: true);
    _broadcastOnlineRoomState(force: true);
  }

  /// Sets an online error message in the UI (LAN room unaffected).
  void _setOnlineError(String message) {
    if (!ref.mounted || _liveRoom == null) return;
    _liveRoom = _liveRoom!.copyWith(onlineError: message, onlineStarting: false);
    state = state.copyWith(liveRoom: _liveRoom);
  }

  /// Maps common errors to friendly messages.
  String _friendlyOnlineError(Object error) {
    if (error is LiveRoomRelayException) return error.message;
    final raw = error.toString().toLowerCase();
    if (raw.contains('not signed in') ||
        raw.contains('jwt') ||
        raw.contains('unauthori') ||
        raw.contains('permission denied')) {
      return 'Sign in to join rooms from anywhere.';
    }
    if (raw.contains('room full') || raw.contains('roomfull')) {
      return 'This room is full.';
    }
    if (raw.contains('unknown or ended') || raw.contains('unknown room')) {
      return 'No live room with that code.';
    }
    if (raw.contains('too many attempts')) {
      return 'Too many tries. Wait a moment and try again.';
    }
    return 'Online room unavailable. LAN room still works.';
  }

  /// Kicks one room guest by peer id.
  Future<void> kickRoomGuest(String peerId) async {
    final session = _sessions[peerId];
    if (session == null || !session.isRoomGuest) return;

    // If this is an online guest (has a userId from Supabase), kick via relay.
    // Online guests have peer.id like 'live:<userId>'.
    if (_liveRoomRelay != null &&
        _liveRoom?.onlineRoomId != null &&
        session.peer.id.startsWith('live:')) {
      final guestUserId = session.peer.id.substring('live:'.length);
      try {
        await _liveRoomRelay!.kickGuest(_liveRoom!.onlineRoomId!, guestUserId);
        await _liveRoomRelay!.sendKick(_liveRoom!.onlineRoomId!, guestUserId);
      } catch (_) {
        // Best effort; the membership delete is what really ends access.
      }
    }

    _send(session, const ConnectRoomClosed(reason: 'kicked'));
    _mediaTokens.revokePeer(peerId);
    await session.subscription?.cancel();
    await _closeQuietly(session.peer);
    _sessions.remove(peerId);
    if (!ref.mounted) return;
    state = state.copyWith(
      liveRoom: _liveRoom?.copyWith(listeners: _roomListeners()),
    );
    _publishPeers();
    _broadcastRoomState(force: true);
    _broadcastOnlineRoomState(force: true);
  }

  /// A client probed for a live room over the Connect WebSocket (port 8787).
  /// Responds with room info if a room is open. The client closes the session
  /// after receiving the response, so we don't close here (avoids clipping
  /// the outbound frame).
  Future<void> _onDiscoveryProbe(
    _HostSession session,
    ConnectDiscoveryProbe probe,
  ) async {
    final room = _liveRoom;
    if (room == null || !room.isOpen) {
      // No room open — send empty response so the client knows the host is
      // reachable but not hosting.
      _send(
        session,
        ConnectDiscoveryResponse(
          roomId: '',
          code: '',
          hostName: '',
          port: state.port,
        ),
      );
      return;
    }

    // If a specific code was requested, only respond if it matches.
    if (probe.code != null && probe.code!.toUpperCase() != room.code) {
      _send(
        session,
        ConnectDiscoveryResponse(
          roomId: '',
          code: '',
          hostName: '',
          port: state.port,
        ),
      );
      return;
    }

    final response = ConnectDiscoveryResponse(
      roomId: room.roomId,
      code: room.code,
      hostName: room.hostName ?? '',
      port: room.port ?? state.port,
      nowPlaying: null,
      onlineRoomId: room.onlineRoomId,
      listeners: room.listeners,
    );
    _send(session, response);
    // Let the client close after receiving; onDone will clean up the session.
  }

  /// A room guest asked to join by code. Code is an opaque invite token.
  Future<void> _onRoomJoin(
    _HostSession session,
    ConnectRoomJoin request,
  ) async {
    // Only a fresh, unauthenticated session can become a room guest.
    if (session.role != ConnectHostSessionRole.unauthenticated) return;
    final room = _liveRoom;
    if (room == null || !room.isOpen) {
      _send(
        session,
        const ConnectError(
          code: 'notAllowed',
          message: 'No live room is open.',
        ),
      );
      return;
    }
    final normalized = RoomCode().normalize(request.code);
    if (!_secureEquals(room.code, normalized)) {
      // Count via the room-code rate limiter.
      final locked = _roomCode.recordFailure(session.peer.id);
      _send(
        session,
        ConnectError(
          code: locked ? 'rateLimited' : 'badCode',
          message: locked
              ? 'Too many tries. Wait a moment and try again.'
              : 'No live room with that code.',
        ),
      );
      return;
    }
    // A correct code clears any prior failures for this device.
    _roomCode.clearFailures(session.peer.id);

    final guestCount = _sessions.values.where((s) => s.isRoomGuest).length;
    if (guestCount >= 16) {
      _send(
        session,
        const ConnectError(code: 'roomFull', message: 'This room is full.'),
      );
      return;
    }

    session.role = ConnectHostSessionRole.roomGuest;
    session.roomGuestName = request.displayName.isNotEmpty
        ? request.displayName
        : 'Listener';
    session.roomId = room.roomId;
    session.deviceName = session.roomGuestName;
    // Room guests are room-scoped only: not authenticated as paired peers.

    _sendRoomWelcome(session);
    final grant = _mediaTokens.mint(
      session.peer.id,
      allowedTrackIds: _currentAllowedTrackIds(),
    );
    _send(
      session,
      ConnectMediaGrant(token: grant.token, expiresAtMs: grant.expiresAtMs),
    );
    _publishPeers();
    state = state.copyWith(
      liveRoom: _liveRoom?.copyWith(listeners: _roomListeners()),
    );
    _broadcastRoomState(force: true);
  }

  /// A room guest left (or is being tidied up after a kick/end).
  Future<void> _onRoomLeave(_HostSession session) async {
    _mediaTokens.revokePeer(session.peer.id);
    session.role = ConnectHostSessionRole.unauthenticated;
    session.roomGuestName = null;
    session.roomId = null;
    session.deviceName = session.peer.label;
    session.authenticated = false;
    _publishPeers();
    state = state.copyWith(
      liveRoom: _liveRoom?.copyWith(listeners: _roomListeners()),
    );
    _broadcastRoomState(force: true);
  }

  void _sendRoomWelcome(_HostSession session) {
    _send(
      session,
      ConnectRoomWelcome(
        roomId: _liveRoom!.roomId,
        code: _liveRoom!.code,
        hostName: _hostName(),
        role: 'guest',
        listeners: _roomListeners(),
        state: _roomState(
          seq: _roomStateSeq,
          includeStream: session.peer is! _OnlineRelayPeer,
        ),
      ),
    );
  }

  /// Builds the current [RoomState] from the playback bridge snapshot plus the
  /// room's listener list.
  RoomState _roomState({required int seq, bool includeStream = true}) {
    final playback = _snapshot();
    return RoomState(
      roomId: _liveRoom!.roomId,
      seq: seq,
      serverTimeMs: _now().millisecondsSinceEpoch,
      playing: playback.playing,
      positionMs: playback.positionMs,
      durationMs: playback.durationMs,
      track: _trackFromSnapshot(playback, includeStream: includeStream),
      listeners: _roomListeners(),
    );
  }

  /// Maps the host's current playback item to a [RoomTrack]. Returns null when
  /// the item cannot be mapped (the guest then shows its placeholder).
  RoomTrack? _trackFromSnapshot(
    ConnectPlaybackSnapshot playback, {
    bool includeStream = true,
  }) {
    final mediaId = playback.mediaId;
    final title = playback.title ?? '';
    final artist = playback.artist ?? '';
    final artUrl = playback.artUrl;

    if (mediaId != null && mediaId.startsWith('youtube:')) {
      return RoomTrack(
        source: 'youtube',
        id: mediaId.substring('youtube:'.length),
        title: title,
        artist: artist,
        durationMs: playback.durationMs,
        artUrl: artUrl,
        streamUrl: includeStream ? playback.streamUrl : null,
        streamHeaders: includeStream ? playback.streamHeaders : null,
      );
    }

    // Local playback ids are content/file URIs; the library row id travels in
    // `trackId`, which is what guests need to fetch `/media/<token>/<id>`.
    final trackId = playback.trackId;
    if (trackId != null && trackId > 0) {
      return RoomTrack(
        source: 'local',
        id: '$trackId',
        title: title,
        artist: artist,
        durationMs: playback.durationMs,
        artUrl: artUrl,
      );
    }

    if (mediaId != null && mediaId.startsWith('local:')) {
      return RoomTrack(
        source: 'local',
        id: mediaId.substring('local:'.length),
        title: title,
        artist: artist,
        durationMs: playback.durationMs,
        artUrl: artUrl,
      );
    }

    return null;
  }

  /// Host first, then room guests, as [RoomListener]s.
  List<RoomListener> _roomListeners() {
    final listeners = <RoomListener>[
      RoomListener(
        id: _hostId.isNotEmpty ? _hostId : 'host',
        name: _hostName(),
        isHost: true,
      ),
    ];
    for (final session in _sessions.values) {
      if (session.isRoomGuest && session.roomGuestName != null) {
        listeners.add(
          RoomListener(
            id: session.peer.id,
            name: session.roomGuestName!,
            isHost: false,
          ),
        );
      }
    }
    return listeners;
  }

  /// Track ids the room's guests may fetch over `/media/`. Only the current
  /// local track id is reported (L2 keeps this minimal; the full queue id set
  /// can be added later without changing the seam).
  Set<int> _currentAllowedTrackIds() {
    final playback = _snapshot();
    // Local library items carry the row id in `trackId`; `mediaId` is a
    // content/file URI. `local:<id>` stays as the legacy fallback.
    final trackId = playback.trackId;
    if (trackId != null && trackId > 0) return <int>{trackId};
    final mediaId = playback.mediaId;
    if (mediaId == null || !mediaId.startsWith('local:')) return <int>{};
    final id = int.tryParse(mediaId.substring('local:'.length));
    return id == null ? <int>{} : <int>{id};
  }

  /// Re-mints room guest media grants when the allowed-track set changes
  /// (e.g. a new local track starts). Called from the state broadcast.
  void _updateRoomMediaScope() {
    final allowed = _currentAllowedTrackIds();
    if (_setEquals(_lastRoomAllowed, allowed)) return;
    _lastRoomAllowed = allowed;
    for (final session in _sessions.values) {
      if (!session.isRoomGuest) continue;
      _mediaTokens.setAllowedTrackIds(session.peer.id, allowed);
    }
  }

  bool _setEquals(Set<int>? a, Set<int>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    return a.every(b.contains);
  }

  /// Broadcasts [ConnectRoomState] to every room guest and [ConnectState] to
  /// every paired peer, immediately when [force] and on the host tick.
  void _broadcastRoomState({bool force = false}) {
    if (!ref.mounted) return;
    final room = _liveRoom;
    if (room == null || !room.isOpen) return;
    final now = _now();
    final roomState = _roomState(seq: ++_roomStateSeq);
    _updateRoomMediaScope();
    for (final session in _sessions.values.toList(growable: false)) {
      // Online guests are driven by the 4-second _broadcastOnlineRoomState
      // timer instead; sending them every LAN tick would burn free-tier
      // Realtime messages and double-advance the room state sequence.
      if (session.isRoomGuest && session.peer is! _OnlineRelayPeer) {
        if (!force) {
          final last = session.lastStateSentAt;
          if (last != null && now.difference(last) < connectStateTick) {
            continue;
          }
        }
        session.lastStateSentAt = now;
        _send(session, _roomStateMessage(roomState));
      } else if (session.isPaired) {
        // Paired peers keep getting ConnectState on the normal tick path.
      }
    }
  }

  ConnectMessage _roomStateMessage(RoomState state) => ConnectRoomState(
    roomId: state.roomId,
    seq: state.seq,
    serverTimeMs: state.serverTimeMs,
    playing: state.playing,
    positionMs: state.positionMs,
    durationMs: state.durationMs,
    track: state.track,
    listeners: state.listeners,
  );

  /// Room-code join rate limiter (5 wrong codes/min/device, 30s lockout).
  final RoomCode _roomCode = RoomCode();

  Future<void> _onHello(_HostSession session, ConnectHello hello) async {
    if (session.relay) {
      // The relay already authenticated this phone. Neither a missing token
      // nor a stale one may trigger the LAN code handshake.
      session.authenticated = true;
      session.role = ConnectHostSessionRole.paired;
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
        session.role = ConnectHostSessionRole.paired;
        session.deviceId = paired.deviceId;
        session.deviceName = paired.deviceName;
        _publishPeers();
        _sendWelcome(session);
        return;
      }
    }

    // A room guest that re-sends hello keeps its room-scoped role; everyone
    // else falls back to an unauthenticated (not yet paired) session.
    if (session.role != ConnectHostSessionRole.roomGuest) {
      session.role = ConnectHostSessionRole.unauthenticated;
      session.authenticated = false;
    }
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
    session.role = ConnectHostSessionRole.paired;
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
          if (c != ConnectCapabilities.recognize ||
              (_identifyAllowed && isDesktop))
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
        _notice(ConnectHostNoticeKind.playing, 'Playing "${match.title}".');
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
      _notice(ConnectHostNoticeKind.failed, 'Could not play: ${error.message}');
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
    // Room guests get ConnectRoomState on the same tick.
    _broadcastRoomState();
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

  /// True only for a fully paired, authenticated session. Unpaired peers get
  /// an explicit `authRequired` error; room guests are silently ignored since
  /// their role is scoped to the live room.
  bool _requirePaired(_HostSession session) {
    if (session.isPaired) return true;
    if (session.isRoomGuest) return false;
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
