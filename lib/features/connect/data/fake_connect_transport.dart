/// Fake Connect network and transports for tests, pure Dart (no dart:io).
///
/// `FakeConnectNetwork` owns the links. `network.connect(client, host)` performs
/// the linking: it sets connected state, emits a `FakeConnectPeer` on the
/// host's `peers` stream, and wires messages both ways. Client `connect(host,
/// port)` remembers host/port but does not link by itself; tests call
/// `network.connect`. If `network.connect` ran first, the link is already active
/// when `connect` is later called.
library;

import 'dart:async';

import 'connect_transport.dart';
import '../domain/connect_protocol.dart';

/// One end of a fake link. `send` delivers to the counterpart; `deliver` is
/// what the counterpart calls to push an incoming message to this end.
class _LinkEnd {
  _LinkEnd();

  void Function(Map<String, dynamic>)? _deliver;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _closed = StreamController<void>.broadcast();
  bool _closedFlag = false;

  /// Incoming messages kept for post-hoc assertions (broadcast streams do not
  /// replay to a listener attached after the frame arrived).
  final List<Map<String, dynamic>> received = <Map<String, dynamic>>[];

  Stream<Map<String, dynamic>> get messages => _messages.stream;
  Stream<void> get closed => _closed.stream;

  /// An incoming message from the counterpart.
  void deliver(Map<String, dynamic> message) {
    if (_closedFlag) return;
    received.add(message);
    _messages.add(message);
  }

  /// Send to the counterpart.
  void send(Map<String, dynamic> message) {
    if (_closedFlag) return;
    _deliver?.call(message);
  }

  Future<void> close() async {
    if (_closedFlag) return;
    _closedFlag = true;
    await _messages.close();
    _closed.add(null);
    await _closed.close();
  }
}

/// Fake WebSocket peer exposed on the host side.
class FakeConnectPeer implements ConnectPeer {
  FakeConnectPeer._(this.id, this.label, this._end);

  @override
  final String id;
  @override
  final String label;
  final _LinkEnd _end;

  /// Test hook: emits once when this peer closes or the remote closes.
  Stream<void> get closed => _end.closed;

  @override
  Stream<Map<String, dynamic>> get messages => _end.messages;

  @override
  void send(Map<String, dynamic> message) => _end.send(message);

  @override
  Future<void> close() => _end.close();
}

/// Links one client to one host in memory.
class _Link {
  _Link(this.clientEnd, this.hostEnd) {
    // client.send -> hostEnd.deliver (host peer's incoming); hostPeer.send ->
    // clientEnd.deliver (client's incoming).
    clientEnd._deliver = hostEnd.deliver;
    hostEnd._deliver = clientEnd.deliver;
    // Close propagation exactly once, both ways.
    clientEnd.closed.listen((_) => hostEnd.close());
    hostEnd.closed.listen((_) => clientEnd.close());
  }

  final _LinkEnd clientEnd;
  final _LinkEnd hostEnd;
}

/// Fake network owning all links.
class FakeConnectNetwork {
  FakeConnectNetwork();

  final List<FakeConnectHostTransport> _hosts = <FakeConnectHostTransport>[];
  int _peerSeq = 0;

  /// Creates a host transport registered with this network.
  FakeConnectHostTransport createHost() {
    final host = FakeConnectHostTransport._();
    _hosts.add(host);
    return host;
  }

  /// Creates a client transport registered with this network.
  FakeConnectClientTransport createClient() {
    return FakeConnectClientTransport._();
  }

  /// Links [client] to [host]. Performs the full fake handshake: sets connected
  /// state, emits a `FakeConnectPeer` on `host.peers`, and wires messages both
  /// ways. Safe to call before `client.connect`; the link is remembered and the
  /// client is marked connected when `connect` is later called.
  void connect(
    FakeConnectClientTransport client,
    FakeConnectHostTransport host,
  ) {
    final hostEnd = _LinkEnd();
    _Link(client._end, hostEnd);
    client._connected = true;
    final peer = FakeConnectPeer._(
      'peer-${++_peerSeq}',
      'fake-client',
      hostEnd,
    );
    host._addPeer(peer);
  }
}

/// Fake host transport.
class FakeConnectHostTransport
    implements ConnectHostTransport, ConnectMediaHostTransport {
  FakeConnectHostTransport._();

  final StreamController<ConnectPeer> _peersController =
      StreamController<ConnectPeer>.broadcast();
  final Set<FakeConnectPeer> _peers = <FakeConnectPeer>{};
  int _port = 0;
  bool _stopped = false;

  ConnectMediaRequestHandler? _mediaHandler;

  @override
  Stream<ConnectPeer> get peers => _peersController.stream;

  @override
  int get port => _port;

  @override
  List<String> get addresses => const <String>['192.168.1.10'];

  @override
  Future<void> start({int port = 8787}) async {
    if (_stopped) throw StateError('Transport already stopped.');
    _port = port;
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    final peers = _peers.toList(growable: false);
    _peers.clear();
    await Future.wait(peers.map((peer) => peer.close()));
    await _peersController.close();
  }

  @override
  void setMediaHandler(ConnectMediaRequestHandler? handler) {
    _mediaHandler = handler;
  }

  /// Test hook to access the currently set media handler.
  ConnectMediaRequestHandler? get mediaHandler => _mediaHandler;

  void _addPeer(FakeConnectPeer peer) {
    if (_stopped) return;
    _peers.add(peer);
    _peersController.add(peer);
  }
}

/// Fake client transport.
class FakeConnectClientTransport implements ConnectClientTransport {
  FakeConnectClientTransport._();

  final _LinkEnd _end = _LinkEnd();
  String? _host;
  int? _port;
  bool _connected = false;
  bool _closed = false;

  /// Sent messages, for test assertions.
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];

  /// Last target passed to [connect], remembered for test assertions.
  String? get host => _host;

  /// Last port passed to [connect], remembered for test assertions.
  int? get port => _port;

  @override
  Stream<Map<String, dynamic>> get messages => _end.messages;

  @override
  Stream<void> get closed => _end.closed;

  @override
  Future<void> connect(String host, int port) async {
    _host = host;
    _port = port;
    // If the network already linked us, mark connected now.
    if (_end._deliver != null) _connected = true;
  }

  @override
  void send(Map<String, dynamic> message) {
    if (_closed || !_connected) return;
    sent.add(message);
    _end.send(message);
  }

  @override
  Future<void> close() => _close();

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    _connected = false;
    await _end.close();
  }

  /// Returns all sent messages of type [T].
  List<T> messagesOfType<T extends ConnectMessage>() {
    return sent
        .map(ConnectMessage.decode)
        .whereType<T>()
        .toList(growable: false);
  }

  /// Returns all received messages of type [T], including frames that arrived
  /// before the test attached a listener.
  List<T> receivedOfType<T extends ConnectMessage>() {
    return _end.received
        .map(ConnectMessage.decode)
        .whereType<T>()
        .toList(growable: false);
  }
}
