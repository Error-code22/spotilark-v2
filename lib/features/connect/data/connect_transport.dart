/// Transport seams for Connect.
///
/// Transports only move decoded JSON maps. Pairing, version checks and command
/// validation live in the domain layer, which is what makes the fakes below
/// usable for service tests without opening a socket.
library;

/// One client connected to a host.
abstract interface class ConnectPeer {
  /// Stable for the lifetime of this connection.
  String get id;

  /// Human-readable remote address, for logs and the host UI.
  String get label;

  /// Frames from the client. Errors mean the socket failed; `done` means the
  /// peer disconnected.
  Stream<Map<String, dynamic>> get messages;

  void send(Map<String, dynamic> message);

  Future<void> close();
}

/// Desktop-side WebSocket listener.
abstract interface class ConnectHostTransport {
  /// Peers that completed the WebSocket upgrade.
  Stream<ConnectPeer> get peers;

  /// Actual bound port, or 0 before [start].
  int get port;

  /// LAN IPv4 addresses the phone can type in. Usually excludes loopback.
  List<String> get addresses;

  /// Binds on all IPv4 interfaces. Throws on port-in-use/permission errors.
  Future<void> start({int port = 8787});

  /// Closes every peer and the listener. A stopped transport is not restartable;
  /// create a new instance instead.
  Future<void> stop();
}

/// Phone-side WebSocket connection.
abstract interface class ConnectClientTransport {
  Stream<Map<String, dynamic>> get messages;
  Stream<void> get closed;

  Future<void> connect(String host, int port);
  void send(Map<String, dynamic> message);
  Future<void> close();
}

typedef ConnectHostTransportFactory = ConnectHostTransport Function();
typedef ConnectClientTransportFactory = ConnectClientTransport Function();
