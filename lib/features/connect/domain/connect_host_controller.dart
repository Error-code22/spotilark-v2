/// Desktop-side Connect host: LAN listener, pairing, authentication and
/// remote command execution.
///
/// The controller is a Riverpod [Notifier] (never a static singleton), and it
/// only talks to playback through [ConnectPlaybackBridge]. Every socket event
/// is handled asynchronously, so a slow yt-dlp resolve can never block local
/// playback or the next remote command.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/connect_providers.dart';
import '../data/connect_store.dart';
import '../data/connect_transport.dart';
import 'connect_models.dart';
import 'connect_playback_bridge.dart';
import 'connect_protocol.dart';

/// How often the host pushes a playback snapshot to authenticated peers.
const Duration connectStateTick = Duration(seconds: 1);

enum ConnectHostStatus { stopped, starting, listening, error }

/// One socket session. A peer stays unauthenticated until a valid token or a
/// successful pairing promotes it.
class _HostSession {
  _HostSession({required this.peer});

  final ConnectPeer peer;
  StreamSubscription<Map<String, dynamic>>? subscription;
  bool authenticated = false;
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
    this.port = connectDefaultPort,
    this.addresses = const <String>[],
    this.pairingCode,
    this.pairingCodeExpiresAt,
    this.attemptsRemaining = connectMaxPairingAttempts,
    this.pairedDevices = const <ConnectPairedDevice>[],
    this.peers = const <ConnectHostPeer>[],
    this.playback = ConnectPlaybackSnapshot.idle,
  });

  final ConnectHostStatus status;
  final String? error;
  final int port;
  final List<String> addresses;
  final String? pairingCode;
  final DateTime? pairingCodeExpiresAt;
  final int attemptsRemaining;
  final List<ConnectPairedDevice> pairedDevices;
  final List<ConnectHostPeer> peers;
  final ConnectPlaybackSnapshot playback;

  bool get isListening => status == ConnectHostStatus.listening;
  bool get isStarting => status == ConnectHostStatus.starting;

  List<ConnectHostPeer> get connectedPeers =>
      peers.where((peer) => peer.authenticated).toList(growable: false);

  ConnectHostState copyWith({
    ConnectHostStatus? status,
    String? error,
    bool clearError = false,
    int? port,
    List<String>? addresses,
    String? pairingCode,
    DateTime? pairingCodeExpiresAt,
    int? attemptsRemaining,
    List<ConnectPairedDevice>? pairedDevices,
    List<ConnectHostPeer>? peers,
    ConnectPlaybackSnapshot? playback,
  }) {
    return ConnectHostState(
      status: status ?? this.status,
      error: clearError ? null : error ?? this.error,
      port: port ?? this.port,
      addresses: addresses ?? this.addresses,
      pairingCode: pairingCode ?? this.pairingCode,
      pairingCodeExpiresAt: pairingCodeExpiresAt ?? this.pairingCodeExpiresAt,
      attemptsRemaining: attemptsRemaining ?? this.attemptsRemaining,
      pairedDevices: pairedDevices ?? this.pairedDevices,
      peers: peers ?? this.peers,
      playback: playback ?? this.playback,
    );
  }
}

class ConnectHostController extends Notifier<ConnectHostState> {
  final Map<String, _HostSession> _sessions = <String, _HostSession>{};

  ConnectHostTransport? _transport;
  StreamSubscription<ConnectPeer>? _peerSubscription;
  Timer? _ticker;

  String? _code;
  DateTime? _codeExpiresAt;
  int _failedAttempts = 0;
  int _stateSeq = 0;
  String _hostId = '';

  @override
  ConnectHostState build() {
    ref.onDispose(_disposeSync);
    return const ConnectHostState();
  }

  void _disposeSync() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(_peerSubscription?.cancel());
    _peerSubscription = null;
    final transport = _transport;
    _transport = null;
    if (transport != null) unawaited(transport.stop());
    for (final session in _sessions.values) {
      unawaited(session.subscription?.cancel());
      unawaited(_closeQuietly(session.peer));
    }
    _sessions.clear();
  }

  /// Binds the LAN listener and starts showing a pairing code.
  Future<void> start() async {
    if (state.status == ConnectHostStatus.starting ||
        state.status == ConnectHostStatus.listening) {
      return;
    }

    final store = ref.read(connectStoreProvider);
    final transport = ref.read(connectHostTransportFactoryProvider)();
    var port = state.port;
    state = state.copyWith(
      status: ConnectHostStatus.starting,
      clearError: true,
    );

    try {
      port = await store.loadHostPort();
      final devices = await store.loadPairedDevices();
      final hostId = await store.deviceId();
      await transport.start(port: port);
      if (!ref.mounted) {
        await transport.stop();
        return;
      }

      _transport = transport;
      _hostId = hostId;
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
      state = ConnectHostState(
        status: ConnectHostStatus.listening,
        port: transport.port,
        addresses: List<String>.unmodifiable(transport.addresses),
        pairingCode: _code,
        pairingCodeExpiresAt: _codeExpiresAt,
        attemptsRemaining: connectMaxPairingAttempts,
        pairedDevices: List<ConnectPairedDevice>.unmodifiable(devices),
        playback: _snapshot(),
      );
    } catch (error) {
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

    final subscription = _peerSubscription;
    _peerSubscription = null;
    // Cancel is synchronous for broadcast streams; don't make stop() depend on
    // the returned future. Some test zones complete it only after the test body,
    // which left the switch visually stuck on "listening".
    unawaited(subscription?.cancel() ?? Future<void>.value());

    final transport = _transport;
    _transport = null;
    final sessions = _sessions.values.toList(growable: false);
    _sessions.clear();
    for (final session in sessions) {
      await session.subscription?.cancel();
      await _closeQuietly(session.peer);
    }
    await transport?.stop();

    _code = null;
    _codeExpiresAt = null;
    _failedAttempts = 0;
    _stateSeq = 0;
    if (!ref.mounted) return;
    state = ConnectHostState(
      status: ConnectHostStatus.stopped,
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

  /// Burns the current pairing code early; the host UI shows the new one.
  void refreshPairingCode() {
    _rotateCode();
    if (!ref.mounted) return;
    state = state.copyWith(clearError: true);
  }

  /// Revokes one phone's token and drops any live session it holds.
  Future<void> unpairDevice(String deviceId) async {
    final store = ref.read(connectStoreProvider);
    await store.removePairedDevice(deviceId);
    final devices = await store.loadPairedDevices();

    final doomed = _sessions.values
        .where((session) => session.deviceId == deviceId)
        .toList(growable: false);
    for (final session in doomed) {
      _sessions.remove(session.peer.id);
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
    );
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
    final session = _HostSession(peer: peer);
    _sessions[peer.id] = session;
    session.subscription = peer.messages.listen(
      (frame) => unawaited(_onFrame(session, frame)),
      onError: (Object _) => _dropSession(session),
      onDone: () => _dropSession(session),
      cancelOnError: true,
    );
    _publishPeers();
  }

  void _dropSession(_HostSession session) {
    if (_sessions.remove(session.peer.id) == null) return;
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
      case final ConnectResolve request:
        if (!_requireAuth(session)) return;
        await _onResolve(session, request);
      case final ConnectPing ping:
        _send(session, ConnectPong(sentAtMs: ping.sentAtMs));
      default:
        // pong, state, paired/welcome from a confused peer: harmless.
        break;
    }
  }

  Future<void> _onHello(_HostSession session, ConnectHello hello) async {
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
    _send(
      session,
      ConnectWelcome(
        hostId: _hostId,
        hostName: _hostName(),
        capabilities: ConnectCapabilities.all,
        playback: _snapshot(),
      ),
    );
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
    _broadcastState();
  }

  Future<void> _onPlayOnline(
    _HostSession session,
    ConnectPlayOnline request,
  ) async {
    try {
      await ref.read(connectPlaybackBridgeProvider).playOnline(request);
    } catch (error) {
      _send(
        session,
        ConnectError(code: 'playOnlineFailed', message: _message(error)),
      );
    }
    _broadcastState();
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

  void _broadcastState() {
    if (!ref.mounted) return;
    final snapshot = _snapshot();
    _stateSeq++;
    final message = ConnectState(stateSeq: _stateSeq, playback: snapshot);
    for (final session in _sessions.values.toList(growable: false)) {
      if (session.authenticated) _send(session, message);
    }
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
