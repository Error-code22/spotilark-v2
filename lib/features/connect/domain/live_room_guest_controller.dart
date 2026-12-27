/// Controller for managing a live room guest session.
///
/// Handles WebSocket connection, message processing, room state application,
/// and playback following. Uses Riverpod Notifier pattern.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/account_gateway.dart';
import '../../../core/auth/account_providers.dart';
import '../../../core/audio/audio_handler.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/stream_models.dart';
import '../../streaming/streaming_providers.dart';
import 'connect_models.dart';
import 'connect_protocol.dart';
import '../data/connect_providers.dart';
import '../data/live_room_relay.dart';

/// State for the live room guest controller.
class LiveRoomGuestState {
  const LiveRoomGuestState({
    this.status = LiveRoomStatus.idle,
    this.error,
    this.roomId,
    this.code,
    this.hostName = '',
    this.listeners = const <RoomListener>[],
    this.latestRoomState = const RoomState(
      roomId: '',
      seq: 0,
      serverTimeMs: 0,
      playing: false,
      positionMs: 0,
      durationMs: 0,
      track: null,
      listeners: [],
    ),
    this.clockOffsetMs,
    this.syncing = false,
    this.displayName = '',
    this.isRemote = false,
    this.silentForLocalTrack = false,
  });

  /// Current status of the guest session.
  final LiveRoomStatus status;

  /// Error message, if any.
  final String? error;

  /// The room id, if joined.
  final String? roomId;

  /// The current 6-character room code (LAN) or 43-char invite code (online).
  final String? code;

  /// The host's display name.
  final String hostName;

  /// The list of listeners in the room.
  final List<RoomListener> listeners;

  /// The latest room state from the host.
  final RoomState latestRoomState;

  /// Estimated clock offset in milliseconds (from ping/pong).
  final int? clockOffsetMs;

  /// Whether we are currently syncing (awaiting alignment).
  final bool syncing;

  /// The display name this guest used when joining.
  final String displayName;

  /// Whether this is an online (relay) room join.
  final bool isRemote;

  /// True when the current track is local and we're remote -> silent with banner.
  final bool silentForLocalTrack;

  LiveRoomGuestState copyWith({
    LiveRoomStatus? status,
    String? error,
    String? roomId,
    String? code,
    String? hostName,
    List<RoomListener>? listeners,
    RoomState? latestRoomState,
    int? clockOffsetMs,
    bool? syncing,
    String? displayName,
    bool? isRemote,
    bool? silentForLocalTrack,
  }) {
    return LiveRoomGuestState(
      status: status ?? this.status,
      error: error ?? this.error,
      roomId: roomId ?? this.roomId,
      code: code ?? this.code,
      hostName: hostName ?? this.hostName,
      listeners: listeners ?? this.listeners,
      latestRoomState: latestRoomState ?? this.latestRoomState,
      clockOffsetMs: clockOffsetMs ?? this.clockOffsetMs,
      syncing: syncing ?? this.syncing,
      displayName: displayName ?? this.displayName,
      isRemote: isRemote ?? this.isRemote,
      silentForLocalTrack: silentForLocalTrack ?? this.silentForLocalTrack,
    );
  }
}

/// Status of the live room guest session.
enum LiveRoomStatus {
  /// Not connected or not in a room.
  idle,
  /// Connecting to the host's WebSocket.
  connecting,
  /// Joining a room (sent roomJoin, waiting for roomWelcome).
  joining,
  /// Successfully joined the room.
  joined,
  /// The room ended or connection lost.
  ended,
  /// A connection or join error occurred.
  error,
}

/// Handles inbound Connect frames for a room guest session.
///
/// The handler holds a reference to the controller and delegates state
/// updates to it (state is only mutable from within the Notifier).
class _RoomGuestFrameHandler {
  _RoomGuestFrameHandler(this.controller);

  final LiveRoomGuestController controller;

  /// Process an incoming Connect frame.
  void processFrame(ConnectMessage message, {required DateTime receivedAt }) {
    switch (message) {
      case final ConnectRoomJoin join:
        _onRoomJoin(join);
        break;
      case final ConnectRoomWelcome welcome:
        _onRoomWelcome(welcome, receivedAt: receivedAt);
        break;
      case final ConnectRoomState state:
        _onRoomState(state, receivedAt: receivedAt);
        break;
      case final ConnectRoomClosed closed:
        _onRoomClosed(closed);
        break;
      case final ConnectMediaGrant grant:
        _onMediaGrant(grant);
        break;
      case final ConnectError error:
        controller._handleError(error.message);
        break;
      case final ConnectPing ping:
        _onPing(ping, receivedAt: receivedAt);
        break;
      case final ConnectPong pong:
        _onPong(pong, receivedAt: receivedAt);
        break;
      default:
        // Drop command/playTrack/etc. for room guests
        break;
    }
  }

  void _onRoomJoin(ConnectRoomJoin join) {
    // Only accept roomJoin when not yet joined
    if (controller.currentState.status == LiveRoomStatus.joined ||
        controller.currentState.status == LiveRoomStatus.joining) {
      return;
    }
    controller._addLog('roomJoin: ${join.code} by ${join.displayName}');
  }

  void _onRoomWelcome(ConnectRoomWelcome welcome, {required DateTime receivedAt }) {
    controller._joinTimeout?.cancel();

    controller._setState((s) => s.copyWith(
      status: LiveRoomStatus.joined,
      roomId: welcome.roomId,
      code: welcome.code,
      hostName: welcome.hostName,
      listeners: welcome.listeners,
      latestRoomState: welcome.state,
      displayName: welcome.role == 'guest' ? controller._joinDisplayName : '',
      error: null,
      syncing: false,
    ));

    // Start ping/pong timer and measure the clock offset immediately, so the
    // first state can be positioned against the host's clock.
    controller._startPingTimer();
    controller._sendPingNow();

    // Apply initial state
    controller._applyState(welcome.state);

    controller._addLog('joined room ${welcome.roomId}');
  }

  void _onRoomState(ConnectRoomState state, {required DateTime receivedAt }) {
    // Ignore stale state (lower seq)
    if (state.seq <= controller.currentState.latestRoomState.seq) return;

    controller._setState((s) => s.copyWith(
      latestRoomState: RoomState(
        roomId: state.roomId,
        seq: state.seq,
        serverTimeMs: state.serverTimeMs,
        playing: state.playing,
        positionMs: state.positionMs,
        durationMs: state.durationMs,
        track: state.track,
        listeners: state.listeners,
      ),
      syncing: true,
    ));

    // Apply state to playback
    controller._applyState(RoomState(
      roomId: state.roomId,
      seq: state.seq,
      serverTimeMs: state.serverTimeMs,
      playing: state.playing,
      positionMs: state.positionMs,
      durationMs: state.durationMs,
      track: state.track,
      listeners: state.listeners,
    ));

    // Update syncing state
    controller._setState((s) => s.copyWith(
      syncing: false,
      clockOffsetMs: s.clockOffsetMs,
    ));

    controller._addLog('room state seq=${state.seq} playing=${state.playing} pos=${state.positionMs}');
  }

  void _onRoomClosed(ConnectRoomClosed closed) {
    String? error;
    switch (closed.reason) {
      case 'kicked':
        error = 'The host removed you from the room.';
        break;
      case 'ended':
        error = controller.currentState.isRemote ? null : 'The host ended the room.';
        break;
      default:
        error = 'Room closed: ${closed.reason}';
    }

    controller._setState((s) => s.copyWith(
      status: LiveRoomStatus.ended,
      error: error,
      roomId: null,
      code: null,
      listeners: [],
      latestRoomState: const RoomState(
        roomId: '',
        seq: 0,
        serverTimeMs: 0,
        playing: false,
        positionMs: 0,
        durationMs: 0,
        track: null,
        listeners: [],
      ),
      syncing: false,
      silentForLocalTrack: false,
    ));

    controller._stopPingTimer();
    unawaited(controller._stopFollowing());
    unawaited(controller._closeSocket());
    unawaited(controller._cleanupRelay());
    controller._addLog('room closed: ${closed.reason}');
  }

  void _onMediaGrant(ConnectMediaGrant grant) {
    controller._mediaToken = grant.token;
    controller._mediaTokenExpiresAtMs = grant.expiresAtMs;
    controller._addLog('media grant received (expires ${grant.expiresAtMs})');
  }

  void _onPing(ConnectPing ping, {required DateTime receivedAt }) {
    // Reply so the host can measure round-trip latency too.
    controller._sendMessage(
      ConnectPong(
        sentAtMs: ping.sentAtMs,
        serverTimeMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void _onPong(ConnectPong pong, {required DateTime receivedAt }) {
    // Update clock offset estimation using serverTimeMs from the pong.
    final serverTimeMs = pong.serverTimeMs;
    if (serverTimeMs == null) return;
    final receivedMs = receivedAt.millisecondsSinceEpoch;
    final rttMs = receivedMs - pong.sentAtMs;
    final offsetMs = pong.sentAtMs > 0 && rttMs >= 0 && rttMs < 30000
        ? controller.estimateClockOffset(
            sentAtMs: pong.sentAtMs,
            serverTimeMs: serverTimeMs,
            roundTripMs: rttMs,
          )
        : serverTimeMs - receivedMs;
    controller._setState((s) => s.copyWith(
      clockOffsetMs: offsetMs,
    ));
    controller._addLog('pong offset=$offsetMs serverTime=$serverTimeMs');
  }
}

/// Controller for managing a live room guest session.
///
/// Handles WebSocket connection, message processing, room state application,
/// and playback following. Uses Riverpod Notifier pattern.
class LiveRoomGuestController extends Notifier<LiveRoomGuestState> {
  LiveRoomGuestController();

  // Socket and timers
  WebSocket? _socket;
  Timer? _pingTimer;
  Timer? _joinTimeout;

  // Frame handler
  _RoomGuestFrameHandler? _frameHandler;

  // Clock offset estimation (lowest-RTT sample of last 5)
  final List<int> _rttSamples = <int>[];

  // Connection metadata
  String? _joinCode;
  String _joinDisplayName = 'Listener';
  String? _host;
  int _port = 8787;

  // Media access for host-local tracks
  String? _mediaToken;
  int _mediaTokenExpiresAtMs = 0;

  // Guest playback following
  String? _roomTrackKey;
  bool _following = false;
  double _nudgeSpeed = 1.0;
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);

  // Online (relay) connection
  LiveRoomRelayApi? _relay;
  StreamSubscription<Map<String, dynamic>>? _relaySubscription;
  Timer? _relayHeartbeatTimer;
  Timer? _relayDeadTimer;
  DateTime? _lastHostFrameAt;
  String? _onlineRoomId;

  /// Read-only state snapshot for the frame handler.
  LiveRoomGuestState get currentState => state;

  /// Start joining a room with [host], [port], [code], and [displayName].
  /// This is the LAN join path (existing behavior).
  Future<void> join({
    required String host,
    required int port,
    required String code,
    required String displayName,
  }) async {
    _joinTimeout?.cancel();
    _stopPingTimer();
    await _closeSocket();
    await _cleanupRelay();

    _frameHandler = _RoomGuestFrameHandler(this);
    _joinCode = code;
    _joinDisplayName = displayName;
    _host = host;
    _port = port;
    _mediaToken = null;
    _mediaTokenExpiresAtMs = 0;
    _roomTrackKey = null;
    _nudgeSpeed = 1.0;
    _following = false;
    state = LiveRoomGuestState(
      status: LiveRoomStatus.connecting,
      displayName: displayName,
    );

    final uri = 'ws://$host:$port/connect';
    final WebSocket socket;
    try {
      socket = await WebSocket.connect(
        uri,
      ).timeout(const Duration(seconds: 6));
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        status: LiveRoomStatus.error,
        error: "Couldn't reach $host:$port. Is the host still live?",
      );
      _addLog('connect failed: $error');
      return;
    }

    if (!ref.mounted) {
      await socket.close();
      return;
    }
    _socket = socket;
    socket.listen(
      (dynamic event) => _onSocketData(socket, event),
      onError: (Object _) => _onSocketDone(socket),
      onDone: () => _onSocketDone(socket),
      cancelOnError: true,
    );

    _sendMessage(
      ConnectHello(
        deviceId: 'guest-${DateTime.now().millisecondsSinceEpoch}',
        deviceName: displayName,
        deviceType: ConnectDeviceType.mobile,
        capabilities: ConnectCapabilities.all,
      ),
    );
    _sendRoomJoin();
    state = state.copyWith(status: LiveRoomStatus.joining);

    _joinTimeout = Timer(const Duration(seconds: 6), () {
      if (state.status == LiveRoomStatus.joining) {
        _handleError('The host did not answer in time. Try again.');
      }
    });
    _addLog('joining room $code on $host:$port');
  }

  /// Joins an online (relay) room by invite code.
  /// Requires a signed-in account.
  Future<void> joinRemote({
    required String code,
    required String displayName,
  }) async {
    _joinTimeout?.cancel();
    _stopPingTimer();
    await _closeSocket();
    await _cleanupRelay();

    final account = ref.read(accountGatewayProvider);
    if (account == null || !account.isConfigured || account.currentUser == null) {
      state = state.copyWith(
        status: LiveRoomStatus.error,
        error: 'Sign in to join rooms from anywhere.',
      );
      return;
    }

    _frameHandler = _RoomGuestFrameHandler(this);
    _joinCode = code;
    _joinDisplayName = displayName;
    _mediaToken = null;
    _mediaTokenExpiresAtMs = 0;
    _roomTrackKey = null;
    _nudgeSpeed = 1.0;
    _following = false;

    state = LiveRoomGuestState(
      status: LiveRoomStatus.connecting,
      displayName: displayName,
      isRemote: true,
    );

    final relay = LiveRoomRelay(
      account: account,
      store: ref.read(connectStoreProvider),
    );
    _relay = relay;
    String? joinedRoomId;

    try {
      // Join via RPC (records attempt, enforces guest cap).
      final roomId = await relay.joinRoom(
        code: code.trim(),
        deviceId: await relay.deviceId(),
      );
      joinedRoomId = roomId;

      if (!ref.mounted || !identical(_relay, relay)) {
        await _leaveOrphanedOnlineRoom(account, roomId);
        relay.dispose();
        return;
      }
      _onlineRoomId = roomId;

      // Best-effort display info; welcome carries the authoritative values.
      final roomInfo = await relay.fetchRoom(roomId);
      if (!ref.mounted || !identical(_relay, relay)) {
        relay.dispose();
        return;
      }
      if (roomInfo == null) {
        _handleError('No live room with that code.');
        return;
      }

      // Wait for the topic join before sending roomJoin so it is not lost.
      final stream = await relay.subscribe(roomId);
      if (!ref.mounted || !identical(_relay, relay)) {
        relay.dispose();
        return;
      }
      _relaySubscription = stream.listen(
        _onRelayFrame,
        onError: (Object error) {
          if (identical(_relay, relay)) {
            _handleError(_friendlyRelayError(error));
          }
        },
        onDone: () {
          if (identical(_relay, relay)) _onRelayDone();
        },
      );

      // Send roomJoin frame so host knows our display name.
      await relay.sendFrame(
        roomId: roomId,
        from: account.currentUser!.id,
        frame: ConnectRoomJoin(code: code, displayName: displayName).toJson(),
      );

      // Start heartbeat (every ~15s).
      await relay.heartbeat(roomId);
      if (!ref.mounted || !identical(_relay, relay)) return;
      _relayHeartbeatTimer?.cancel();
      _relayHeartbeatTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _relayHeartbeat(roomId),
      );

      // Start dead man's switch: expect a host frame at least every 15s.
      _lastHostFrameAt = DateTime.now();
      _relayDeadTimer?.cancel();
      _relayDeadTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _checkRelayLiveness(),
      );

      // Waiting for roomWelcome: if the host never answers, give up.
      _joinTimeout?.cancel();
      _joinTimeout = Timer(const Duration(seconds: 10), () {
        if (state.status == LiveRoomStatus.connecting) {
          _handleError('The host did not answer in time. Try again.');
        }
      });

      _addLog('joined online room $roomId');
    } catch (error) {
      if (!ref.mounted) return;
      if (joinedRoomId != null && !identical(_relay, relay)) {
        await _leaveOrphanedOnlineRoom(account, joinedRoomId);
        relay.dispose();
        return;
      }
      _handleError(_friendlyRelayError(error));
    }
  }

  /// Leaves a relay room with a short-lived client (used when join raced with
  /// leave/close and the original relay is already disposed).
  Future<void> _leaveOrphanedOnlineRoom(
    AccountGateway account,
    String roomId,
  ) async {
    final cleanup = LiveRoomRelay(
      account: account,
      store: ref.read(connectStoreProvider),
    );
    try {
      await cleanup.leaveRoom(roomId);
    } catch (_) {
      // Best effort.
    } finally {
      cleanup.dispose();
    }
  }

  void _onSocketData(WebSocket source, dynamic event) {
    if (!identical(_socket, source)) return;
    try {
      final text = event is String
          ? event
          : utf8.decode(event as List<int>);
      final decoded = jsonDecode(text);
      if (decoded is! Map) return;
      final message = ConnectMessage.decode(decoded.cast<String, dynamic>());
      _frameHandler?.processFrame(message, receivedAt: DateTime.now());
    } catch (error) {
      _addLog('dropped frame: $error');
    }
  }

  void _onSocketDone(WebSocket source) {
    if (!identical(_socket, source)) return;
    _socket = null;
    _handleDisconnection();
  }

  /// Sends one protocol message as a JSON text frame (the host's transport
  /// speaks JSON strings, not Dart `Map.toString()` and not binary frames).
  void _sendMessage(ConnectMessage message) {
    final socket = _socket;
    if (socket == null || socket.readyState != WebSocket.open) return;
    socket.add(jsonEncode(message.toJson()));
  }

  Future<void> _closeSocket() async {
    final socket = _socket;
    _socket = null;
    try {
      await socket?.close();
    } catch (_) {
      // Already closed.
    }
  }

  /// Handles incoming frames from the relay topic.
  /// Payload is the broadcast envelope {from, to?, frame}.
  void _onRelayFrame(Map<String, dynamic> payload) {
    if (!ref.mounted) return;

    final from = payload['from'] as String?;
    final to = payload['to'] as String?;
    final frameMap = payload['frame'] as Map<String, dynamic>?;

    if (from == null || frameMap == null) return;

    // Ignore our own echoes.
    final account = ref.read(accountGatewayProvider);
    if (account?.currentUser?.id == from) return;

    // Ignore frames addressed to another guest.
    if (to != null && to.isNotEmpty && to != account?.currentUser?.id) return;

    // Update liveness timestamp on any host frame.
    if (from != account?.currentUser?.id) {
      _lastHostFrameAt = DateTime.now();
    }

    ConnectMessage message;
    try {
      message = ConnectMessage.decode(frameMap);
    } on ConnectProtocolException {
      return;
    }

    // Delegate to the existing frame handler for roomWelcome/roomState/roomClosed/etc.
    _frameHandler?.processFrame(message, receivedAt: DateTime.now());
  }

  /// Sends a heartbeat for the online room.
  Future<void> _relayHeartbeat(String roomId) async {
    final relay = _relay;
    if (relay == null) return;
    try {
      await relay.heartbeat(roomId);
    } catch (_) {
      // Best effort.
    }
  }

  /// Checks if we've received a host frame recently (dead man's switch).
  void _checkRelayLiveness() {
    final last = _lastHostFrameAt;
    if (last == null) return;
    if (DateTime.now().difference(last) >= const Duration(seconds: 15)) {
      _handleError('Lost connection to the room.');
    }
  }

  /// Cleans up relay resources. Safe to call more than once.
  Future<void> _cleanupRelay() async {
    _relayHeartbeatTimer?.cancel();
    _relayHeartbeatTimer = null;
    _relayDeadTimer?.cancel();
    _relayDeadTimer = null;
    final subscription = _relaySubscription;
    _relaySubscription = null;
    final relay = _relay;
    _relay = null;
    final roomId = _onlineRoomId;
    _onlineRoomId = null;
    _lastHostFrameAt = null;
    await subscription?.cancel();
    if (relay == null) return;
    if (roomId != null) {
      try {
        await relay.leaveRoom(roomId);
      } catch (_) {}
      try {
        await relay.unsubscribe(roomId);
      } catch (_) {}
    }
    relay.dispose();
  }

  /// Called when the relay subscription ends.
  void _onRelayDone() {
    if (!ref.mounted) return;
    _handleError('Lost connection to the room.');
  }

  /// Maps common relay errors to friendly messages.
  String _friendlyRelayError(Object error) {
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
    return 'Could not join the room. Try again.';
  }

  void _sendRoomJoin() {
    final code = _joinCode;
    if (code == null) return;
    _sendMessage(ConnectRoomJoin(code: code, displayName: _joinDisplayName));
    _addLog('sent roomJoin');
  }

  void _handleError(String error) {
    _joinTimeout?.cancel();
    _stopPingTimer();
    state = state.copyWith(
      status: LiveRoomStatus.error,
      error: error,
      silentForLocalTrack: false,
    );
    _addLog('error: $error');
    unawaited(_closeSocket());
    unawaited(_cleanupRelay());
    unawaited(_stopFollowing());
  }

  void _handleDisconnection() {
    _joinTimeout?.cancel();
    _stopPingTimer();
    unawaited(_cleanupRelay());
    switch (state.status) {
      case LiveRoomStatus.joined:
        state = state.copyWith(
          status: LiveRoomStatus.ended,
          error: state.isRemote ? null : 'Lost connection to the room.',
        );
        unawaited(_stopFollowing());
        _addLog('disconnected from room');
      case LiveRoomStatus.error:
      case LiveRoomStatus.ended:
        // Keep the existing error/ended state; socket already gone.
        break;
      case LiveRoomStatus.connecting:
      case LiveRoomStatus.joining:
        state = state.copyWith(
          status: LiveRoomStatus.error,
          error: "Couldn't join the room.",
        );
        _addLog('connection closed while joining');
      case LiveRoomStatus.idle:
        state = state.copyWith(
          status: LiveRoomStatus.error,
          error: 'Connection failed.',
        );
    }
  }

  void _startPingTimer() {
    _pingTimer?.cancel();
    // Online rooms pay per relay message, so sample the clock every 15 s
    // there (the initial pong already sets the offset). LAN stays at 5 s.
    _pingTimer = Timer.periodic(
      state.isRemote ? const Duration(seconds: 15) : const Duration(seconds: 5),
      (_) => _sendPingNow(),
    );
  }

  void _sendPingNow() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final socket = _socket;
    if (socket != null && socket.readyState == WebSocket.open) {
      _sendMessage(ConnectPing(sentAtMs: nowMs));
      _addLog('sent ping');
      return;
    }
    // Online rooms have no LAN socket; send the ping through the relay so
    // the host's pong can still anchor the clock offset.
    final relay = _relay;
    final roomId = _onlineRoomId;
    final userId = ref.read(accountGatewayProvider)?.currentUser?.id;
    if (relay == null ||
        roomId == null ||
        userId == null ||
        userId.isEmpty) {
      return;
    }
    unawaited(relay.sendFrame(
      roomId: roomId,
      from: userId,
      frame: ConnectPing(sentAtMs: nowMs).toJson(),
    ));
    _addLog('sent relay ping');
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  /// Applies a [RoomState] snapshot to the local player: starts the same
  /// track, follows play/pause, and corrects drift beyond the sync thresholds.
  void _applyState(RoomState roomState) {
    unawaited(_followRoomState(roomState));
  }

  Future<void> _followRoomState(RoomState roomState) async {
    if (_following) return;
    final track = roomState.track;
    if (track == null) return;

    final PlaybackHandler handler;
    try {
      handler = ref.read(audioHandlerProvider);
    } catch (_) {
      return; // No playback engine available (headless/tests).
    }

    _following = true;
    try {
      final key = '${track.source}:${track.id}';

      // Remote guest + host-local track: no audio can reach us. Pause whatever
      // was playing and show the "Join the same Wi-Fi" banner instead.
      if (state.isRemote && track.source == 'local') {
        if (_roomTrackKey != key || !state.silentForLocalTrack) {
          _roomTrackKey = key;
          _setState((s) => s.copyWith(silentForLocalTrack: true));
          await _setNudge(handler, 1.0);
          if (handler.playbackState.value.playing) {
            await handler.pause();
          }
        }
        return;
      }

      if (key != _roomTrackKey) {
        final item = await _mediaItemFor(track);
        if (item == null) return;
        _roomTrackKey = key;
        _nudgeSpeed = 1.0;
        await handler.setQueueAndPlay([item]);
        // Recompute after the (possibly slow) load so we start at where the
        // host is *now*, not where it was when the load began.
        final startAt = _targetPositionMs(roomState);
        await _seekTo(handler, startAt, force: true);
        if (!roomState.playing) await handler.pause();
        _addLog('following "${track.title}" from $startAt ms');
        return;
      }

      final playing = handler.playbackState.value.playing;
      if (roomState.playing && !playing) {
        await handler.play();
      } else if (!roomState.playing && playing) {
        await handler.pause();
      }

      final target = _targetPositionMs(roomState);
      final driftMs = handler.position.inMilliseconds - target;

      if (!roomState.playing) {
        // Paused: no audio to disturb, so a precise seek is cheap and silent.
        await _setNudge(handler, 1.0);
        if (driftMs.abs() > 250) {
          await _seekTo(handler, target);
        }
        return;
      }

      // Playing: seeking an HTTP stream rebuffers (audible stutter), so steer
      // small/medium drift with a tiny speed change and only hard-seek when
      // the host really jumped (its own seek / track restart).
      if (driftMs.abs() > 1500) {
        await _setNudge(handler, 1.0);
        await _seekTo(handler, target);
      } else if (driftMs < -300) {
        // Behind the host — speed up slightly until caught up.
        await _setNudge(handler, 1.05);
      } else if (driftMs > 300) {
        // Ahead of the host — ease off slightly.
        await _setNudge(handler, 0.95);
      } else {
        await _setNudge(handler, 1.0);
      }
    } finally {
      _following = false;
    }
  }

  /// Applies a temporary playback-speed nudge (1.0 = normal) so the guest can
  /// converge on the host without seeking/rebuffering.
  Future<void> _setNudge(PlaybackHandler handler, double speed) async {
    if ((_nudgeSpeed - speed).abs() < 0.001) return;
    _nudgeSpeed = speed;
    try {
      await handler.setSpeed(speed);
    } catch (error) {
      _addLog('speed nudge failed: $error');
    }
  }

  /// Where the host is *right now*: the snapshot position plus the time that
  /// passed on the host's clock since [RoomState.serverTimeMs].
  int _targetPositionMs(RoomState roomState) {
    var position = roomState.positionMs;
    if (roomState.playing && roomState.serverTimeMs > 0) {
      final nowServerMs =
          DateTime.now().millisecondsSinceEpoch + (state.clockOffsetMs ?? 0);
      final elapsedMs = nowServerMs - roomState.serverTimeMs;
      if (elapsedMs > 0) position += elapsedMs;
    }
    if (roomState.durationMs > 0 && position > roomState.durationMs) {
      position = roomState.durationMs;
    }
    return position < 0 ? 0 : position;
  }

  Future<void> _seekTo(
    PlaybackHandler handler,
    int positionMs, {
    bool force = false,
  }) async {
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastSeekAt) < const Duration(seconds: 4)) {
      return;
    }
    _lastSeekAt = now;
    try {
      await handler.seek(Duration(milliseconds: positionMs));
    } catch (error) {
      _addLog('seek failed: $error');
    }
  }

  /// Builds the local [MediaItem] for a room track.
  ///
  /// Local tracks are streamed from the host's LAN `/media/` endpoint with the
  /// room-scoped token; YouTube tracks are resolved on this device.
  /// For remote guests, local tracks are not playable -> returns null and sets
  /// silentForLocalTrack flag for the banner.
  Future<MediaItem?> _mediaItemFor(RoomTrack track) async {
    final duration = track.durationMs > 0
        ? Duration(milliseconds: track.durationMs)
        : null;

    // Remote guests cannot play local tracks (no LAN /media/ access).
    if (state.isRemote && track.source == 'local') {
      _setState((s) => s.copyWith(silentForLocalTrack: true));
      _addLog('remote guest cannot play local track ${track.id}');
      return null;
    }

    // Clear the banner if we're now playing a non-local track.
    if (state.silentForLocalTrack && track.source != 'local') {
      _setState((s) => s.copyWith(silentForLocalTrack: false));
    }

    switch (track.source) {
      case 'local':
        final host = _host;
        final token = _mediaToken;
        final trackId = int.tryParse(track.id);
        final expired =
            _mediaTokenExpiresAtMs > 0 &&
            DateTime.now().millisecondsSinceEpoch > _mediaTokenExpiresAtMs;
        if (host == null || token == null || trackId == null || expired) {
          _addLog('no usable media grant for local track ${track.id}');
          return null;
        }
        final streamUrl = 'http://$host:$_port/media/$token/$trackId';
        return MediaItem(
          // Host-qualified so the trailing segment is not a bare numeric id
          // (that would be mistaken for a local library row and count plays).
          id: 'remote:$host:$trackId',
          title: track.title,
          artist: track.artist.isEmpty ? null : track.artist,
          duration: duration,
          artUri: _artUri(track.artUrl),
          extras: <String, dynamic>{'streamUrl': streamUrl, 'remote': true},
        );

      case 'youtube':
        final videoId = normalizeVideoId(track.id);
        final artUrl = track.artUrl;
        final artUri = _artUri(artUrl);
        String? streamUrl;
        Map<String, String>? streamHeaders;
        int? bitrateKbps;

        // LAN guests can reuse the host's already-resolved audio URL: it is
        // the same network path, skips a cold YouTube extraction (several
        // seconds) and starts mid-song immediately. Online guests resolve
        // locally because the signed URL may be tied to the host's IP.
        final relayedUrl = track.streamUrl;
        if (!state.isRemote &&
            relayedUrl != null &&
            _isFreshStreamUrl(relayedUrl)) {
          streamUrl = relayedUrl;
          final headers = track.streamHeaders;
          if (headers != null && headers.isNotEmpty) {
            streamHeaders = Map<String, String>.of(headers);
          }
        }

        if (streamUrl == null) {
          try {
            final resolved = await ref
                .read(streamResolverProvider)
                .resolveAudio(videoId);
            final audio = resolved.audio;
            if (audio == null) return null;
            streamUrl = audio.url;
            if (audio.headers.isNotEmpty) {
              streamHeaders = audio.headers;
            }
            bitrateKbps = audio.bitrateKbps;
          } catch (error) {
            _addLog('could not resolve $videoId: $error');
            return null;
          }
        }
        return MediaItem(
          id: 'youtube:$videoId',
          title: track.title,
          artist: track.artist.isEmpty ? null : track.artist,
          duration: duration,
          artUri: artUri,
          extras: <String, dynamic>{
            'source': 'youtube',
            'videoId': videoId,
            'streamUrl': streamUrl,
            if (streamHeaders != null && streamHeaders.isNotEmpty)
              'streamHeaders': streamHeaders,
            if (artUrl != null && artUri != null) 'artUrl': artUrl,
            if (bitrateKbps != null && bitrateKbps > 0)
              'audioBitrateKbps': bitrateKbps,
          },
        );
    }
    return null;
  }

  /// True when [url] is an http(s) stream URL whose googlevideo `expire`
  /// timestamp still has at least a minute left.
  bool _isFreshStreamUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return false;
    }
    final rawExpire = uri.queryParameters['expire'];
    if (rawExpire == null) return true;
    final expireSeconds = int.tryParse(rawExpire);
    if (expireSeconds == null) return true;
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return expireSeconds > nowSeconds + 60;
  }

  Uri? _artUri(String? artUrl) {
    if (artUrl == null || artUrl.isEmpty) return null;
    final uri = Uri.tryParse(artUrl);
    if (uri == null || !uri.hasScheme) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  /// Pauses room-followed playback and restores normal speed when the room
  /// ends or we leave.
  Future<void> _stopFollowing() async {
    if (_roomTrackKey == null) return;
    _roomTrackKey = null;
    _nudgeSpeed = 1.0;
    try {
      final handler = ref.read(audioHandlerProvider);
      await handler.setSpeed(1.0);
      if (handler.playbackState.value.playing) await handler.pause();
    } catch (_) {
      // No playback engine.
    }
  }

  void _addLog(String message) {
    print('LiveRoomGuest: $message');
  }

  /// Atomically replaces [state] using [update]. Only callable from within
  /// this Notifier (used by [_RoomGuestFrameHandler]).
  void _setState(LiveRoomGuestState Function(LiveRoomGuestState) update) {
    state = update(state);
  }

  /// Leave the room and clean up.
  void leave() {
    _joinTimeout?.cancel();
    _stopPingTimer();
    unawaited(_closeSocket());
    unawaited(_cleanupRelay());
    unawaited(_stopFollowing());
    state = const LiveRoomGuestState();

    _addLog('left room');
  }

  /// Estimate clock offset from a ping/pong exchange.
  ///
  /// `clockOffset = serverTimeMs - (t0 + rtt / 2)` where t0 is when the ping was sent
  /// and rtt is the round-trip time.
  int estimateClockOffset({
    required int sentAtMs,
    required int serverTimeMs,
    required int roundTripMs,
  }) {
    // offset = serverTime - (sentAt + rtt/2)
    return serverTimeMs - (sentAtMs + roundTripMs ~/ 2);
  }

  /// Add an RTT sample to the estimation window (keeps lowest 5) and return
  /// the lowest RTT seen.
  int addRttSample(int rttMs) {
    _rttSamples.add(rttMs);
    if (_rttSamples.length > 5) {
      // Remove the worst (highest) RTT sample
      final worst = _rttSamples.reduce((a, b) => a > b ? a : b);
      _rttSamples.removeWhere((sample) => sample == worst);
    }
    return _rttSamples.isNotEmpty
        ? _rttSamples.reduce((a, b) => a < b ? a : b)
        : 0;
  }

  @override
  LiveRoomGuestState build() {
    return const LiveRoomGuestState();
  }
}
