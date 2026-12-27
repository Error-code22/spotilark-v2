import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/data/ws_room_discovery.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

/// Starts a tiny fake Spotilark host on loopback that replies to discovery
/// probes with [response] over the Connect WebSocket.
Future<HttpServer> _fakeHost(ConnectDiscoveryResponse response) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    socket.listen((data) {
      final decoded = ConnectMessage.decode(
        jsonDecode(data as String) as Map<String, dynamic>,
      );
      if (decoded is ConnectDiscoveryProbe) {
        socket.add(jsonEncode(response.toJson()));
      }
    });
  });
  return server;
}

void main() {
  test('probeWsHost reads the response before closing the socket', () async {
    final server = await _fakeHost(
      ConnectDiscoveryResponse(
        roomId: 'room-1',
        code: 'K7M2QX',
        hostName: 'Studio PC',
        port: 8787,
        onlineRoomId: '11111111-1111-1111-1111-111111111111',
      ),
    );
    addTearDown(server.close);

    final room = await probeWsHost(ip: '127.0.0.1', port: server.port);

    expect(room, isNotNull);
    expect(room!.code, 'K7M2QX');
    expect(room.hostName, 'Studio PC');
    expect(room.ip, '127.0.0.1');
    expect(room.port, 8787);
    expect(room.onlineRoomId, '11111111-1111-1111-1111-111111111111');
  });

  test('probeWsHost treats an empty code as not hosting', () async {
    final server = await _fakeHost(
      const ConnectDiscoveryResponse(
        roomId: '',
        code: '',
        hostName: '',
        port: 8787,
      ),
    );
    addTearDown(server.close);

    final room = await probeWsHost(ip: '127.0.0.1', port: server.port);
    expect(room, isNull);
  });

  test('probeWsHost returns null when nothing is listening', () async {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final closedPort = probe.port;
    await probe.close();

    final room = await probeWsHost(
      ip: '127.0.0.1',
      port: closedPort,
      timeout: const Duration(milliseconds: 300),
    );
    expect(room, isNull);
  });
}
