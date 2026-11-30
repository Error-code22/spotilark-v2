/// Supabase Realtime implementation of the Connect transport.
///
/// Both sides subscribe to the private topic `connect:<channel_id>` and move
/// the same JSON frames the LAN WebSocket moves. A broadcast envelope adds who
/// sent it (`from`) and, host → phone, who it is for (`to`), because every
/// device on the channel shares one topic.
///
/// Membership is proved by the account layer before the topic policy allows a
/// subscription; no per-device relay secret exists. The host still checks the
/// sender against its active member cache before trusting a frame, and exposes
/// every relay phone as a [ConnectTrustedPeer] so the controller skips the LAN
/// token handshake.
library;

import 'dart:async';

import 'package:supabase/supabase.dart';

import '../domain/connect_models.dart';
import '../domain/connect_relay_models.dart';
import 'connect_relay.dart';
import 'connect_store.dart';
import 'connect_transport.dart';

/// How long either side waits for the private topic to subscribe.
const Duration _relaySubscribeTimeout = Duration(seconds: 20);

/// A phone that stopped receiving frames for this long is treated as gone.
const Duration _relayLivenessTimeout = Duration(seconds: 30);

/// Phone-side relay connection.
class RelayConnectClientTransport implements ConnectClientTransport {
  RelayConnectClientTransport({
    required ConnectRelayApi relay,
    required ConnectRelayChannel channel,
    required String deviceName,
    DateTime Function()? clock,
  }) : _relay = relay,
       _channel = channel,
       _clock = clock ?? DateTime.now;

  final ConnectRelayApi _relay;
  final ConnectRelayChannel _channel;
  final DateTime Function() _clock;

  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _closed = StreamController<void>.broadcast();

  SupabaseClient? _client;
  RealtimeChannel? _topic;
  String? _deviceId;
  DateTime? _lastInbound;
  Timer? _liveness;
  bool _closedFlag = false;

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Stream<void> get closed => _closed.stream;

  @override
  Future<void> connect(String host, int port) async {
    if (_closedFlag) throw StateError('Transport is closed.');

    final deviceId = await _relay.deviceId();
    if (_closedFlag) return;
    _deviceId = deviceId;

    // The PC approves every new phone. Refuse before opening a socket when the
    // membership is pending, blocked or gone.
    final status = await _relay.memberStatus(_channel, deviceId);
    if (_closedFlag) return;
    switch (status) {
      case connectRelayMemberPending:
        throw const ConnectRelayException(
          'Waiting for the PC to approve this phone.',
        );
      case connectRelayMemberBlocked:
        throw const ConnectRelayException('The PC denied this phone.');
      case connectRelayMemberActive:
        break;
      default:
        throw const ConnectRelayException(
          'This phone is not paired with the PC anymore. Scan a fresh QR code '
          'on the PC.',
        );
    }

    final client = await _relayClient(_relay);
    if (_closedFlag) return;
    _client = client;

    final topic = client.channel(
      _channel.topic,
      opts: const RealtimeChannelConfig(private: true),
    );
    _topic = topic;
    topic
      ..onBroadcast(event: connectRelayFrameEvent, callback: _onFrame)
      ..onBroadcast(event: connectRelayKickEvent, callback: _onKick);

    await _subscribeTopic(
      topic,
      channelError: (error) => ConnectRelayException(_subscribeMessage(error)),
    );
    if (_closedFlag) return;

    // The host pushes state every few seconds; silence means the PC is gone.
    _lastInbound = _clock();
    _liveness ??= Timer.periodic(const Duration(seconds: 5), (_) {
      final last = _lastInbound;
      if (last == null) return;
      if (_clock().difference(last) >= _relayLivenessTimeout) {
        unawaited(_close());
      }
    });
  }

  void _onFrame(Map<String, dynamic> payload) {
    if (_closedFlag) return;
    final from = payload['from'];
    if (from is! String || from.isEmpty || from == _deviceId) return;
    final to = payload['to'];
    if (to is String && to.isNotEmpty && to != _deviceId) return;
    final raw = payload['frame'];
    if (raw is! Map) return;

    _lastInbound = _clock();
    _messages.add(raw.cast<String, dynamic>());
  }

  void _onKick(Map<String, dynamic> payload) {
    if (_closedFlag) return;
    final to = payload['to'];
    if (to is String && to.isNotEmpty && to != _deviceId) return;
    unawaited(_close());
  }

  @override
  void send(Map<String, dynamic> message) {
    if (_closedFlag) return;
    final topic = _topic;
    final from = _deviceId;
    if (topic == null || from == null) return;
    unawaited(_broadcast(topic, from, null, message));
  }

  @override
  Future<void> close() => _close();

  Future<void> _close() async {
    if (_closedFlag) return;
    _closedFlag = true;
    _liveness?.cancel();
    _liveness = null;

    final topic = _topic;
    _topic = null;
    final client = _client;
    _client = null;
    // Only the Realtime channel goes away. Membership stays until the user
    // explicitly unpairs (which deletes the row through the relay service).
    if (topic != null && client != null) {
      try {
        await client.removeChannel(topic).timeout(const Duration(seconds: 3));
      } catch (_) {
        // Already disconnected; the local channel is gone either way.
      }
    }

    if (!_messages.isClosed) await _messages.close();
    if (!_closed.isClosed) {
      _closed.add(null);
      await _closed.close();
    }
  }

  static String _subscribeMessage(Object? error) {
    final raw = error?.toString() ?? '';
    if (raw.toLowerCase().contains('unauthori')) {
      return 'The PC no longer accepts this phone on its relay channel. '
          'Ask the PC to allow it again.';
    }
    if (raw.isEmpty) {
      return 'Could not join the relay channel.';
    }
    return 'Could not join the relay channel. Try again.';
  }
}

/// Desktop-side relay transport. One [ConnectPeer] per remote phone.
class RelayConnectHostTransport
    implements ConnectHostTransport, ConnectRelayHostInfo {
  RelayConnectHostTransport({
    required ConnectRelayApi relay,
    required String deviceName,
    required String platform,
    Duration memberPollInterval = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _relay = relay,
       _deviceName = deviceName,
       _memberPollInterval = memberPollInterval,
       _clock = clock ?? DateTime.now;

  final ConnectRelayApi _relay;
  final String _deviceName;

  /// Pending members come from REST polling, not Realtime, to keep the free
  /// tier's message budget for playback frames.
  final Duration _memberPollInterval;
  final DateTime Function() _clock;

  final StreamController<ConnectPeer> _peersController =
      StreamController<ConnectPeer>.broadcast();
  final StreamController<void> _changes = StreamController<void>.broadcast();
  final Map<String, _RelayHostPeer> _peers = <String, _RelayHostPeer>{};
  final Map<String, ConnectRelayMember> _activeMembers =
      <String, ConnectRelayMember>{};
  final Map<String, Future<void>> _delivery = <String, Future<void>>{};

  SupabaseClient? _client;
  RealtimeChannel? _topic;
  ConnectRelayChannel? _channel;
  String? _deviceId;
  String? _pairingToken;
  String? _error;
  List<ConnectRelayMember> _pending = const <ConnectRelayMember>[];
  Timer? _memberTimer;
  Future<bool>? _refreshing;
  bool _starting = false;
  bool _started = false;
  bool _stopped = false;

  @override
  Stream<ConnectPeer> get peers => _peersController.stream;

  /// The relay has no local port; the composite reports the LAN one.
  @override
  int get port => 0;

  @override
  List<String> get addresses => const <String>[];

  @override
  ConnectRelayChannel? get relayChannel => _channel;

  @override
  String? get relayError => _error;

  @override
  bool get relayStarting => _starting;

  @override
  String? get pairingToken => _pairingToken;

  @override
  List<ConnectRelayMember> get pendingMembers => _pending;

  @override
  Stream<void> get relayChanges => _changes.stream;

  /// Paired-device persistence lives in the store the concrete relay owns.
  ///
  /// [ConnectRelayApi] deliberately has no store so tests can fake the whole
  /// service; a fake simply skips the convenience rows.
  ConnectStore? get _store {
    final relay = _relay;
    return relay is ConnectRelay ? relay.store : null;
  }

  @override
  Future<void> start({int port = 8787}) async {
    if (_started) return;
    if (_stopped) throw StateError('Transport already stopped.');
    _started = true;
    _starting = true;
    _error = null;
    _emitChanges();

    try {
      final deviceId = await _relay.deviceId();
      if (_stopped) return;
      _deviceId = deviceId;

      final channel = await _relay.ensureHostChannel(
        deviceId: deviceId,
        displayName: _deviceName,
      );
      if (_stopped) return;
      _channel = channel;

      final client = await _relayClient(_relay);
      if (_stopped) return;
      _client = client;

      await _refreshMembers();
      if (_stopped) return;

      final topic = client.channel(
        channel.topic,
        opts: const RealtimeChannelConfig(private: true),
      );
      _topic = topic;
      topic.onBroadcast(event: connectRelayFrameEvent, callback: _onFrame);

      await _subscribeTopic(
        topic,
        channelError: (_) => const ConnectRelayException(
          'The relay refused the PC channel. Try again.',
        ),
      );
      if (_stopped) {
        await _removeTopic();
        return;
      }

      _startMemberPoll();
      _pairingToken = await _relay.createPairingToken(channel);
      if (_stopped) return;

      _starting = false;
      _emitChanges();
    } catch (error) {
      if (!_stopped) {
        _error = _startMessage(error);
        // Do not advertise a channel that has no live listener. The database
        // row is kept, so the next start (or restart) reuses it.
        _channel = null;
        _pairingToken = null;
        _pending = const <ConnectRelayMember>[];
        _activeMembers.clear();
        _memberTimer?.cancel();
        _memberTimer = null;
        await _removeTopic();
        _starting = false;
        _emitChanges();
      }
      rethrow;
    }
  }

  void _startMemberPoll() {
    _memberTimer?.cancel();
    _memberTimer = Timer.periodic(_memberPollInterval, (_) {
      // The poll is best effort; a listener or socket failure must not become
      // an unhandled async error in the host.
      unawaited(_refreshMembers().catchError((Object _) => false));
    });
  }

  /// Coalesces overlapping polls: a slow request never stacks up.
  Future<bool> _refreshMembers() {
    return _refreshing ??= _doRefreshMembers().whenComplete(() {
      _refreshing = null;
    });
  }

  Future<bool> _doRefreshMembers() async {
    final channel = _channel;
    if (channel == null || _stopped) return false;

    final List<ConnectRelayMember> members;
    try {
      members = await _relay.listMembers(channel);
    } catch (_) {
      // Best effort: the next poll retries. A transient REST failure must not
      // mark the live relay unavailable.
      return false;
    }
    if (_stopped || channel != _channel) return false;

    final previousActive = _activeMembers.keys.toSet();
    final previousPending = <String>{for (final row in _pending) row.deviceId};

    _activeMembers.clear();
    final pending = <ConnectRelayMember>[];
    for (final member in members) {
      if (member.deviceId.isEmpty) continue;
      // The host controls itself directly; it is not a remote peer.
      if (member.deviceId == _deviceId || member.isHost) continue;
      if (member.isActive) {
        _activeMembers[member.deviceId] = member;
      } else if (member.isPending) {
        pending.add(member);
      }
    }
    _pending = List<ConnectRelayMember>.unmodifiable(pending);

    // A membership that was revoked or blocked closes its live peer at once.
    final lost = [
      for (final deviceId in _peers.keys)
        if (!_activeMembers.containsKey(deviceId)) deviceId,
    ];
    for (final deviceId in lost) {
      final peer = _peers.remove(deviceId);
      if (peer != null) await peer.close();
    }

    await _syncPairedDevices();

    final changed =
        !_sameIds(previousActive, _activeMembers.keys) ||
        !_sameIds(previousPending, pending.map((row) => row.deviceId));
    if (changed) _emitChanges();
    return changed;
  }

  /// Keeps a `ConnectPairedDevice(viaRelay: true)` row per active phone.
  ///
  /// Existing LAN tokens are preserved: a phone that paired both ways keeps its
  /// local credential. Only the relay marker (and a changed display name) is
  /// written, and only when something actually changed.
  Future<void> _syncPairedDevices() async {
    final store = _store;
    if (store == null) return;
    try {
      final devices = await store.loadPairedDevices();
      if (_stopped) return;
      final next = List<ConnectPairedDevice>.of(devices);
      var changed = false;

      for (final member in _activeMembers.values) {
        final memberName = member.displayName.isNotEmpty
            ? member.displayName
            : member.email;
        final index = next.indexWhere(
          (device) => device.deviceId == member.deviceId,
        );
        if (index < 0) {
          next.add(
            ConnectPairedDevice(
              deviceId: member.deviceId,
              deviceName: memberName.isEmpty ? 'Phone' : memberName,
              token: '',
              pairedAt: _clock(),
              viaRelay: true,
            ),
          );
          changed = true;
          continue;
        }

        final existing = next[index];
        final updated = existing.copyWith(
          deviceName: memberName.isEmpty ? existing.deviceName : memberName,
          viaRelay: true,
        );
        if (updated != existing) {
          next[index] = updated;
          changed = true;
        }
      }

      if (changed) await store.savePairedDevices(next);
    } catch (_) {
      // Device-list persistence is a convenience; the next poll retries.
    }
  }

  void _onFrame(Map<String, dynamic> payload) {
    if (_stopped) return;
    final from = payload['from'];
    if (from is! String || from.isEmpty || from == _deviceId) return;
    final raw = payload['frame'];
    if (raw is! Map) return;

    final frame = Map<String, dynamic>.from(raw);
    // Strict per-device ordering: a hello must reach the controller before a
    // command sent immediately after it.
    final previous = _delivery[from] ?? Future<void>.value();
    final next = previous
        .then((_) => _deliver(from, frame))
        .catchError((Object _) {});
    _delivery[from] = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_delivery[from], next)) _delivery.remove(from);
      }),
    );
  }

  Future<void> _deliver(String deviceId, Map<String, dynamic> frame) async {
    if (_stopped || _channel == null) return;

    var member = _activeMembers[deviceId];
    if (member == null) {
      // An approval may have landed between polls; check once before dropping.
      await _refreshMembers();
      member = _activeMembers[deviceId];
    }
    if (member == null || !member.isActive) return;

    var peer = _peers[deviceId];
    if (peer == null) {
      final name = member.displayName.isNotEmpty
          ? member.displayName
          : (member.email.isNotEmpty ? member.email : 'Phone');
      peer = _RelayHostPeer(
        id: 'relay:$deviceId',
        label: 'Relay · $name',
        member: member,
        sendFrame: _sendFrame,
      );
      _peers[deviceId] = peer;
      if (!_peersController.isClosed) {
        _peersController.add(peer);
        // `peers` is an async broadcast stream: the controller subscribes to
        // the new peer from a listener microtask. Yield once before delivering
        // the first frame, or a hello that arrived with the peer is lost.
        await Future<void>.value();
      }
    }
    peer.deliver(frame);
  }

  void _sendFrame(String target, Map<String, dynamic> frame) {
    final topic = _topic;
    final from = _deviceId;
    if (topic == null || from == null) return;
    unawaited(_broadcast(topic, from, target, frame));
  }

  @override
  Future<void> refreshPairingToken() async {
    try {
      await _mintPairingToken();
    } on ConnectRelayException catch (error) {
      if (!_stopped) {
        _error = error.message;
        _emitChanges();
      }
      rethrow;
    } catch (error) {
      if (!_stopped) {
        _error = _startMessage(error);
        _emitChanges();
      }
      rethrow;
    }
  }

  Future<String?> _mintPairingToken() async {
    final channel = _channel;
    if (channel == null || _stopped) return null;
    final token = await _relay.createPairingToken(channel);
    if (_stopped || channel != _channel) return null;
    _pairingToken = token;
    _error = null;
    _emitChanges();
    return token;
  }

  Future<void> _refreshTokenBestEffort() async {
    try {
      await _mintPairingToken();
    } on ConnectRelayException catch (error) {
      if (!_stopped) {
        _error = error.message;
        _emitChanges();
      }
    } catch (error) {
      if (!_stopped) {
        _error = _startMessage(error);
        _emitChanges();
      }
    }
  }

  @override
  Future<void> approveMember(String deviceId) async {
    final channel = _channel;
    if (channel == null) return;
    await _relay.approveMember(channel, deviceId);
    await _refreshMembers();
    // The QR the PC shows now belongs to a phone that already joined; mint a
    // fresh one so the old link cannot enrol a second device.
    await _refreshTokenBestEffort();
    _emitChanges();
  }

  @override
  Future<void> denyMember(String deviceId) async {
    final channel = _channel;
    if (channel == null) return;
    await _relay.denyMember(channel, deviceId);
    await _refreshMembers();
    _emitChanges();
  }

  @override
  Future<void> kick(String deviceId) async {
    final topic = _topic;
    final from = _deviceId;
    if (topic != null && from != null) {
      await _broadcastKick(topic, from, deviceId);
    }
    final peer = _peers.remove(deviceId);
    if (peer != null) await peer.close();
    _emitChanges();
  }

  @override
  Future<void> removeMember(String deviceId) async {
    final channel = _channel;
    if (channel != null) {
      await _relay.removeMember(channel, deviceId);
    }
    await kick(deviceId);
    _activeMembers.remove(deviceId);
    await _refreshMembers();
    // The controller owns removal of the local paired-device row.
    _emitChanges();
  }

  /// The composite owns relay recreation after sign-in/out; a standalone relay
  /// transport has no factory and a stopped transport is not restartable.
  @override
  Future<void> restartRelay() async {}

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _starting = false;
    _memberTimer?.cancel();
    _memberTimer = null;
    await _removeTopic();

    final peers = _peers.values.toList(growable: false);
    _peers.clear();
    await Future.wait(peers.map((peer) => peer.close()));
    _delivery.clear();
    _activeMembers.clear();
    _pending = const <ConnectRelayMember>[];
    _channel = null;
    _pairingToken = null;
    _error = null;
    _client = null;

    if (!_peersController.isClosed) await _peersController.close();
    if (!_changes.isClosed) await _changes.close();
  }

  Future<void> _removeTopic() async {
    final topic = _topic;
    _topic = null;
    final client = _client;
    _client = null;
    if (topic == null || client == null) return;
    try {
      await client.removeChannel(topic).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Already gone.
    }
  }

  void _emitChanges() {
    if (!_changes.isClosed) _changes.add(null);
  }

  static String _startMessage(Object error) {
    if (error is TimeoutException) {
      return 'Remote access timed out. LAN control still works.';
    }
    if (error is ConnectRelayException) {
      return 'Remote access unavailable: ${error.message}';
    }
    return 'Remote access unavailable. LAN control still works.';
  }
}

/// One relay phone, exposed to the host controller as a normal peer.
///
/// It is always a [ConnectTrustedPeer]: an active membership row is the proof
/// that the database gave this device, so the LAN token handshake is skipped.
class _RelayHostPeer implements ConnectPeer, ConnectTrustedPeer {
  _RelayHostPeer({
    required this.id,
    required this.label,
    required ConnectRelayMember member,
    required void Function(String target, Map<String, dynamic> frame) sendFrame,
  }) : _member = member,
       _sendFrame = sendFrame;

  @override
  final String id;

  @override
  final String label;

  final ConnectRelayMember _member;
  final void Function(String target, Map<String, dynamic> frame) _sendFrame;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  bool _closed = false;

  @override
  String get trustedDeviceId => _member.deviceId;

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  void send(Map<String, dynamic> message) {
    if (_closed) return;
    _sendFrame(_member.deviceId, message);
  }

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

/// Runs the LAN listener and the account relay side by side.
///
/// LAN is mandatory: its bind error is the host's error. The relay is
/// best-effort and starts in the background, so the host UI and local control
/// never wait on the network or an account sign-in.
class CompositeConnectHostTransport
    implements
        ConnectHostTransport,
        ConnectRelayHostInfo,
        ConnectMediaHostTransport {
  CompositeConnectHostTransport({
    required ConnectHostTransport lan,
    required ConnectHostTransport Function() createRelay,
  }) : _lan = lan,
       _createRelay = createRelay;

  final ConnectHostTransport _lan;
  final ConnectHostTransport Function() _createRelay;
  final StreamController<ConnectPeer> _peers =
      StreamController<ConnectPeer>.broadcast();
  final StreamController<void> _changes = StreamController<void>.broadcast();

  ConnectHostTransport? _relay;
  StreamSubscription<ConnectPeer>? _lanSubscription;
  StreamSubscription<ConnectPeer>? _relaySubscription;
  StreamSubscription<void>? _relayChangesSubscription;
  String? _relayError;
  bool _relayStarting = false;
  bool _started = false;
  bool _stopped = false;
  int _relayGeneration = 0;

  @override
  Stream<ConnectPeer> get peers => _peers.stream;

  @override
  int get port => _lan.port;

  @override
  List<String> get addresses => _lan.addresses;

  ConnectRelayHostInfo? get _relayInfo {
    final relay = _relay;
    return relay is ConnectRelayHostInfo ? relay as ConnectRelayHostInfo : null;
  }

  @override
  ConnectRelayChannel? get relayChannel => _relayInfo?.relayChannel;

  @override
  String? get relayError => _relayError ?? _relayInfo?.relayError;

  @override
  bool get relayStarting =>
      _relayStarting || (_relayInfo?.relayStarting ?? false);

  @override
  String? get pairingToken => _relayInfo?.pairingToken;

  @override
  List<ConnectRelayMember> get pendingMembers =>
      _relayInfo?.pendingMembers ?? const <ConnectRelayMember>[];

  @override
  Stream<void> get relayChanges => _changes.stream;

  @override
  void setMediaHandler(ConnectMediaRequestHandler? handler) {
    if (_lan is ConnectMediaHostTransport) {
      (_lan as ConnectMediaHostTransport).setMediaHandler(handler);
    }
  }

  @override
  Future<void> start({int port = 8787}) async {
    if (_stopped) throw StateError('Transport already stopped.');
    if (_started) return;
    _started = true;

    // LAN first and awaited: local remote-control is the baseline.
    await _lan.start(port: port);
    if (_stopped) return;
    _lanSubscription = _lan.peers.listen(_addPeer);

    _relayStarting = true;
    _relayError = null;
    _emitChanges();
    // Never await the relay here; the UI must come up offline/fast.
    unawaited(_launchRelay());
  }

  @override
  Future<void> restartRelay() async {
    if (_stopped) return;

    final previous = _relay;
    _relay = null;
    _relayGeneration++;
    _relayError = null;
    _relayStarting = true;
    _emitChanges();

    await _relaySubscription?.cancel();
    _relaySubscription = null;
    await _relayChangesSubscription?.cancel();
    _relayChangesSubscription = null;
    if (previous != null) {
      try {
        await previous.stop();
      } catch (_) {
        // Best effort; a fresh transport follows.
      }
    }
    if (_stopped) return;
    unawaited(_launchRelay());
  }

  Future<void> _launchRelay() async {
    final generation = ++_relayGeneration;
    ConnectHostTransport relay;
    try {
      relay = _createRelay();
    } catch (error) {
      if (generation == _relayGeneration && !_stopped) {
        _relayError = _relayFailure(error);
        _relayStarting = false;
        _emitChanges();
      }
      return;
    }

    _relay = relay;
    final peerSubscription = relay.peers.listen(_addPeer);
    _relaySubscription = peerSubscription;
    final ConnectRelayHostInfo? relayInfo = relay is ConnectRelayHostInfo
        ? relay as ConnectRelayHostInfo
        : null;
    final changesSubscription = relayInfo?.relayChanges.listen((_) {
      _emitChanges();
    });
    _relayChangesSubscription = changesSubscription;

    try {
      await relay.start();
    } catch (error) {
      await _releaseRelay(
        relay,
        peerSubscription: peerSubscription,
        changesSubscription: changesSubscription,
      );
      if (generation != _relayGeneration || _stopped) return;
      _relayError = _relayFailure(error);
      _relayStarting = false;
      _emitChanges();
      return;
    }

    if (generation != _relayGeneration || _stopped) {
      // A stop or a newer restart superseded this launch. Close only the
      // resources this launch created; the shared fields may already point at
      // the newer relay.
      await _releaseRelay(
        relay,
        peerSubscription: peerSubscription,
        changesSubscription: changesSubscription,
      );
      return;
    }

    _relayStarting = false;
    _relayError = null;
    _emitChanges();
  }

  /// Stops one launch's transport and cancels its own subscriptions.
  ///
  /// Shared subscription fields are cleared only when they still point at this
  /// launch, so a superseded launch cannot detach the current relay.
  Future<void> _releaseRelay(
    ConnectHostTransport relay, {
    required StreamSubscription<ConnectPeer> peerSubscription,
    required StreamSubscription<void>? changesSubscription,
  }) async {
    if (identical(_relay, relay)) _relay = null;
    if (identical(_relaySubscription, peerSubscription)) {
      _relaySubscription = null;
    }
    if (identical(_relayChangesSubscription, changesSubscription)) {
      _relayChangesSubscription = null;
    }
    try {
      await peerSubscription.cancel();
    } catch (_) {
      // Already detached.
    }
    try {
      await changesSubscription?.cancel();
    } catch (_) {
      // Already detached.
    }
    try {
      await relay.stop();
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<void> refreshPairingToken() async {
    await _relayInfo?.refreshPairingToken();
  }

  @override
  Future<void> approveMember(String deviceId) async {
    await _relayInfo?.approveMember(deviceId);
  }

  @override
  Future<void> denyMember(String deviceId) async {
    await _relayInfo?.denyMember(deviceId);
  }

  @override
  Future<void> kick(String deviceId) async {
    await _relayInfo?.kick(deviceId);
  }

  @override
  Future<void> removeMember(String deviceId) async {
    await _relayInfo?.removeMember(deviceId);
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _relayGeneration++;
    _relayStarting = false;

    await _lanSubscription?.cancel();
    _lanSubscription = null;
    await _relaySubscription?.cancel();
    _relaySubscription = null;
    await _relayChangesSubscription?.cancel();
    _relayChangesSubscription = null;

    final relay = _relay;
    _relay = null;
    await _lan.stop();
    if (relay != null) {
      try {
        await relay.stop();
      } catch (_) {
        // Best effort.
      }
    }

    if (!_peers.isClosed) await _peers.close();
    if (!_changes.isClosed) await _changes.close();
  }

  void _addPeer(ConnectPeer peer) {
    if (_stopped || _peers.isClosed) return;
    _peers.add(peer);
  }

  void _emitChanges() {
    if (!_changes.isClosed) _changes.add(null);
  }

  static String _relayFailure(Object error) {
    if (error is TimeoutException) {
      return 'Remote access timed out. LAN control still works.';
    }
    if (error is ConnectRelayException) {
      return 'Remote access unavailable: ${error.message}';
    }
    return 'Remote access unavailable. LAN control still works.';
  }
}

/// Resolves the Supabase client the concrete relay borrows from the account.
///
/// [ConnectRelayApi] intentionally exposes no Supabase types so fakes stay
/// offline. Only [ConnectRelay] can provide a Realtime channel.
Future<SupabaseClient> _relayClient(ConnectRelayApi relay) async {
  if (relay is ConnectRelay) return relay.client();
  throw const ConnectRelayException(
    'Remote Connect is not configured in this build.',
  );
}

/// Subscribes a private topic with the shared 20-second ceiling.
Future<void> _subscribeTopic(
  RealtimeChannel topic, {
  required ConnectRelayException Function(Object? error) channelError,
}) async {
  final subscribed = Completer<void>();
  topic.subscribe((status, error) {
    switch (status) {
      case RealtimeSubscribeStatus.subscribed:
        if (!subscribed.isCompleted) subscribed.complete();
        break;
      case RealtimeSubscribeStatus.channelError:
        if (!subscribed.isCompleted) {
          subscribed.completeError(channelError(error));
        }
        break;
      case RealtimeSubscribeStatus.timedOut:
        if (!subscribed.isCompleted) {
          subscribed.completeError(
            const ConnectRelayException(
              'The relay did not answer in time. Check the internet '
              'connection and try again.',
            ),
          );
        }
        break;
      case RealtimeSubscribeStatus.closed:
        if (!subscribed.isCompleted) {
          subscribed.completeError(
            const ConnectRelayException(
              'The relay connection closed before it was ready.',
            ),
          );
        }
        break;
    }
  });

  await subscribed.future.timeout(
    _relaySubscribeTimeout,
    onTimeout: () => throw const ConnectRelayException(
      'The relay did not answer in time. Check the internet connection.',
    ),
  );
}

/// Shared frame broadcast helper: never let a socket error escape into a UI
/// path.
Future<void> _broadcast(
  RealtimeChannel topic,
  String from,
  String? to,
  Map<String, dynamic> frame,
) async {
  try {
    await topic.sendBroadcastMessage(
      event: connectRelayFrameEvent,
      payload: {'from': from, 'to': ?to, 'frame': frame},
    );
  } catch (_) {
    // Lost connection, timeout or channel not joined: the next frame or the
    // host's state tick will surface the failure.
  }
}

/// Kick broadcast helper. A missed kick is harmless: the membership delete is
/// what really ends the phone's access.
Future<void> _broadcastKick(
  RealtimeChannel topic,
  String from,
  String to,
) async {
  try {
    await topic.sendBroadcastMessage(
      event: connectRelayKickEvent,
      payload: {'from': from, 'to': to},
    );
  } catch (_) {
    // Best effort.
  }
}

bool _sameIds(Iterable<String> a, Iterable<String> b) {
  final left = a.toSet();
  final right = b.toSet();
  if (left.length != right.length) return false;
  return left.containsAll(right);
}
