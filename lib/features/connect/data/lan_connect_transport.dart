/// LAN (WebSocket) implementation of the Connect transport.
///
/// Host side binds an HttpServer on all IPv4 interfaces and upgrades only
/// `GET /connect` requests to WebSocket peers. Client side dials
/// `ws://host:port/connect`. Both sides move decoded JSON maps.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'connect_transport.dart';

/// Default path the Connect WebSocket upgrade lives on.
const _connectPath = '/connect';

/// JSON codec shared by every peer on this transport.
final _json = JsonCodec();

/// One WebSocket peer on the host.
class _ConnectPeer implements ConnectPeer {
  _ConnectPeer(this._socket, this._id, this._label, this._messagesController);

  final WebSocket _socket;
  final String _id;
  final String _label;
  final StreamController<Map<String, dynamic>> _messagesController;
  bool _closed = false;

  @override
  String get id => _id;

  @override
  String get label => _label;

  @override
  Stream<Map<String, dynamic>> get messages => _messagesController.stream;

  @override
  void send(Map<String, dynamic> message) {
    if (_closed) return;
    try {
      _socket.add(_json.encode(message));
    } catch (_) {
      _close();
    }
  }

  @override
  Future<void> close() => _close();

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    await _messagesController.close();
    try {
      _socket.close();
    } catch (_) {
      // Best effort; the socket may already be gone.
    }
  }

  void _error(Object error, StackTrace? stack) {
    // Per-socket framing errors close that peer, never the app.
    _close();
  }
}

/// Desktop-side WebSocket listener.
class LanConnectHostTransport
    implements ConnectHostTransport, ConnectMediaHostTransport {
  LanConnectHostTransport()
    : _peersController = StreamController<ConnectPeer>.broadcast();

  final StreamController<ConnectPeer> _peersController;
  HttpServer? _server;
  final Set<_ConnectPeer> _peers = <_ConnectPeer>{};
  List<String>? _addresses;
  int _port = 0;
  bool _stopped = false;

  ConnectMediaRequestHandler? _mediaHandler;

  @override
  Stream<ConnectPeer> get peers => _peersController.stream;

  @override
  int get port => _port;

  @override
  List<String> get addresses => _addresses ?? <String>['127.0.0.1'];

  @override
  Future<void> start({int port = 8787}) async {
    if (_stopped) throw StateError('Transport already stopped.');
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _port = _server!.port;
    _addresses = await _enumerateAddresses();
    _server!.listen(_onRequest, onError: (_) {});
  }

  Future<List<String>> _enumerateAddresses() async {
    final found = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          found.add(address.address);
        }
      }
    } catch (_) {
      // Network interfaces are best effort.
    }
    if (found.isEmpty) found.add('127.0.0.1');
    return found.toList(growable: false);
  }

  @override
  void setMediaHandler(ConnectMediaRequestHandler? handler) {
    _mediaHandler = handler;
  }

  void _onRequest(HttpRequest request) {
    if (_stopped) {
      request.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..close();
      return;
    }
    final path = request.uri.path;
    if (path == '/media' || path.startsWith('/media/')) {
      final handler = _mediaHandler;
      if (handler == null) {
        request.response
          ..statusCode = HttpStatus.notFound
          ..close();
        return;
      }
      unawaited(
        handler(request).catchError((error) {
          try {
            request.response
              ..statusCode = HttpStatus.internalServerError
              ..close();
          } catch (_) {
            // Response already committed.
          }
        }),
      );
      return;
    }
    if (path != _connectPath) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..close();
      return;
    }
    final remoteAddress =
        request.connectionInfo?.remoteAddress.address ?? '0.0.0.0';
    final upgradeHeader = request.headers.value(HttpHeaders.upgradeHeader);
    final connectionHeader =
        request.headers.value(HttpHeaders.connectionHeader) ?? '';
    final isWebSocketUpgrade =
        upgradeHeader != null &&
        upgradeHeader.toLowerCase() == 'websocket' &&
        connectionHeader.toLowerCase().contains('upgrade');
    if (!isWebSocketUpgrade) {
      // Non-upgrade request on the connect path.
      request.response
        ..statusCode = HttpStatus.badRequest
        ..close();
      return;
    }
    final upgrade = WebSocketTransformer.upgrade(request);
    upgrade.then(
      (WebSocket socket) {
        final peer = _ConnectPeer(
          socket,
          _nextId(),
          remoteAddress,
          StreamController<Map<String, dynamic>>.broadcast(),
        );
        _peers.add(peer);
        _peersController.add(peer);
        _decodeLoop(peer);
      },
      onError: (_) {
        // Upgrade failed after the header check; respond 400 if still possible.
        try {
          request.response
            ..statusCode = HttpStatus.badRequest
            ..close();
        } catch (_) {
          // Response already committed; nothing more to do.
        }
      },
    );
  }

  String _nextId() =>
      '${DateTime.now().millisecondsSinceEpoch}-${_peers.length}';

  void _decodeLoop(_ConnectPeer peer) {
    peer._socket.listen(
      (data) {
        if (data is! String) return;
        try {
          final decoded = _json.decode(data);
          if (decoded is Map) {
            peer._messagesController.add(decoded.cast<String, dynamic>());
          }
        } catch (_) {
          // Malformed JSON frame: drop it, keep the peer alive.
        }
      },
      onDone: () => _removePeer(peer),
      onError: (error, stack) => peer._error(error, stack),
      cancelOnError: false,
    );
  }

  Future<void> _removePeer(_ConnectPeer peer) async {
    _peers.remove(peer);
    await peer.close();
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await _server?.close(force: true);
    _server = null;
    final peers = _peers.toList(growable: false);
    _peers.clear();
    await Future.wait(peers.map((peer) => peer.close()));
    await _peersController.close();
  }
}

/// Phone-side WebSocket connection.
class LanConnectClientTransport implements ConnectClientTransport {
  LanConnectClientTransport()
    : _closedController = StreamController<void>.broadcast();

  final StreamController<void> _closedController;
  WebSocket? _socket;
  final StreamController<Map<String, dynamic>> _messagesController =
      StreamController<Map<String, dynamic>>.broadcast();
  bool _closed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _messagesController.stream;

  @override
  Stream<void> get closed => _closedController.stream;

  @override
  Future<void> connect(String host, int port) async {
    if (_closed) throw StateError('Transport is closed.');
    try {
      _socket = await WebSocket.connect('ws://$host:$port$_connectPath');
      _socket!.listen(
        (data) {
          if (data is! String) return;
          try {
            final decoded = _json.decode(data);
            if (decoded is Map) {
              _messagesController.add(decoded.cast<String, dynamic>());
            }
          } catch (_) {
            // Drop malformed frames.
          }
        },
        onDone: _close,
        onError: (error, stack) => _close(),
        cancelOnError: false,
      );
    } catch (error) {
      rethrow; // connect may throw SocketException/WebSocketException.
    }
  }

  @override
  void send(Map<String, dynamic> message) {
    if (_closed || _socket == null) return; // Drop silently if not connected.
    try {
      _socket!.add(_json.encode(message));
    } catch (_) {
      _close();
    }
  }

  @override
  Future<void> close() => _close();

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    try {
      _socket?.close();
    } catch (_) {
      // Best effort.
    }
    _socket = null;
    await _messagesController.close();
    _closedController.add(null);
    await _closedController.close();
  }
}
