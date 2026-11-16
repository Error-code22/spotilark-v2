/// Phone-side Connect client: pairing, reconnects, remote control and resolve
/// delegation.
///
/// The client never mirrors host state locally as truth: every command is
/// fire-and-forget and the host's next `state` frame is applied only when its
/// `stateSeq` is newer than the last one seen. That makes late/reordered ticks
/// harmless.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/connect_providers.dart';
import '../data/connect_store.dart';
import '../data/connect_transport.dart';
import 'connect_models.dart';
import 'connect_protocol.dart';

enum ConnectClientStatus { idle, connecting, waitingForCode, connected, error }

class ConnectClientState {
  const ConnectClientState({
    this.status = ConnectClientStatus.idle,
    this.error,
    this.pairing,
    this.hostName,
    this.capabilities = const <String>[],
    this.playback = ConnectPlaybackSnapshot.idle,
    this.attemptsRemaining = connectMaxPairingAttempts,
    this.pairingCodeTtlSeconds = 300,
    this.targetHost,
    this.targetPort,
  });

  final ConnectClientStatus status;
  final String? error;

  /// The saved pairing (token + last known address), when there is one.
  final ConnectClientPairing? pairing;
  final String? hostName;
  final List<String> capabilities;
  final ConnectPlaybackSnapshot playback;
  final int attemptsRemaining;
  final int pairingCodeTtlSeconds;

  /// Address of the connection attempt in progress, for the waiting UI.
  final String? targetHost;
  final int? targetPort;

  bool get isConnected => status == ConnectClientStatus.connected;
  bool get isWaitingForCode => status == ConnectClientStatus.waitingForCode;

  bool get canPlayOnHost => _supports(ConnectCapabilities.playOnHost);
  bool get canResolve => _supports(ConnectCapabilities.resolveDelegate);

  bool _supports(String capability) =>
      capabilities.isEmpty || capabilities.contains(capability);

  ConnectClientState copyWith({
    ConnectClientStatus? status,
    String? error,
    bool clearError = false,
    ConnectClientPairing? pairing,
    bool clearPairing = false,
    String? hostName,
    List<String>? capabilities,
    ConnectPlaybackSnapshot? playback,
    int? attemptsRemaining,
    int? pairingCodeTtlSeconds,
    String? targetHost,
    int? targetPort,
  }) {
    return ConnectClientState(
      status: status ?? this.status,
      error: clearError ? null : error ?? this.error,
      pairing: clearPairing ? null : pairing ?? this.pairing,
      hostName: hostName ?? this.hostName,
      capabilities: capabilities ?? this.capabilities,
      playback: playback ?? this.playback,
      attemptsRemaining: attemptsRemaining ?? this.attemptsRemaining,
      pairingCodeTtlSeconds:
          pairingCodeTtlSeconds ?? this.pairingCodeTtlSeconds,
      targetHost: targetHost ?? this.targetHost,
      targetPort: targetPort ?? this.targetPort,
    );
  }
}

class ConnectClientController extends Notifier<ConnectClientState> {
  ConnectClientTransport? _transport;
  StreamSubscription<Map<String, dynamic>>? _messageSubscription;
  StreamSubscription<void>? _closedSubscription;
  final Map<String, Completer<ConnectMediaResolution>> _pendingResolves =
      <String, Completer<ConnectMediaResolution>>{};

  String? _pendingCode;
  String? _targetHost;
  int _targetPort = connectDefaultPort;
  bool _restored = false;
  int _lastStateSeq = -1;
  int _requestCounter = 0;
  int _connectionGeneration = 0;

  /// Incoming frames are processed strictly in order: `paired` must land
  /// before `welcome`, even though both handlers await storage.
  Future<void> _frameQueue = Future<void>.value();

  @override
  ConnectClientState build() {
    ref.onDispose(_disposeSync);
    // Reconnect once to the saved host after startup, without blocking the UI.
    // A failed attempt only updates state; playback stays fully local.
    Future<void>.microtask(restore);
    return const ConnectClientState();
  }

  /// Loads the saved pairing and (by default) tries one reconnect.
  Future<void> restore({bool autoConnect = true}) async {
    if (_restored) return;
    _restored = true;

    final pairing = await ref.read(connectStoreProvider).loadClientPairing();
    if (!ref.mounted || pairing == null) return;

    state = state.copyWith(
      pairing: pairing,
      hostName: pairing.hostName,
      clearError: true,
    );
    if (autoConnect) {
      await _open(
        pairing.hostAddress,
        pairing.port,
        token: pairing.token,
        pairing: pairing,
      );
    }
  }

  /// Connects to [host], using a saved token when one matches and [code] is
  /// empty. Throws no errors: failures land in [state].
  Future<void> connect({
    required String host,
    required int port,
    String? code,
  }) async {
    final trimmedHost = host.trim();
    final trimmedCode = code?.trim() ?? '';
    if (trimmedCode.isNotEmpty) {
      await pair(host: trimmedHost, port: port, code: trimmedCode);
      return;
    }

    final pairing = state.pairing;
    if (pairing != null &&
        pairing.hostAddress == trimmedHost &&
        pairing.port == port) {
      await _open(trimmedHost, port, token: pairing.token, pairing: pairing);
      return;
    }

    state = state.copyWith(
      status: ConnectClientStatus.error,
      error: 'Enter the $connectPairingCodeLength-digit code shown on your PC.',
    );
  }

  /// Starts a first-time pairing (or re-pairs a revoked phone).
  Future<void> pair({
    required String host,
    required int port,
    required String code,
  }) async {
    final trimmed = code.trim();
    if (trimmed.length != connectPairingCodeLength ||
        int.tryParse(trimmed) == null) {
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error:
            'Enter the $connectPairingCodeLength-digit code shown on your PC.',
      );
      return;
    }
    _pendingCode = trimmed;
    await _open(host.trim(), port, token: null);
  }

  /// Resubmits a code after the host rejected the previous one.
  Future<void> submitPairingCode(String code) async {
    if (state.status != ConnectClientStatus.waitingForCode) return;
    final trimmed = code.trim();
    if (trimmed.length != connectPairingCodeLength ||
        int.tryParse(trimmed) == null) {
      state = state.copyWith(
        error:
            'Enter the $connectPairingCodeLength-digit code shown on your PC.',
      );
      return;
    }
    _pendingCode = trimmed;
    await _sendPairRequest();
  }

  Future<void> connectSaved() async {
    final pairing =
        state.pairing ??
        await ref.read(connectStoreProvider).loadClientPairing();
    if (pairing == null) {
      if (!ref.mounted) return;
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error: 'Pair with your PC first.',
      );
      return;
    }
    if (!ref.mounted) return;
    state = state.copyWith(pairing: pairing, hostName: pairing.hostName);
    await _open(
      pairing.hostAddress,
      pairing.port,
      token: pairing.token,
      pairing: pairing,
    );
  }

  /// Closes the socket but keeps the pairing for a later reconnect.
  Future<void> disconnect() async {
    _pendingCode = null;
    state = state.copyWith(status: ConnectClientStatus.idle, clearError: true);
    await _closeTransport();
  }

  /// Forgets the host and clears its token.
  Future<void> unpair() async {
    _pendingCode = null;
    await _closeTransport();
    final store = ref.read(connectStoreProvider);
    await store.clearClientPairing();
    _restored = true;
    if (!ref.mounted) return;
    state = const ConnectClientState();
  }

  // ── Remote control ──────────────────────────────────────────────────────

  /// Returns false when there is no live connection.
  bool sendCommand(ConnectCommandAction action, {Duration? position}) {
    if (!state.isConnected) return false;
    final transport = _transport;
    if (transport == null) return false;

    final message = ConnectCommand(
      action: action,
      positionMs: action == ConnectCommandAction.seek
          ? position?.inMilliseconds
          : null,
    );
    try {
      transport.send(message.toJson());
    } catch (_) {
      return false;
    }

    // Optimistic hint so the button reacts immediately; the host's next
    // snapshot is authoritative and replaces this.
    state = state.copyWith(
      playback: state.playback.copyWith(
        playing: switch (action) {
          ConnectCommandAction.play => true,
          ConnectCommandAction.pause => false,
          _ => state.playback.playing,
        },
        positionMs: action == ConnectCommandAction.seek && position != null
            ? position.inMilliseconds
            : state.playback.positionMs,
      ),
      clearError: true,
    );
    return true;
  }

  /// Plays a YouTube item on the desktop (the "Play on PC" action).
  bool playOnHost({
    required String videoId,
    String title = '',
    String uploader = '',
    Duration duration = Duration.zero,
    String? thumbnailUrl,
    String quality = 'balanced128',
  }) {
    if (!state.isConnected || !state.canPlayOnHost) return false;
    final transport = _transport;
    if (transport == null) return false;

    try {
      transport.send(
        ConnectPlayOnline(
          videoId: videoId,
          quality: quality,
          title: title,
          uploader: uploader,
          durationMs: duration.inMilliseconds,
          thumbnailUrl: thumbnailUrl,
        ).toJson(),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Asks the host to run its yt-dlp backend. Intended for the later
  /// downloads/Send-to-PC slice; exposed now so v1 can prove the delegation.
  Future<ConnectMediaResolution> resolve(
    String videoId, {
    String quality = 'balanced128',
    Duration timeout = const Duration(seconds: 45),
  }) {
    if (!state.isConnected) {
      return Future<ConnectMediaResolution>.error(
        const ConnectProtocolException('Connect to a PC first.'),
      );
    }
    if (!state.canResolve) {
      return Future<ConnectMediaResolution>.error(
        const ConnectProtocolException(
          'This PC does not offer stream resolution.',
        ),
      );
    }
    final transport = _transport;
    if (transport == null) {
      return Future<ConnectMediaResolution>.error(
        const ConnectProtocolException('Connect to a PC first.'),
      );
    }

    final requestId =
        'r${ref.read(connectClockProvider)().microsecondsSinceEpoch}-'
        '${_requestCounter++}';
    final completer = Completer<ConnectMediaResolution>();
    _pendingResolves[requestId] = completer;
    try {
      transport.send(
        ConnectResolve(
          requestId: requestId,
          videoId: videoId,
          quality: quality,
        ).toJson(),
      );
    } catch (error) {
      _pendingResolves.remove(requestId);
      return Future<ConnectMediaResolution>.error(error);
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pendingResolves.remove(requestId);
        throw TimeoutException('The PC did not resolve the video in time.');
      },
    );
  }

  // ── Connection ──────────────────────────────────────────────────────────

  Future<void> _open(
    String host,
    int port, {
    String? token,
    ConnectClientPairing? pairing,
  }) async {
    if (host.isEmpty) {
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error: 'Enter the PC address shown on the Connect screen.',
      );
      return;
    }
    if (port < 1 || port > 65535) {
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error: 'The port must be between 1 and 65535.',
      );
      return;
    }

    await _closeTransport();
    // A token reconnect never carries a pairing code. A first-time pairing
    // sets _pendingCode before opening and must survive the transport swap.
    if (token != null) _pendingCode = null;
    _lastStateSeq = -1;
    _targetHost = host;
    _targetPort = port;

    final transport = ref.read(connectClientTransportFactoryProvider)();
    _transport = transport;
    final generation = ++_connectionGeneration;
    _messageSubscription = transport.messages.listen((frame) {
      _frameQueue = _frameQueue
          .then((_) async {
            if (generation != _connectionGeneration) return;
            await _onFrame(frame);
          })
          .catchError((Object _) {
            // A handler error must not poison the queue; keep reading frames.
          });
    }, onError: (Object _) => _handleClosed());
    _closedSubscription = transport.closed.listen((_) => _handleClosed());

    state = state.copyWith(
      status: ConnectClientStatus.connecting,
      clearError: true,
      pairing: pairing,
      hostName: pairing?.hostName ?? state.hostName,
      targetHost: host,
      targetPort: port,
    );

    try {
      await transport.connect(host, port);
      if (!ref.mounted) {
        await transport.close();
        return;
      }
      final identity = await _identity();
      if (!ref.mounted || _transport != transport) {
        await transport.close();
        return;
      }
      transport.send(
        ConnectHello(
          deviceId: identity.deviceId,
          deviceName: identity.deviceName,
          deviceType: identity.deviceType,
          token: token,
          capabilities: ConnectCapabilities.all,
        ).toJson(),
      );
    } catch (error) {
      if (!ref.mounted) return;
      await _closeTransport();
      if (!ref.mounted) return;
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error: _connectionError(error, host, port),
      );
    }
  }

  Future<void> _sendPairRequest() async {
    final code = _pendingCode;
    final transport = _transport;
    if (code == null || transport == null) return;
    // One user-initiated attempt per code; a wrong code does not auto-retry.
    _pendingCode = null;

    final identity = await _identity();
    if (!ref.mounted ||
        _transport != transport ||
        state.status != ConnectClientStatus.waitingForCode) {
      return;
    }
    transport.send(
      ConnectPairRequest(
        code: code,
        deviceId: identity.deviceId,
        deviceName: identity.deviceName,
        deviceType: identity.deviceType,
      ).toJson(),
    );
  }

  Future<ConnectIdentity> _identity() async {
    final deviceId = await ref.read(connectStoreProvider).deviceId();
    return ConnectIdentity(
      deviceId: deviceId,
      deviceName: ref.read(connectDeviceNameProvider),
      deviceType: ConnectDeviceType.mobile,
    );
  }

  // ── Incoming frames ─────────────────────────────────────────────────────

  Future<void> _onFrame(Map<String, dynamic> frame) async {
    if (!ref.mounted) return;

    ConnectMessage message;
    try {
      message = ConnectMessage.decode(frame);
    } on ConnectProtocolException catch (error) {
      state = state.copyWith(error: error.message);
      return;
    }

    switch (message) {
      case final ConnectPairRequired request:
        await _onPairRequired(request);
      case final ConnectPaired paired:
        await _onPaired(paired);
      case final ConnectWelcome welcome:
        final store = ref.read(connectStoreProvider);
        await _onWelcome(welcome, store);
      case final ConnectState snapshot:
        _onState(snapshot);
      case final ConnectResolved resolved:
        _onResolved(resolved);
      case final ConnectError error:
        await _onError(error);
      case final ConnectPing ping:
        _transport?.send(ConnectPong(sentAtMs: ping.sentAtMs).toJson());
      default:
        break;
    }
  }

  Future<void> _onPairRequired(ConnectPairRequired request) async {
    if (state.isConnected) return;

    final message = switch (request.reason) {
      'invalidCode' =>
        'Wrong code. ${request.attemptsRemaining ?? 0} attempt(s) left.',
      'tooManyAttempts' => 'Too many wrong codes. Ask the PC for the new code.',
      'codeExpired' => 'The code expired. Ask the PC for the new code.',
      'invalidToken' =>
        'This PC no longer recognizes this phone. Pair again with the code '
            'shown on the PC.',
      _ => null,
    };

    state = state.copyWith(
      status: ConnectClientStatus.waitingForCode,
      error: message,
      attemptsRemaining: request.attemptsRemaining ?? connectMaxPairingAttempts,
      pairingCodeTtlSeconds: request.ttlSeconds,
    );

    if (_pendingCode != null) {
      await _sendPairRequest();
    }
  }

  Future<void> _onPaired(ConnectPaired paired) async {
    final host = _targetHost;
    final port = _targetPort;
    if (host == null) return;

    final pairing = ConnectClientPairing(
      hostId: paired.hostId,
      hostName: paired.hostName,
      hostAddress: host,
      port: port,
      token: paired.token,
      pairedAt: ref.read(connectClockProvider)(),
    );
    await ref.read(connectStoreProvider).saveClientPairing(pairing);
    if (!ref.mounted || _transport == null) return;
    state = state.copyWith(
      pairing: pairing,
      hostName: paired.hostName,
      status: ConnectClientStatus.connecting,
      clearError: true,
    );
  }

  Future<void> _onWelcome(ConnectWelcome welcome, ConnectStore store) async {
    _lastStateSeq = -1;
    state = state.copyWith(
      status: ConnectClientStatus.connected,
      hostName: welcome.hostName,
      capabilities: welcome.capabilities,
      playback: welcome.playback,
      clearError: true,
    );

    final pairing = state.pairing;
    if (pairing != null &&
        (pairing.hostName != welcome.hostName ||
            pairing.hostId != welcome.hostId)) {
      final updated = pairing.copyWith(
        hostName: welcome.hostName,
        hostId: welcome.hostId,
      );
      if (_transport == null) return;
      state = state.copyWith(pairing: updated);
      await store.saveClientPairing(updated);
    }
  }

  void _onState(ConnectState message) {
    if (!state.isConnected) return;
    if (message.stateSeq <= _lastStateSeq) return;
    _lastStateSeq = message.stateSeq;
    state = state.copyWith(playback: message.playback);
  }

  void _onResolved(ConnectResolved message) {
    final completer = _pendingResolves.remove(message.requestId);
    if (completer == null || completer.isCompleted) return;
    final resolution = message.resolution;
    if (resolution != null) {
      completer.complete(resolution);
    } else {
      completer.completeError(
        ConnectProtocolException(
          message.error ?? 'The PC could not resolve that video.',
        ),
      );
    }
  }

  Future<void> _onError(ConnectError error) async {
    if (error.requestId != null) {
      final completer = _pendingResolves.remove(error.requestId);
      if (completer != null && !completer.isCompleted) {
        completer.completeError(ConnectProtocolException(error.message));
        return;
      }
    }

    if (error.code == 'unpaired') {
      await ref.read(connectStoreProvider).clearClientPairing();
      if (!ref.mounted) return;
      // Mark the attempt inactive before the host closes the socket, so the
      // close handler does not overwrite this explanation with "connection
      // lost". clearPairing is required: copyWith(null) would keep the old one.
      state = state.copyWith(
        pairing: null,
        clearPairing: true,
        status: ConnectClientStatus.error,
        error: error.message,
      );
      return;
    }

    if (ref.mounted) {
      state = state.copyWith(error: error.message);
    }
  }

  void _handleClosed() {
    if (!ref.mounted) return;
    if (_transport == null) return;
    _connectionGeneration++;

    final wasActive =
        state.status == ConnectClientStatus.connecting ||
        state.status == ConnectClientStatus.connected ||
        state.status == ConnectClientStatus.waitingForCode;

    unawaited(_messageSubscription?.cancel());
    unawaited(_closedSubscription?.cancel());
    _messageSubscription = null;
    _closedSubscription = null;
    _transport = null;
    _pendingCode = null;

    for (final completer in _pendingResolves.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const ConnectProtocolException('The connection to the PC closed.'),
        );
      }
    }
    _pendingResolves.clear();

    if (!wasActive) return;
    final wasConnected = state.status == ConnectClientStatus.connected;
    state = state.copyWith(
      status: ConnectClientStatus.error,
      error: wasConnected
          ? 'Connection to ${state.hostName ?? 'the PC'} was lost.'
          : 'Could not reach ${_targetHost ?? 'the PC'}. Check the IP, the '
                'port and that Connect is on.',
    );
  }

  Future<void> _closeTransport() async {
    _connectionGeneration++;
    final messages = _messageSubscription;
    final closed = _closedSubscription;
    _messageSubscription = null;
    _closedSubscription = null;
    await messages?.cancel();
    await closed?.cancel();

    final transport = _transport;
    _transport = null;
    try {
      await transport?.close();
    } catch (_) {
      // Already gone.
    }
  }

  void _disposeSync() {
    unawaited(_messageSubscription?.cancel());
    unawaited(_closedSubscription?.cancel());
    _messageSubscription = null;
    _closedSubscription = null;
    final transport = _transport;
    _transport = null;
    if (transport != null) unawaited(transport.close());
    for (final completer in _pendingResolves.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const ConnectProtocolException('Connect was closed.'),
        );
      }
    }
    _pendingResolves.clear();
  }

  static String _connectionError(Object error, String host, int port) {
    final detail = switch (error) {
      final SocketException socket => socket.osError?.message ?? socket.message,
      final WebSocketException webSocket => webSocket.message,
      _ => '$error',
    };
    return 'Could not reach $host:$port. $detail';
  }
}
