/// Phone-side Connect client: pairing, reconnects, remote control and resolve
/// delegation.
///
/// The client never mirrors host state locally as truth: every command is
/// fire-and-forget and the host's next `state` frame is applied only when its
/// `stateSeq` is newer than the last one seen. That makes late/reordered ticks
/// harmless.
///
/// Routing is LAN-first. A QR may carry a relay channel plus a short-lived,
/// single-use pairing token; the phone probes LAN before falling back to the
/// relay, and only the relay path needs an account. LAN-only pairings keep
/// working signed out.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/account_gateway.dart';
import '../../../core/auth/account_providers.dart';
import '../data/connect_providers.dart';
import '../data/connect_relay.dart';
import '../data/connect_store.dart';
import '../data/connect_transport.dart';
import '../../playback/data/playback_providers.dart';
import 'connect_models.dart';
import 'connect_protocol.dart';
import 'connect_qr.dart';
import 'connect_relay_models.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

/// How this phone is currently reaching the PC.
enum ConnectClientRoute { local, relay }

enum ConnectClientStatus {
  idle,
  connecting,
  waitingForCode,
  waitingForApproval,
  needsSignIn,
  connected,
  error,
}

class ConnectClientState {
  const ConnectClientState({
    this.status = ConnectClientStatus.idle,
    this.error,
    this.pairing,
    this.hostName,
    this.capabilities = const <String>[],
    this.playback = ConnectPlaybackSnapshot.idle,
    this.handoffStatus = ConnectHandoffStatus.idle,
    this.attemptsRemaining = connectMaxPairingAttempts,
    this.pairingCodeTtlSeconds = 300,
    this.targetHost,
    this.targetPort,
    this.route,
    this.relay,
    this.mediaToken,
    this.mediaExpiresAtMs = 0,
    this.mediaHost,
  });

  final ConnectClientStatus status;
  final String? error;
  final ConnectHandoffStatus handoffStatus;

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

  /// Transport chosen for the current connection attempt/session.
  final ConnectClientRoute? route;

  /// Relay channel used by the connection attempt/session. Null on a pure LAN
  /// route; a LAN session may keep this set once the relay was redeemed so the
  /// saved pairing can fall back to it later.
  final ConnectRelayChannel? relay;

  /// Media access grant from the host (token, expiry, host). Null when not
  /// granted, expired, or disconnected.
  final String? mediaToken;
  final int mediaExpiresAtMs;
  final String? mediaHost;

  bool get isConnected => status == ConnectClientStatus.connected;
  bool get isWaitingForCode => status == ConnectClientStatus.waitingForCode;
  bool get isWaitingForApproval =>
      status == ConnectClientStatus.waitingForApproval;
  bool get needsSignIn => status == ConnectClientStatus.needsSignIn;
  bool get isRelay => route == ConnectClientRoute.relay;

  bool get canPlayOnHost => _supports(ConnectCapabilities.playOnHost);
  bool get canResolve => _supports(ConnectCapabilities.resolveDelegate);
  bool get canBrowseRemoteLibrary =>
      _supports(ConnectCapabilities.remoteLibrary);

  /// Whether the phone can cast any track reference to the PC.
  ///
  /// Requires a live LAN connection and the host advertising the
  /// `play-local-track` capability. Mirrors [canRecognize]'s optimistic-before-
  /// welcome behavior via [_supports].
  bool get canPlayTrackOnHost =>
      isConnected && !isRelay && _supports('play-local-track');

  /// Whether the phone can ask the PC (or phone) to open a track detail.
  ///
  /// Requires a live LAN connection and the host advertising the `open-track`
  /// capability.
  bool get canOpenTrack => isConnected && !isRelay && _supports('open-track');

  /// Whether the phone can start an Identify recognition.
  ///
  /// Requires a live connection, the local (LAN) route and the host
  /// advertising the `recognize` capability. Unlike [_supports], this is not
  /// optimistic while disconnected: recording ten seconds of audio only to be
  /// told there is no PC is a bad first experience, so the button stays hidden.
  bool get canRecognize =>
      isConnected && !isRelay && _supports(ConnectCapabilities.recognize);

  /// Capabilities arrive with `welcome`. Before that the list is empty and
  /// means "not known yet" — stay optimistic so an action is not hidden while
  /// the connection is still being set up. Once connected, an empty list means
  /// the host advertised nothing and must be respected.
  bool _supports(String capability) =>
      !isConnected || ConnectCapabilities.supports(capabilities, capability);

  /// Returns the media stream URL for [trackId], or null when there is no
  /// valid grant, the grant has expired, or host/port are unknown.
  String? mediaUrlFor(int trackId) {
    if (mediaToken == null || mediaToken!.isEmpty) return null;
    if (mediaExpiresAtMs <= 0) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now >= mediaExpiresAtMs) return null;
    final host = mediaHost;
    final port = mediaPort;
    if (host == null || host.isEmpty || port == null) return null;
    return 'http://$host:$port/media/$mediaToken/$trackId';
  }

  /// Returns the artwork URL for [trackId], derived from the media grant.
  ///
  /// Returns null when there is no valid grant, the grant has expired,
  /// or host/port are unknown. The URL format is
  /// `http://host:port/media/<token>/<trackId>/artwork`.
  String? artworkUrlFor(int trackId) {
    final base = mediaUrlFor(trackId);
    return base == null ? null : '$base/artwork';
  }

  /// The effective port for media streaming: the active connection's port,
  /// or the saved pairing's port.
  int? get mediaPort => targetPort ?? pairing?.port;

  ConnectClientState copyWith({
    ConnectClientStatus? status,
    String? error,
    bool clearError = false,
    ConnectClientPairing? pairing,
    bool clearPairing = false,
    String? hostName,
    List<String>? capabilities,
    ConnectPlaybackSnapshot? playback,
    ConnectHandoffStatus? handoffStatus,
    bool clearHandoff = false,
    int? attemptsRemaining,
    int? pairingCodeTtlSeconds,
    String? targetHost,
    int? targetPort,
    ConnectClientRoute? route,
    bool clearRoute = false,
    ConnectRelayChannel? relay,
    bool clearRelay = false,
    String? mediaToken,
    int? mediaExpiresAtMs,
    String? mediaHost,
    bool clearMediaGrant = false,
  }) {
    return ConnectClientState(
      status: status ?? this.status,
      error: clearError ? null : error ?? this.error,
      pairing: clearPairing ? null : pairing ?? this.pairing,
      hostName: hostName ?? this.hostName,
      capabilities: capabilities ?? this.capabilities,
      playback: playback ?? this.playback,
      handoffStatus: clearHandoff
          ? ConnectHandoffStatus.idle
          : handoffStatus ?? this.handoffStatus,
      attemptsRemaining: attemptsRemaining ?? this.attemptsRemaining,
      pairingCodeTtlSeconds:
          pairingCodeTtlSeconds ?? this.pairingCodeTtlSeconds,
      targetHost: targetHost ?? this.targetHost,
      targetPort: targetPort ?? this.targetPort,
      route: clearRoute ? null : route ?? this.route,
      relay: clearRelay ? null : relay ?? this.relay,
      mediaToken: clearMediaGrant ? null : mediaToken ?? this.mediaToken,
      mediaExpiresAtMs: clearMediaGrant
          ? 0
          : mediaExpiresAtMs ?? this.mediaExpiresAtMs,
      mediaHost: clearMediaGrant ? null : mediaHost ?? this.mediaHost,
    );
  }
}

class ConnectClientController extends Notifier<ConnectClientState> {
  ConnectClientTransport? _transport;
  StreamSubscription<Map<String, dynamic>>? _messageSubscription;
  StreamSubscription<void>? _closedSubscription;
  StreamSubscription<AccountUser?>? _accountSubscription;
  final Map<String, Completer<ConnectMediaResolution>> _pendingResolves =
      <String, Completer<ConnectMediaResolution>>{};
  final Map<String, Completer<ConnectLibraryPageResult>> _pendingLibraryPages =
      <String, Completer<ConnectLibraryPageResult>>{};
  final Map<String, Completer<RecognitionResult>> _pendingRecognize =
      <String, Completer<RecognitionResult>>{};

  String? _pendingCode;
  String? _targetHost;
  int _targetPort = connectDefaultPort;
  bool _restored = false;
  int _lastStateSeq = -1;
  int _requestCounter = 0;
  int _connectionGeneration = 0;
  Timer? _handoffTimer;
  String? _pendingHandoffTitle;

  /// PC id the QR/reconnect promised. A welcome from anyone else is rejected
  /// instead of saving a pairing for the wrong machine.
  String? _expectedHostId;

  /// Relay channel that belongs to the pairing being established. Set after a
  /// successful redeem, or from a saved pairing when joining over the relay.
  ConnectRelayChannel? _pendingRelay;

  /// In-flight LAN-side redeem, so a slow relay never delays the local pair.
  Future<ConnectRelayChannel?>? _pendingRedeem;

  /// QR payload kept while the user signs in. `resumeAfterSignIn` replays it.
  ConnectQrPayload? _stashedQr;
  bool _resuming = false;

  Timer? _handshakeTimer;
  Timer? _approvalPollTimer;
  Timer? _approvalTimeoutTimer;
  int _approvalGeneration = 0;
  bool _approvalPollInFlight = false;

  /// Incoming frames are processed strictly in order: `paired` must land
  /// before `welcome`, even though both handlers await storage.
  Future<void> _frameQueue = Future<void>.value();

  /// Clears [state.error] so a new error can be shown.
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  @override
  ConnectClientState build() {
    unawaited(_accountSubscription?.cancel());
    _accountSubscription = null;

    final gateway = ref.watch(accountGatewayProvider);
    _accountSubscription = gateway?.changes.listen(
      _onAccountChanged,
      onError: (Object _) {
        // The account layer reports expected failures through its own state.
      },
    );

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
      await _connectPairing(pairing);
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
      _stashedQr = null;
      await _connectPairing(pairing);
      return;
    }

    state = state.copyWith(
      status: ConnectClientStatus.error,
      error: 'Enter the $connectPairingCodeLength-digit code shown on your PC.',
    );
  }

  /// Starts a first-time LAN pairing (or re-pairs a revoked phone).
  /// Mirrors [ConnectClientState.canRecognize] for callers that hold only the
  /// controller (the Identify flow and its tests).
  bool get canRecognize => state.canRecognize;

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

    _resetRemoteAttempt();
    _stashedQr = null;
    _expectedHostId = null;
    _pendingCode = trimmed;
    await _open(host.trim(), port, route: ConnectClientRoute.local);
  }

  /// Handles everything a scanned QR can mean: LAN-only pairing, LAN-first
  /// pairing with a relay fallback, or a relay-only pairing that needs
  /// sign-in and PC approval.
  Future<void> connectQr(ConnectQrPayload payload) async {
    if (!ref.mounted) return;

    _stashedQr = null;
    _resetRemoteAttempt();
    if (payload.isExpired(ref.read(connectClockProvider)())) {
      await _closeTransport();
      if (!ref.mounted) return;
      _fail('That QR code expired. Get a fresh code on the PC.');
      return;
    }

    final host = payload.host.trim();
    final port = payload.port;
    final code = payload.code.trim();
    final validCode =
        code.length == connectPairingCodeLength && int.tryParse(code) != null;
    final relay = payload.relay;
    final relayToken = payload.relayToken;

    // A QR for a different PC must not leave the old pairing visible while the
    // new attempt runs. The stored pairing is only replaced on paired/welcome.
    final saved = state.pairing;
    if (saved != null &&
        payload.hostId != null &&
        payload.hostId!.isNotEmpty &&
        saved.hostId.isNotEmpty &&
        saved.hostId != payload.hostId) {
      state = state.copyWith(clearPairing: true);
    }

    _targetHost = host;
    _targetPort = port;
    _expectedHostId = payload.hostId;

    await _closeTransport();
    if (!ref.mounted) return;

    state = state.copyWith(
      status: ConnectClientStatus.connecting,
      clearError: true,
      clearRoute: true,
      clearRelay: true,
      targetHost: host,
      targetPort: port,
    );

    if (relay == null || relayToken == null) {
      await _connectLanOnlyQr(payload, validCode: validCode);
      return;
    }

    final lanCandidate = host.isNotEmpty && validCode;
    final lanReachable = lanCandidate && await _probeLan(host, port);
    if (!ref.mounted) return;

    if (lanReachable) {
      // Redeem in parallel: a slow or failed relay must never delay the LAN
      // pairing, and a signed-out user still pairs locally.
      if (_canUseRelay()) {
        _pendingRedeem = _tryRedeem(payload);
      }
      _pendingCode = code;
      final opened = await _open(host, port, route: ConnectClientRoute.local);
      if (!ref.mounted) return;

      final redeem = _pendingRedeem;
      if (opened && redeem != null) {
        unawaited(_attachRedeemedRelay(redeem, _connectionGeneration));
      }
      if (!opened && state.status == ConnectClientStatus.error) {
        // The probe succeeded but the socket did not. Try the relay once.
        // Reuse the redeem already in flight: the token is single-use.
        final redeemed = redeem == null ? null : await redeem;
        _pendingRedeem = null;
        if (!ref.mounted) return;
        if (redeemed == null) {
          await _startRelayPairing(payload);
        } else {
          _pendingRelay = redeemed;
          _beginApprovalPolling(
            channel: redeemed,
            pairing: null,
            host: host,
            port: port,
            hostId: payload.hostId,
          );
        }
      }
      return;
    }

    await _startRelayPairing(payload);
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

  /// Reconnects the saved pairing. Picks LAN when reachable, otherwise the
  /// account relay; a relay-only pairing asks for sign-in instead of failing.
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
    _stashedQr = null;
    state = state.copyWith(pairing: pairing, hostName: pairing.hostName);
    await _connectPairing(pairing);
  }

  /// Replays a QR stashed for sign-in, or reconnects the saved pairing. Safe to
  /// call more than once; the screen and the account listener may both call it.
  Future<void> resumeAfterSignIn() async {
    if (!ref.mounted || _resuming) return;
    if (_accountUser() == null) return;

    final qr = _stashedQr;
    final pairing = state.pairing;
    final canResumeSaved = pairing != null && (pairing.relay?.isValid ?? false);
    if (qr == null && !canResumeSaved) return;

    _resuming = true;
    try {
      if (qr != null) {
        _stashedQr = null;
        await connectQr(qr);
      } else {
        await connectSaved();
      }
    } finally {
      _resuming = false;
    }
  }

  /// Closes the socket but keeps the pairing for a later reconnect.
  ///
  /// Cancelling an approval wait deletes the pending relay membership (best
  /// effort); disconnecting a live session keeps it.
  Future<void> disconnect() async {
    final wasWaiting = state.status == ConnectClientStatus.waitingForApproval;
    final route = state.route;
    final relay = state.relay ?? state.pairing?.relay;

    _resetRemoteAttempt();
    _stashedQr = null;
    _pendingCode = null;
    _clearHandoff();
    state = state.copyWith(
      status: ConnectClientStatus.idle,
      clearError: true,
      clearRoute: true,
      clearRelay: true,
      clearMediaGrant: true,
    );
    await _closeTransport();

    if (wasWaiting && route == ConnectClientRoute.relay && relay != null) {
      unawaited(_leaveRelayBestEffort(relay));
    }
  }

  /// Forgets the host, its LAN token and (best effort) its relay membership.
  Future<void> unpair() async {
    _resetRemoteAttempt();
    _stashedQr = null;
    _pendingCode = null;
    _clearHandoff();

    final saved =
        state.pairing ??
        await ref.read(connectStoreProvider).loadClientPairing();
    final relay = state.relay ?? saved?.relay;
    final account = _accountUser();

    await _closeTransport();
    if (!ref.mounted) return;

    if (relay != null &&
        account != null &&
        (saved == null ||
            saved.accountId == null ||
            saved.accountId == account.id)) {
      await _leaveRelayBestEffort(relay);
      if (!ref.mounted) return;
    }

    await ref.read(connectStoreProvider).clearClientPairing();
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
      // Mark an online handoff as pending: the host's next state snapshot
      // that shows this video playing flips the now-playing chip to
      // "Playing on PC" and stops the phone's local playback.
      _beginHandoff(
        mediaId: videoId,
        title: title,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Casts any track reference to the PC.
  ///
  /// Returns false if not connected, on relay, the host lacks the
  /// `play-local-track` capability, or sending fails.
  /// Sends a track to the PC for playback.
  ///
  /// Returns true when the message was sent, false if it couldn't be sent.
  /// The result (success or failure) arrives asynchronously via
  /// [_onPlayTrackFailed] — listen to [state.error] for the failure message.
  Future<bool> playTrackOnHost({
    required Map<String, dynamic> trackRef,
    String quality = 'balanced128',
  }) async {
    if (!state.canPlayTrackOnHost) return false;
    final transport = _transport;
    if (transport == null) return false;

    try {
      transport.send(
        ConnectPlayTrack(trackRef: trackRef, quality: quality).toJson(),
      );
      // Mark a local-file handoff as pending: the host's next state snapshot
      // that shows this media playing flips the now-playing chip to
      // "Playing on PC" and stops the phone's local playback.
      _beginHandoff(
        mediaId: trackRef['id'] as String?,
        title: trackRef['title'] as String?,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Asks the host (or client) to open a track detail page.
  ///
  /// [target] must be `'host'` (open on PC) or `'client'` (open on phone).
  /// Returns true when the message was sent, false if it couldn't be sent.
  Future<bool> openTrack({
    required Map<String, dynamic> trackRef,
    required String target,
  }) async {
    if (!state.canOpenTrack) return false;
    final transport = _transport;
    if (transport == null) return false;

    try {
      transport.send(
        ConnectOpenTrack(trackRef: trackRef, target: target).toJson(),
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

  /// Requests a page of the host's library. Correlated by [requestId]; stale
  /// results (unknown id) are ignored. Rejects on [ConnectError] or after
  /// [timeout] (10 s default).
  Future<ConnectLibraryPageResult> fetchLibraryPage({
    String? cursor,
    int limit = 100,
    String query = '',
    Duration timeout = const Duration(seconds: 10),
  }) {
    if (!state.isConnected) {
      return Future<ConnectLibraryPageResult>.error(
        const ConnectProtocolException('Connect to a PC first.'),
      );
    }
    if (!state.canBrowseRemoteLibrary) {
      return Future<ConnectLibraryPageResult>.error(
        const ConnectProtocolException(
          'This PC does not offer library browsing.',
        ),
      );
    }
    final transport = _transport;
    if (transport == null) {
      return Future<ConnectLibraryPageResult>.error(
        const ConnectProtocolException('Connect to a PC first.'),
      );
    }

    final requestId =
        'lp${ref.read(connectClockProvider)().microsecondsSinceEpoch}-'
        '${_requestCounter++}';
    final completer = Completer<ConnectLibraryPageResult>();
    _pendingLibraryPages[requestId] = completer;
    try {
      transport.send(
        ConnectLibraryPage(
          requestId: requestId,
          cursor: cursor,
          limit: limit.clamp(1, 200),
          query: query,
        ).toJson(),
      );
    } catch (error) {
      _pendingLibraryPages.remove(requestId);
      return Future<ConnectLibraryPageResult>.error(error);
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pendingLibraryPages.remove(requestId);
        throw TimeoutException('The host took too long to answer.');
      },
    );
  }

  /// Asks the paired host to identify the music in [pcm].
  ///
  /// Sends a `ConnectRecognize` message with base64-encoded raw PCM (the host
  /// and its helper add the WAV header) and awaits a `ConnectRecognized` or
  /// `ConnectRecognizeFailed` reply correlated by a unique request ID. Times out
  /// after [timeout] (default 20 s).
  ///
  /// Throws [ConnectProtocolException] when:
  /// - not connected
  /// - connected over relay (Identify is LAN-only)
  /// - host does not advertise the `recognize` capability
  /// - empty [pcm] (returns a [RecognitionFailure] with code `unavailable`
  ///   instead of throwing)
  ///
  /// Returns [RecognitionSuccess] on match, [RecognitionFailure] on failure.
  /// The failure code mirrors the host's [ConnectRecognizeFailed] codes.
  Future<RecognitionResult> recognize({
    required Uint8List pcm,
    int sampleRate = 16000,
    required int durationMs,
    Duration timeout = const Duration(seconds: 20),
  }) {
    if (!state.isConnected) {
      return Future<RecognitionResult>.error(
        const ConnectProtocolException('Connect to a PC first.'),
      );
    }
    if (state.isRelay) {
      return Future<RecognitionResult>.error(
        const ConnectProtocolException(
          'Identify only works when both devices are on the same Wi-Fi.',
        ),
      );
    }
    if (!state.canRecognize) {
      return Future<RecognitionResult>.error(
        const ConnectProtocolException('This PC cannot identify music.'),
      );
    }
    final transport = _transport;
    if (transport == null) {
      return Future<RecognitionResult>.error(
        const ConnectProtocolException('Connect to a PC first.'),
      );
    }
    if (pcm.isEmpty) {
      return Future<RecognitionResult>.value(
        RecognitionFailure(
          code: RecognitionFailure.unavailable,
          message: 'No audio was captured.',
        ),
      );
    }

    // Raw PCM16; the host writes the WAV header before calling the helper.
    final audioBase64 = base64Encode(pcm);

    final requestId =
        'rec${ref.read(connectClockProvider)().microsecondsSinceEpoch}-'
        '${_requestCounter++}';
    final completer = Completer<RecognitionResult>();
    _pendingRecognize[requestId] = completer;

    try {
      transport.send(
        ConnectRecognize(
          id: requestId,
          format: 'pcm16',
          sampleRate: sampleRate,
          durationMs: durationMs,
          audio: audioBase64,
        ).toJson(),
      );
    } catch (error) {
      _pendingRecognize.remove(requestId);
      return Future<RecognitionResult>.error(error);
    }

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pendingRecognize.remove(requestId);
        throw TimeoutException('The host took too long to answer.');
      },
    );
  }

  // ── Route selection ─────────────────────────────────────────────────────

  Future<void> _connectPairing(ConnectClientPairing pairing) async {
    if (!ref.mounted) return;
    _resetRemoteAttempt();

    final relay = (pairing.relay?.isValid ?? false) ? pairing.relay : null;
    final hasLan = pairing.hasLanToken && pairing.hostAddress.isNotEmpty;
    final hasRelay = relay != null;

    if (!hasLan && !hasRelay) {
      _fail('This pairing can no longer connect. Pair again with your PC.');
      return;
    }

    if (hasLan && hasRelay) {
      final lanReachable = await _probeLan(pairing.hostAddress, pairing.port);
      if (!ref.mounted) return;
      if (lanReachable) {
        final opened = await _open(
          pairing.hostAddress,
          pairing.port,
          route: ConnectClientRoute.local,
          token: pairing.token,
          pairing: pairing,
        );
        if (!ref.mounted) return;
        if (!opened) {
          await _openRelayPairing(pairing, relay);
        }
        return;
      }
      await _openRelayPairing(pairing, relay);
      if (ref.mounted && state.status == ConnectClientStatus.error) {
        // One last local attempt (the probe can be a false negative); never
        // loop back to the relay.
        await _open(
          pairing.hostAddress,
          pairing.port,
          route: ConnectClientRoute.local,
          token: pairing.token,
          pairing: pairing,
        );
      }
      return;
    }

    if (hasLan) {
      await _open(
        pairing.hostAddress,
        pairing.port,
        route: ConnectClientRoute.local,
        token: pairing.token,
        pairing: pairing,
      );
      return;
    }

    await _openRelayPairing(pairing, relay);
  }

  Future<void> _connectLanOnlyQr(
    ConnectQrPayload payload, {
    required bool validCode,
  }) async {
    final host = payload.host.trim();
    final port = payload.port;

    if (validCode) {
      _pendingCode = payload.code.trim();
      await _open(host, port, route: ConnectClientRoute.local);
      return;
    }

    final pairing = state.pairing;
    if (pairing != null &&
        pairing.hostAddress == host &&
        pairing.port == port &&
        pairing.hasLanToken) {
      await _open(
        host,
        port,
        route: ConnectClientRoute.local,
        token: pairing.token,
        pairing: pairing,
      );
      return;
    }

    _fail('Enter the $connectPairingCodeLength-digit code shown on your PC.');
  }

  Future<void> _startRelayPairing(ConnectQrPayload payload) async {
    final channel = payload.relay;
    final token = payload.relayToken;
    if (channel == null || token == null) {
      _fail('This QR code is incomplete. Scan a fresh QR code on the PC.');
      return;
    }

    final gateway = ref.read(accountGatewayProvider);
    final relayApi = ref.read(connectRelayProvider);
    if (gateway == null || relayApi == null) {
      _fail('Remote Connect is not configured in this build.');
      return;
    }

    if (gateway.currentUser == null) {
      // The screen shows its sign-in card and calls resumeAfterSignIn().
      _stashedQr = payload;
      _expectedHostId = payload.hostId;
      state = state.copyWith(
        status: ConnectClientStatus.needsSignIn,
        clearError: true,
        clearRoute: true,
        clearRelay: true,
        targetHost: payload.host,
        targetPort: payload.port,
      );
      return;
    }
    final account = gateway.currentUser;
    if (account == null) return;
    final accountId = account.id;

    state = state.copyWith(
      status: ConnectClientStatus.connecting,
      clearError: true,
      clearRoute: true,
      clearRelay: true,
      targetHost: payload.host,
      targetPort: payload.port,
    );

    try {
      final redeemed = await _redeem(payload);
      if (!ref.mounted) return;
      final ownerId = redeemed.ownerId;
      if (ownerId != null && ownerId != accountId) {
        throw const ConnectRelayException(
          'This PC is paired to a different Spotilark account. Sign in with '
          'that account to use remote control.',
        );
      }
      _pendingRelay = redeemed;
      _beginApprovalPolling(
        channel: redeemed,
        pairing: null,
        host: payload.host,
        port: payload.port,
        hostId: payload.hostId,
      );
    } on ConnectRelayException catch (error) {
      _fail(error.message);
    } on AccountException catch (error) {
      _fail(error.message);
    } catch (_) {
      _fail(
        'Could not join the relay. Check the internet connection and try '
        'again.',
      );
    }
  }

  Future<ConnectRelayChannel> _redeem(ConnectQrPayload payload) async {
    final relay = ref.read(connectRelayProvider);
    final qrChannel = payload.relay;
    final token = payload.relayToken;
    if (relay == null) {
      throw const ConnectRelayException(
        'Remote Connect is not configured in this build.',
      );
    }
    if (qrChannel == null ||
        token == null ||
        !qrChannel.isValid ||
        !connectRelayPairingTokenPattern.hasMatch(token)) {
      throw const ConnectRelayException(
        'This QR code is incomplete. Scan a fresh QR code on the PC.',
      );
    }

    final identity = await _identity();
    final redeemed = await relay.redeemPairing(
      token: token,
      deviceId: identity.deviceId,
      displayName: identity.deviceName,
    );
    if (!redeemed.isValid || redeemed.channelId != qrChannel.channelId) {
      throw const ConnectRelayException(
        'The relay channel did not match this QR code.',
      );
    }
    return redeemed;
  }

  /// LAN-side redeem: failures never affect the local pairing.
  Future<ConnectRelayChannel?> _tryRedeem(ConnectQrPayload payload) async {
    try {
      return await _redeem(payload);
    } on ConnectRelayException {
      return null;
    } on AccountException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _attachRedeemedRelay(
    Future<ConnectRelayChannel?> redeem,
    int generation,
  ) async {
    ConnectRelayChannel? channel;
    try {
      channel = await redeem;
    } catch (_) {
      channel = null;
    }
    if (identical(_pendingRedeem, redeem)) _pendingRedeem = null;
    if (!ref.mounted ||
        channel == null ||
        generation != _connectionGeneration) {
      return;
    }

    _pendingRelay = channel;
    final pairing = state.pairing;
    if (pairing != null &&
        (pairing.relay?.channelId != channel.channelId ||
            pairing.accountId == null)) {
      final updated = pairing.copyWith(
        relay: channel,
        accountId: _accountUser()?.id,
      );
      await ref.read(connectStoreProvider).saveClientPairing(updated);
      if (!ref.mounted || generation != _connectionGeneration) return;
      // A welcome may have replaced the pairing while the save was in flight;
      // never overwrite that newer state with the pre-save snapshot.
      if (identical(state.pairing, pairing)) {
        state = state.copyWith(pairing: updated, relay: channel);
        return;
      }
    }
    state = state.copyWith(relay: channel);
  }

  Future<void> _openRelayPairing(
    ConnectClientPairing pairing,
    ConnectRelayChannel? channel,
  ) async {
    final relay = channel ?? pairing.relay;
    if (relay == null || !relay.isValid) {
      _fail('This pairing has no remote channel. Pair again with your PC.');
      return;
    }

    final gateway = ref.read(accountGatewayProvider);
    final relayApi = ref.read(connectRelayProvider);
    if (gateway == null || relayApi == null) {
      _fail('Remote Connect is not configured in this build.');
      return;
    }

    final account = gateway.currentUser;
    if (account == null) {
      _pendingRelay = null;
      state = state.copyWith(
        status: ConnectClientStatus.needsSignIn,
        clearError: true,
        pairing: pairing,
        hostName: pairing.hostName,
        clearRoute: true,
        clearRelay: true,
      );
      return;
    }

    final ownerId = relay.ownerId;
    if ((pairing.accountId != null && pairing.accountId != account.id) ||
        (ownerId != null && ownerId != account.id)) {
      _fail(
        'This PC is paired to a different Spotilark account. Sign in with '
        'that account to use remote control.',
      );
      return;
    }

    _pendingRelay = relay;
    _expectedHostId = pairing.hostId.isEmpty ? null : pairing.hostId;

    String? membership;
    try {
      final deviceId = await ref.read(connectStoreProvider).deviceId();
      if (!ref.mounted) return;
      membership = await relayApi.memberStatus(relay, deviceId);
    } on ConnectRelayException catch (error) {
      _fail(error.message);
      return;
    } on AccountException catch (error) {
      _fail(error.message);
      return;
    } catch (_) {
      _fail('Could not reach the relay. Check the internet connection.');
      return;
    }
    if (!ref.mounted) return;

    if (membership == connectRelayMemberActive) {
      await _openRelay(
        relay,
        pairing: pairing,
        host: pairing.hostAddress,
        port: pairing.port,
      );
      return;
    }
    if (membership == connectRelayMemberPending) {
      _beginApprovalPolling(
        channel: relay,
        pairing: pairing,
        host: pairing.hostAddress,
        port: pairing.port,
        hostId: pairing.hostId.isEmpty ? null : pairing.hostId,
      );
      return;
    }
    if (membership == connectRelayMemberBlocked) {
      _fail('The PC denied this phone.');
      return;
    }
    _fail(
      'This phone is no longer paired with ${pairing.hostName}. Scan a fresh '
      'QR code on the PC.',
    );
  }

  Future<bool> _openRelay(
    ConnectRelayChannel channel, {
    ConnectClientPairing? pairing,
    String? host,
    int? port,
  }) {
    final targetHost = host ?? _targetHost ?? pairing?.hostAddress ?? '';
    final targetPort = port ?? _targetPort;
    return _open(
      targetHost,
      targetPort,
      route: ConnectClientRoute.relay,
      pairing: pairing,
      relay: channel,
      expectedHostId: pairing?.hostId,
    );
  }

  // ── Approval polling ────────────────────────────────────────────────────

  void _beginApprovalPolling({
    required ConnectRelayChannel channel,
    required ConnectClientPairing? pairing,
    String? host,
    int? port,
    String? hostId,
  }) {
    _cancelApprovalPolling();
    _cancelHandshakeTimer();

    _pendingRelay = channel;
    _expectedHostId = hostId;
    if (host != null) _targetHost = host;
    if (port != null) _targetPort = port;

    state = state.copyWith(
      status: ConnectClientStatus.waitingForApproval,
      clearError: true,
      pairing: pairing,
      hostName: pairing?.hostName ?? state.hostName,
      route: ConnectClientRoute.relay,
      relay: channel,
      targetHost: host ?? state.targetHost,
      targetPort: port ?? state.targetPort,
    );

    final generation = _approvalGeneration;
    _approvalPollTimer = Timer.periodic(
      ref.read(connectApprovalPollIntervalProvider),
      (_) => unawaited(_pollApproval(generation, channel)),
    );
    _approvalTimeoutTimer = Timer(ref.read(connectApprovalTimeoutProvider), () {
      if (!ref.mounted || generation != _approvalGeneration) return;
      _cancelApprovalPolling();
      _fail(
        'The PC did not approve this phone in time. Scan a fresh QR code on '
        'the PC.',
      );
    });
  }

  Future<void> _pollApproval(
    int generation,
    ConnectRelayChannel channel,
  ) async {
    if (!ref.mounted || generation != _approvalGeneration) return;
    if (_approvalPollInFlight) return;
    _approvalPollInFlight = true;

    try {
      final relay = ref.read(connectRelayProvider);
      if (relay == null) {
        if (generation != _approvalGeneration) return;
        _fail('Remote Connect is not configured in this build.');
        return;
      }

      final deviceId = await ref.read(connectStoreProvider).deviceId();
      if (!ref.mounted || generation != _approvalGeneration) return;
      final membership = await relay.memberStatus(channel, deviceId);
      if (!ref.mounted || generation != _approvalGeneration) return;

      if (membership == connectRelayMemberActive) {
        final pairing = state.pairing;
        final host = _targetHost;
        final port = _targetPort;
        _cancelApprovalPolling();
        await _openRelay(channel, pairing: pairing, host: host, port: port);
      } else if (membership == connectRelayMemberBlocked) {
        _fail('The PC denied this phone.');
      } else if (membership != connectRelayMemberPending) {
        _fail(
          'This phone is no longer on the PC\'s remote list. Scan a fresh QR '
          'code on the PC.',
        );
      }
    } catch (_) {
      // A transient network failure keeps the wait alive; the approval
      // timeout ends it with an explanation.
    } finally {
      _approvalPollInFlight = false;
    }
  }

  void _cancelApprovalPolling() {
    _approvalPollTimer?.cancel();
    _approvalTimeoutTimer?.cancel();
    _approvalPollTimer = null;
    _approvalTimeoutTimer = null;
    _approvalGeneration++;
    _approvalPollInFlight = false;
  }

  // ── Connection ──────────────────────────────────────────────────────────

  Future<bool> _open(
    String host,
    int port, {
    required ConnectClientRoute route,
    String? token,
    ConnectClientPairing? pairing,
    ConnectRelayChannel? relay,
    String? expectedHostId,
  }) async {
    if (route == ConnectClientRoute.local && host.isEmpty) {
      _fail('Enter the PC address shown on the Connect screen.');
      return false;
    }
    if (port < 1 || port > 65535) {
      _fail('The port must be between 1 and 65535.');
      return false;
    }
    if (route == ConnectClientRoute.relay && relay == null) {
      _fail('This pairing has no remote channel. Pair again with your PC.');
      return false;
    }

    _cancelHandshakeTimer();
    await _closeTransport();
    // A token reconnect never carries a pairing code. A first-time pairing
    // sets _pendingCode before opening and must survive the transport swap.
    if (token != null) _pendingCode = null;
    _lastStateSeq = -1;
    _targetHost = host;
    _targetPort = port;

    if (expectedHostId != null) {
      _expectedHostId = expectedHostId.isEmpty ? null : expectedHostId;
    } else if (pairing != null) {
      _expectedHostId = pairing.hostId.isEmpty ? null : pairing.hostId;
    }

    ConnectClientTransport transport;
    try {
      transport = route == ConnectClientRoute.relay
          ? ref.read(connectRelayClientTransportFactoryProvider)(relay!)
          : ref.read(connectClientTransportFactoryProvider)();
    } catch (error) {
      _fail(
        route == ConnectClientRoute.relay
            ? _relayUnreachableMessage(host)
            : _connectionError(error, host, port),
      );
      return false;
    }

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
      route: route,
      relay: relay,
      clearRelay: relay == null,
    );

    try {
      await transport.connect(host, port);
      if (!ref.mounted) {
        await transport.close();
        return false;
      }
      final identity = await _identity();
      if (!ref.mounted || _transport != transport) {
        await transport.close();
        return false;
      }
      transport.send(
        ConnectHello(
          deviceId: identity.deviceId,
          deviceName: identity.deviceName,
          deviceType: identity.deviceType,
          // LAN keeps its bearer token; relay membership is the credential.
          token: route == ConnectClientRoute.relay ? null : token,
          capabilities: ConnectCapabilities.all,
        ).toJson(),
      );
      _startHandshakeTimer(transport, route, host, port);
      return true;
    } catch (error) {
      if (!ref.mounted) return false;
      await _closeTransport();
      if (!ref.mounted) return false;
      _fail(
        route == ConnectClientRoute.relay
            ? _relayUnreachableMessage(host)
            : _connectionError(error, host, port),
      );
      return false;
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

  AccountUser? _accountUser() {
    try {
      return ref.read(accountGatewayProvider)?.currentUser;
    } catch (_) {
      return null;
    }
  }

  bool _canUseRelay() =>
      _accountUser() != null && ref.read(connectRelayProvider) != null;

  Future<bool> _probeLan(String host, int port) async {
    if (host.isEmpty || port < 1 || port > 65535) return false;
    try {
      return await ref.read(connectLanProbeProvider)(host, port);
    } catch (_) {
      return false;
    }
  }

  // ── Account changes ─────────────────────────────────────────────────────

  void _onAccountChanged(AccountUser? user) {
    if (!ref.mounted) return;

    if (user == null) {
      _stashedQr = null;
      final wasRemote =
          state.route == ConnectClientRoute.relay ||
          state.status == ConnectClientStatus.waitingForApproval;
      if (!wasRemote) return;

      _cancelApprovalPolling();
      _cancelHandshakeTimer();
      _pendingRelay = null;
      _pendingRedeem = null;
      unawaited(_closeTransport());
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error: 'Signed out — remote control stopped.',
        clearRoute: true,
        clearRelay: true,
      );
      return;
    }

    if (state.status == ConnectClientStatus.needsSignIn) {
      unawaited(Future<void>.microtask(resumeAfterSignIn));
    }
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
      case final ConnectLibraryPageResult result:
        _onLibraryPageResult(result);
      case final ConnectRecognized recognized:
        _onRecognized(recognized);
      case final ConnectRecognizeFailed failed:
        _onRecognizeFailed(failed);
      case final ConnectPlayTrackFailed failed:
        _onPlayTrackFailed(failed);
      case final ConnectMediaGrant grant:
        _onMediaGrant(grant);
      case final ConnectError error:
        await _onError(error);
      case final ConnectPing ping:
        _transport?.send(ConnectPong(sentAtMs: ping.sentAtMs).toJson());
      default:
        break;
    }
  }

  void _onRecognized(ConnectRecognized recognized) {
    final completer = _pendingRecognize.remove(recognized.id);
    if (completer == null || completer.isCompleted) return;
    completer.complete(
      RecognitionSuccess(
        key: recognized.key,
        title: recognized.title,
        artist: recognized.artist,
        album: recognized.album,
        artworkUrl: recognized.artworkUrl,
        score: recognized.score,
        matchedTrackId: recognized.matchedTrackId,
        youtubeVideoId: recognized.youtubeVideoId,
      ),
    );
  }

  void _onRecognizeFailed(ConnectRecognizeFailed failed) {
    final completer = _pendingRecognize.remove(failed.id);
    if (completer == null || completer.isCompleted) return;
    completer.complete(
      RecognitionFailure(code: failed.code, message: failed.message),
    );
  }

  void _onPlayTrackFailed(ConnectPlayTrackFailed failed) {
    // Fire-and-forget send: no pending completer. Surface the error to the UI
    // so it can show a snackbar/toast.
    if (!ref.mounted) return;
    state = state.copyWith(error: failed.message);
  }

  void _onLibraryPageResult(ConnectLibraryPageResult result) {
    final completer = _pendingLibraryPages.remove(result.requestId);
    if (completer == null || completer.isCompleted) return;
    completer.complete(result);
  }

  void _onMediaGrant(ConnectMediaGrant grant) {
    if (!state.isConnected) return;
    state = state.copyWith(
      mediaToken: grant.token,
      mediaExpiresAtMs: grant.expiresAtMs,
      mediaHost: _targetHost ?? state.pairing?.hostAddress,
    );
  }

  Future<void> _onPairRequired(ConnectPairRequired request) async {
    if (state.isConnected) return;
    _cancelHandshakeTimer();

    if (state.isRelay) {
      // A trusted relay peer never needs the LAN code. This means the PC
      // revoked or never approved the membership.
      const message =
          'The PC did not approve this phone. Scan a fresh QR code on the PC.';
      _cancelApprovalPolling();
      await _closeTransport();
      if (!ref.mounted) return;
      _fail(message);
      return;
    }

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
    final expected = _expectedHostId;
    if (expected != null && expected.isNotEmpty && paired.hostId != expected) {
      const message =
          'This QR code belongs to a different PC. Scan the QR code shown on '
          'the PC you want to control.';
      await _closeTransport();
      if (!ref.mounted) return;
      _fail(message);
      return;
    }

    final host = _targetHost ?? state.pairing?.hostAddress ?? '';
    final port = _targetPort;

    final pairing = ConnectClientPairing(
      hostId: paired.hostId,
      hostName: paired.hostName,
      hostAddress: host,
      port: port,
      token: paired.token,
      pairedAt: ref.read(connectClockProvider)(),
      relay: _pendingRelay,
      accountId: _accountUser()?.id,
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
    _cancelHandshakeTimer();

    final expected = _expectedHostId;
    if (expected != null && expected.isNotEmpty && welcome.hostId != expected) {
      const message =
          'This QR code belongs to a different PC. Scan the QR code shown on '
          'the PC you want to control.';
      await _closeTransport();
      if (!ref.mounted) return;
      _fail(message);
      return;
    }
    _expectedHostId = null;

    _lastStateSeq = -1;
    // Record the connected host/port for media URL construction.
    final connectedHost = _targetHost ?? state.pairing?.hostAddress;
    final connectedPort = _targetPort;
    state = state.copyWith(
      status: ConnectClientStatus.connected,
      hostName: welcome.hostName,
      capabilities: welcome.capabilities,
      playback: welcome.playback,
      clearError: true,
      mediaHost: connectedHost,
      targetPort: connectedPort,
    );

    final relay = _pendingRelay ?? state.relay;
    final accountId = _accountUser()?.id;
    final pairing = state.pairing;

    final differentHost =
        pairing != null &&
        state.isRelay &&
        relay != null &&
        pairing.hostId != welcome.hostId;

    if (pairing == null || differentHost) {
      // First welcome over a relay-only pairing: there is no LAN token or
      // address to preserve, so save what the QR and welcome told us.
      if (relay == null || !relay.isValid) return;
      final created = ConnectClientPairing(
        hostId: welcome.hostId,
        hostName: welcome.hostName,
        hostAddress: _targetHost ?? '',
        port: _targetPort,
        token: '',
        pairedAt: ref.read(connectClockProvider)(),
        relay: relay,
        accountId: accountId,
      );
      await store.saveClientPairing(created);
      if (!ref.mounted || _transport == null) return;
      state = state.copyWith(pairing: created, relay: relay);
      return;
    }

    final updated = pairing.copyWith(
      hostName: welcome.hostName,
      hostId: welcome.hostId,
      relay: relay,
      accountId: pairing.accountId ?? accountId,
    );
    if (updated == pairing) return;
    if (_transport == null) return;
    state = state.copyWith(pairing: updated, relay: relay);
    await store.saveClientPairing(updated);
  }

  void _onState(ConnectState message) {
    if (!state.isConnected) return;
    if (message.stateSeq <= _lastStateSeq) return;
    _lastStateSeq = message.stateSeq;

    // Confirm a pending handoff: host is now playing the media we sent it.
    if (_considerHandoff(message.playback)) {
      state = state.copyWith(playback: message.playback);
      return;
    }
    state = state.copyWith(playback: message.playback);
  }

  /// Marks a phone-initiated handoff as pending. The host's next `state`
  /// snapshot that shows matching media playing confirms it: the now-playing
  /// chip flips to "Playing on PC" and the phone's local playback stops.
  void _beginHandoff({String? mediaId, String? title}) {
    _handoffTimer?.cancel();
    _pendingHandoffTitle = title;
    state = state.copyWith(handoffStatus: ConnectHandoffStatus.idle);
    // Wait up to 8s for the host to confirm. If it never does, fall back to
    // plain "Connected to PC".
    _handoffTimer = Timer(const Duration(seconds: 8), () {
      if (state.handoffStatus == ConnectHandoffStatus.idle) {
        state = state.copyWith(clearHandoff: true);
      }
    });
  }

  /// Called when a fresh `ConnectState` arrives from the host. If a handoff is
  /// pending and the snapshot shows the handed-off media playing, confirm it
  /// and stop the phone's local playback.
  bool _considerHandoff(ConnectPlaybackSnapshot playback) {
    if (!playback.playing || !playback.hasMedia) return false;
    if (state.handoffStatus != ConnectHandoffStatus.idle) return false;
    final pending = _pendingHandoffTitle;
    final matches = playback.title != null &&
        pending != null &&
        playback.title?.toLowerCase() == pending.toLowerCase();
    if (!matches) return false;
    _handoffTimer?.cancel();
    state = state.copyWith(
      handoffStatus: ConnectHandoffStatus.playingOnPc,
      playback: playback,
    );
    // Stop the phone's local playback now that the PC is playing it.
    try {
      ref.read(audioHandlerProvider).pause().catchError((_) {});
    } catch (_) {
      // No handler yet — safe to ignore.
    }
    return true;
  }

  /// Clears a pending or confirmed handoff (disconnect, new handoff, timeout).
  void _clearHandoff() {
    _handoffTimer?.cancel();
    state = state.copyWith(clearHandoff: true);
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
      final resolve = _pendingResolves.remove(error.requestId);
      if (resolve != null && !resolve.isCompleted) {
        resolve.completeError(ConnectProtocolException(error.message));
        return;
      }
      final page = _pendingLibraryPages.remove(error.requestId);
      if (page != null && !page.isCompleted) {
        page.completeError(ConnectProtocolException(error.message));
        return;
      }
    }

    if (error.code == 'unpaired') {
      _cancelApprovalPolling();
      _cancelHandshakeTimer();
      _pendingRelay = null;
      _pendingRedeem = null;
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
        clearRoute: true,
        clearRelay: true,
        clearMediaGrant: true,
      );
      return;
    }

    if (ref.mounted) {
      state = state.copyWith(error: error.message);
    }
  }

  // ── Timers and teardown ─────────────────────────────────────────────────

  void _startHandshakeTimer(
    ConnectClientTransport transport,
    ConnectClientRoute route,
    String host,
    int port,
  ) {
    _cancelHandshakeTimer();
    _handshakeTimer = Timer(ref.read(connectHandshakeTimeoutProvider), () {
      _handshakeTimer = null;
      if (!ref.mounted || _transport != transport) return;
      unawaited(_handshakeTimedOut(route, host, port));
    });
  }

  Future<void> _handshakeTimedOut(
    ConnectClientRoute route,
    String host,
    int port,
  ) async {
    await _closeTransport();
    if (!ref.mounted) return;
    _fail(
      route == ConnectClientRoute.relay
          ? _relayUnreachableMessage()
          : _localUnreachableMessage(host, port),
    );
  }

  void _cancelHandshakeTimer() {
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
  }

  void _handleClosed() {
    if (!ref.mounted) return;
    if (_transport == null) return;
    _connectionGeneration++;
    _cancelHandshakeTimer();

    final wasActive =
        state.status == ConnectClientStatus.connecting ||
        state.status == ConnectClientStatus.connected ||
        state.status == ConnectClientStatus.waitingForCode;
    final wasConnected = state.status == ConnectClientStatus.connected;
    final wasRelay = state.isRelay;
    final hostName = state.hostName;

    unawaited(_messageSubscription?.cancel());
    unawaited(_closedSubscription?.cancel());
    _messageSubscription = null;
    _closedSubscription = null;
    _transport = null;
    _pendingCode = null;

    _failPendingOnClose();

    if (!wasActive) return;
    if (wasRelay) {
      state = state.copyWith(
        status: ConnectClientStatus.error,
        error: wasConnected
            ? 'Remote connection to ${hostName ?? 'the PC'} was lost.'
            : _relayUnreachableMessage(hostName),
        clearMediaGrant: true,
      );
      return;
    }

    state = state.copyWith(
      status: ConnectClientStatus.error,
      error: wasConnected
          ? 'Connection to ${hostName ?? 'the PC'} was lost.'
          : 'Could not reach ${_targetHost ?? 'the PC'}. Check the IP, the '
                'port and that Connect is on.',
      clearMediaGrant: true,
    );
  }

  Future<void> _closeTransport() async {
    _connectionGeneration++;
    _cancelHandshakeTimer();
    final messages = _messageSubscription;
    final closed = _closedSubscription;
    _messageSubscription = null;
    _closedSubscription = null;
    await messages?.cancel();
    await closed?.cancel();

    final transport = _transport;
    _transport = null;
    _failPendingOnClose();
    try {
      await transport?.close();
    } catch (_) {
      // Already gone.
    }
  }

  /// Completes everything waiting on the link after it is gone.
  ///
  /// `_handleClosed` covers a peer-initiated close; an explicit `disconnect`
  /// cancels the listeners first, so it must fail the maps itself.
  void _failPendingOnClose() {
    for (final completer in _pendingResolves.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const ConnectProtocolException('The connection to the PC closed.'),
        );
      }
    }
    _pendingResolves.clear();
    for (final completer in _pendingLibraryPages.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const ConnectProtocolException('The connection to the PC closed.'),
        );
      }
    }
    _pendingLibraryPages.clear();
    for (final completer in _pendingRecognize.values) {
      if (!completer.isCompleted) {
        completer.complete(
          RecognitionFailure(
            code: RecognitionFailure.unavailable,
            message: 'The connection to your PC was lost.',
          ),
        );
      }
    }
    _pendingRecognize.clear();
  }

  void _disposeSync() {
    _cancelApprovalPolling();
    _cancelHandshakeTimer();
    _handoffTimer?.cancel();
    _handoffTimer = null;
    unawaited(_accountSubscription?.cancel());
    _accountSubscription = null;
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
    for (final completer in _pendingLibraryPages.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const ConnectProtocolException('Connect was closed.'),
        );
      }
    }
    _pendingLibraryPages.clear();
    for (final completer in _pendingRecognize.values) {
      if (!completer.isCompleted) {
        completer.complete(
          RecognitionFailure(
            code: RecognitionFailure.unavailable,
            message: 'The connection to your PC was lost.',
          ),
        );
      }
    }
    _pendingRecognize.clear();
  }

  /// Cancels every transient remote attempt without touching the saved pairing.
  void _resetRemoteAttempt() {
    _cancelApprovalPolling();
    _cancelHandshakeTimer();
    _pendingCode = null;
    _pendingRelay = null;
    _pendingRedeem = null;
    _expectedHostId = null;
  }

  Future<void> _leaveRelayBestEffort(ConnectRelayChannel channel) async {
    try {
      final relay = ref.read(connectRelayProvider);
      if (relay == null) return;
      final deviceId = await ref.read(connectStoreProvider).deviceId();
      await relay.leaveChannel(channel, deviceId);
    } catch (_) {
      // Best effort: local state is cleared regardless.
    }
  }

  void _fail(String message) {
    if (!ref.mounted) return;
    _cancelApprovalPolling();
    state = state.copyWith(
      status: ConnectClientStatus.error,
      error: message,
      clearRoute: true,
      clearRelay: true,
    );
  }

  String _relayUnreachableMessage([String? fallbackHost]) {
    final hostName = state.hostName?.trim() ?? '';
    final host = fallbackHost?.trim() ?? '';
    final name = hostName.isNotEmpty
        ? hostName
        : host.isNotEmpty
        ? host
        : 'the PC';
    return 'Could not reach $name over the relay. Check the internet '
        'connection.';
  }

  static String _localUnreachableMessage(String host, int port) {
    return 'Could not reach $host:$port. Check the IP, the port and that '
        'Connect is on.';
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
