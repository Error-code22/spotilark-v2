/// LAN room discovery over UDP port 8788.
///
/// Host mode: advertises the open live room by answering `SPOTILARK_ROOM?*`
/// wildcard probes and `SPOTILARK_ROOM?<CODE>` specific probes.
/// Client mode: broadcasts `SPOTILARK_ROOM?*` probes and collects responses.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/connect_host_controller.dart';

/// A room discovered on the LAN.
class RoomDiscoveryRoom {
  const RoomDiscoveryRoom({
    required this.code,
    required this.hostName,
    required this.ip,
    required this.port,
    this.nowPlaying,
    this.onlineRoomId,
    required this.lastSeen,
  });

  final String code;
  final String hostName;
  final String ip;
  final int port;
  final String? nowPlaying;

  /// The host's Supabase online-room id, when the host is also hosting a
  /// relay room. Lets a guest on the same Wi-Fi match the "Live now" entry
  /// to this LAN room and prefer LAN (local files keep working).
  final String? onlineRoomId;
  final DateTime lastSeen;

  RoomDiscoveryRoom copyWith({
    String? code,
    String? hostName,
    String? ip,
    int? port,
    String? nowPlaying,
    String? onlineRoomId,
    DateTime? lastSeen,
  }) {
    return RoomDiscoveryRoom(
      code: code ?? this.code,
      hostName: hostName ?? this.hostName,
      ip: ip ?? this.ip,
      port: port ?? this.port,
      nowPlaying: nowPlaying ?? this.nowPlaying,
      onlineRoomId: onlineRoomId ?? this.onlineRoomId,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoomDiscoveryRoom && code == other.code;

  @override
  int get hashCode => code.hashCode;
}

/// Listener for client discovery events.
abstract class RoomDiscoveryListener {
  void onRoomDiscovered(RoomDiscoveryRoom room);
  void onRoomExpired(String code);
  void onDiscoveryStarted();
  void onDiscoveryStopped();
}

/// Options for client discovery.
class RoomDiscoveryOptions {
  const RoomDiscoveryOptions({
    this.broadcastAddress = '255.255.255.255',
    this.probeInterval = const Duration(seconds: 2),
    this.discoveryTimeout = const Duration(seconds: 10),
  });

  final String broadcastAddress;
  final Duration probeInterval;
  final Duration discoveryTimeout;
}

/// A single discovered room (internal, before conversion to [RoomDiscoveryRoom]).
class _DiscoveredRoom {
  _DiscoveredRoom({
    required this.code,
    required this.ip,
    required this.port,
    required this.hostName,
    this.nowPlaying,
    required this.lastSeen,
  });

  final String code;
  final String ip;
  final int port;
  final String hostName;
  final String? nowPlaying;
  final DateTime lastSeen;

  _DiscoveredRoom copyWith({DateTime? lastSeen}) {
    return _DiscoveredRoom(
      code: code,
      ip: ip,
      port: port,
      hostName: hostName,
      nowPlaying: nowPlaying,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}

/// LAN room discovery service on UDP port 8788.
///
/// Construct via [startHost] or [startClient]. One socket per instance; call
/// [stop] when done.
class RoomDiscovery {
  RoomDiscovery._({required this.role, this.options});

  /// 'host' or 'client'.
  final String role;
  final RoomDiscoveryOptions? options;

  RawDatagramSocket? _socket;
  LiveRoomInfo? _hostRoom;
  String? _hostNowPlaying;
  final Map<String, _DiscoveredRoom> _discoveredRooms = {};

  StreamSubscription? _receiveSubscription;
  Timer? _expireTimer;
  Timer? _probeTimer;

  void Function(RoomDiscoveryRoom)? onRoomDiscovered;
  void Function(String)? onRoomExpired;
  void Function()? onDiscoveryStarted;
  void Function()? onDiscoveryStopped;

  /// Discovered rooms (client mode), most recently seen first.
  List<RoomDiscoveryRoom> get rooms =>
      _discoveredRooms.values
          .map((d) => RoomDiscoveryRoom(
                code: d.code,
                hostName: d.hostName,
                ip: d.ip,
                port: d.port,
                nowPlaying: d.nowPlaying,
                lastSeen: d.lastSeen,
              ))
          .toList(growable: false)
        ..sort((a, b) => a.lastSeen.compareTo(b.lastSeen));

  // ─── HOST MODE ──────────────────────────────────────────────────────────

  /// Start host mode: advertise [room] on UDP 8788, answering probes.
  static Future<RoomDiscovery> startHost({
    required LiveRoomInfo room,
    String? nowPlaying,
  }) async {
    final discovery = RoomDiscovery._(role: 'host');
    discovery._hostRoom = room;
    discovery._hostNowPlaying = nowPlaying;

    final port = 8788;
    discovery._socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    discovery._socket!.broadcastEnabled = true;

    discovery._sendHostResponse();

    final hostSocket = discovery._socket!;
    discovery._receiveSubscription = hostSocket.listen(
      (RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        while (true) {
          final datagram = hostSocket.receive();
          if (datagram == null) break;
          final data = utf8.decode(datagram.data);
          discovery._handleProbe(data, datagram.address, datagram.port);
        }
      },
    );

    return discovery;
  }

  void _sendHostResponse() {
    if (_hostRoom == null || _socket == null) return;

    final nowPlaying = _hostNowPlaying ?? 'Now playing';

    final payload = _hostRoomResponsePayload(
      code: _hostRoom!.code,
      ip: _socket!.address.address,
      port: _hostRoom!.port ?? 8787,
      hostName: _hostRoom!.hostName ?? '',
      nowPlaying: nowPlaying,
    );

    final message = 'SPOTILARK_ROOM!$payload';
    final encoded = utf8.encode(message);
    // Respond to the broadcast address so clients on the LAN can hear us.
    _socket!.send(
      encoded,
      InternetAddress('255.255.255.255'),
      8788,
    );
  }

  String _hostRoomResponsePayload({
    required String code,
    required String ip,
    required int port,
    required String hostName,
    String? nowPlaying,
  }) {
    final parts = <String>[];
    parts.add(code);
    parts.add(ip);
    parts.add(port.toString());
    parts.add(hostName);
    parts.add(nowPlaying ?? '');
    return parts.join(':');
  }

  void _handleProbe(String data, InternetAddress sender, int senderPort) {
    if (_hostRoom == null) return;

    if (data.startsWith('SPOTILARK_ROOM?*')) {
      _sendWildcardResponse(sender);
    } else if (data.startsWith('SPOTILARK_ROOM?')) {
      final code = data.substring('SPOTILARK_ROOM?'.length).trim();
      if (code.toUpperCase() == _hostRoom!.code.toUpperCase()) {
        _sendSpecificResponse(sender);
      }
    }
  }

  void _sendWildcardResponse(InternetAddress sender) {
    _sendResponseTo(sender);
  }

  void _sendSpecificResponse(InternetAddress sender) {
    _sendResponseTo(sender);
  }

  void _sendResponseTo(InternetAddress sender) {
    if (_hostRoom == null || _socket == null) return;

    final nowPlaying = _hostNowPlaying ?? 'Now playing';
    final payload = _hostRoomResponsePayload(
      code: _hostRoom!.code,
      ip: _socket!.address.address,
      port: _hostRoom!.port ?? 8787,
      hostName: _hostRoom!.hostName ?? '',
      nowPlaying: nowPlaying,
    );

    final response = 'SPOTILARK_ROOM!$payload';
    final encoded = utf8.encode(response);
    _socket!.send(encoded, sender, 8788);
  }

  // ─── CLIENT MODE ────────────────────────────────────────────────────────

  /// Start client mode: broadcast probes and collect responses.
  /// Fires [listener] callbacks as rooms are discovered.
  static Future<RoomDiscovery> startClient({
    RoomDiscoveryListener? listener,
    RoomDiscoveryOptions? options,
  }) async {
    final discovery = RoomDiscovery._(
      role: 'client',
      options: options ?? const RoomDiscoveryOptions(),
    );

    final opts = discovery.options!;
    discovery._socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0, // let the OS pick an ephemeral port
      reuseAddress: true,
    );
    discovery._socket!.broadcastEnabled = true;

    final clientSocket = discovery._socket!;
    discovery._receiveSubscription = clientSocket.listen(
      (RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        while (true) {
          final datagram = clientSocket.receive();
          if (datagram == null) break;
          final data = utf8.decode(datagram.data);
          discovery._handleResponse(data, datagram.address, datagram.port);
        }
      },
    );

    discovery._probeTimer = Timer.periodic(opts.probeInterval, (_) {
      discovery._sendProbe(opts);
    });

    discovery._expireTimer = Timer(opts.discoveryTimeout, () {
      discovery._discoveredRooms.clear();
      discovery.onRoomExpired?.call('');
      listener?.onRoomExpired('');
    });

    discovery._sendProbe(opts);
    discovery.onDiscoveryStarted?.call();
    listener?.onDiscoveryStarted();

    return discovery;
  }

  void _sendProbe(RoomDiscoveryOptions opts) {
    _socket?.send(
      utf8.encode('SPOTILARK_ROOM?*'),
      InternetAddress(opts.broadcastAddress),
      8788,
    );
  }

  void _handleResponse(String data, InternetAddress sender, int senderPort) {
    if (!data.startsWith('SPOTILARK_ROOM!')) return;

    final payload = data.substring('SPOTILARK_ROOM!'.length);
    final parts = payload.split(':');
    if (parts.length < 5) return;

    final code = parts[0].trim();
    final ip = parts[1].trim();
    final port = int.tryParse(parts[2].trim());
    final hostName = parts[3].trim();
    final nowPlaying = parts.length > 4 ? parts[4].trim() : null;

    if (code.isEmpty || ip.isEmpty || port == null) return;

    final now = DateTime.now();
    final existing = _discoveredRooms[code];

    final room = RoomDiscoveryRoom(
      code: code,
      hostName: hostName,
      ip: ip,
      port: port,
      nowPlaying: nowPlaying,
      lastSeen: now,
    );

    if (existing == null ||
        existing.ip != ip ||
        existing.port != port ||
        existing.hostName != hostName) {
      _discoveredRooms[code] = _DiscoveredRoom(
        code: code,
        ip: ip,
        port: port,
        hostName: hostName,
        nowPlaying: nowPlaying,
        lastSeen: now,
      );
      onRoomDiscovered?.call(room);
    } else {
      _discoveredRooms[code] = existing.copyWith(lastSeen: now);
    }
  }

  /// Parse a manual `code@ip:port` address into {code, ip, port}.
  static Map<String, dynamic>? parseRoomAddress(String address) {
    final atIndex = address.indexOf('@');
    if (atIndex < 0) return null;

    final code = address.substring(0, atIndex).trim();
    final rest = address.substring(atIndex + 1);
    final colonIndex = rest.indexOf(':');
    if (colonIndex < 0) return null;

    final ip = rest.substring(0, colonIndex);
    final portStr = rest.substring(colonIndex + 1);
    final port = int.tryParse(portStr);
    if (port == null) return null;

    return {
      'code': code,
      'ip': ip,
      'port': port,
    };
  }

  /// Stop discovery and close the socket.
  Future<void> stop() async {
    _expireTimer?.cancel();
    _probeTimer?.cancel();
    _expireTimer = null;
    _probeTimer = null;

    _receiveSubscription?.cancel();
    _receiveSubscription = null;

    if (_socket != null) {
      _socket!.close();
      _socket = null;
    }
  }
}
