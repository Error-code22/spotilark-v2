import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/data/fake_connect_transport.dart';
import 'package:spotilark/features/connect/data/lan_connect_transport.dart';

void main() {
  group('FakeConnectNetwork', () {
    /// Registers a listener that captures the next peer emitted by [host].
    /// The caller must invoke [FakeConnectNetwork.connect] before awaiting the
    /// returned future, because broadcast delivery is scheduled as a microtask.
    Future<FakeConnectPeer> peerOf(FakeConnectHostTransport host) {
      final completer = Completer<FakeConnectPeer>();
      host.peers.listen((p) {
        if (p is FakeConnectPeer && !completer.isCompleted) {
          completer.complete(p);
        }
      });
      return completer.future;
    }

    test('round-trips messages both directions', () async {
      final network = FakeConnectNetwork();
      final host = network.createHost();
      await host.start();
      final client = network.createClient();
      await client.connect('192.168.1.10', host.port);

      final peerFuture = peerOf(host);
      network.connect(client, host);
      final peer = await peerFuture;

      // Client -> host peer.
      final hostReceived = Completer<Map<String, dynamic>>();
      peer.messages.listen((m) {
        if (!hostReceived.isCompleted) hostReceived.complete(m);
      });
      client.send({'type': 'hello', 'to': 'host'});
      expect(await hostReceived.future, {'type': 'hello', 'to': 'host'});

      // Host peer -> client.
      final clientReceived = Completer<Map<String, dynamic>>();
      client.messages.listen((m) {
        if (!clientReceived.isCompleted) clientReceived.complete(m);
      });
      peer.send({'type': 'welcome', 'to': 'client'});
      expect(await clientReceived.future, {'type': 'welcome', 'to': 'client'});
    });

    test('closing client emits host peer close exactly once', () async {
      final network = FakeConnectNetwork();
      final host = network.createHost();
      await host.start();
      final client = network.createClient();
      await client.connect('192.168.1.10', host.port);

      final peerFuture = peerOf(host);
      network.connect(client, host);
      final peer = await peerFuture;

      final closed = Completer<void>();
      int closeCount = 0;
      peer.closed.listen((_) {
        closeCount++;
        if (!closed.isCompleted) closed.complete();
      });

      await client.close();
      await closed.future;
      expect(closeCount, 1);
    });

    test('closing host peer emits client closed exactly once', () async {
      final network = FakeConnectNetwork();
      final host = network.createHost();
      await host.start();
      final client = network.createClient();
      await client.connect('192.168.1.10', host.port);

      final peerFuture = peerOf(host);
      network.connect(client, host);
      final peer = await peerFuture;

      final closed = Completer<void>();
      int closeCount = 0;
      client.closed.listen((_) {
        closeCount++;
        if (!closed.isCompleted) closed.complete();
      });

      await peer.close();
      await closed.future;
      expect(closeCount, 1);
    });

    test('host stop closes client', () async {
      final network = FakeConnectNetwork();
      final host = network.createHost();
      await host.start();
      final client = network.createClient();
      await client.connect('192.168.1.10', host.port);

      final peerFuture = peerOf(host);
      network.connect(client, host);
      await peerFuture;

      final closed = Completer<void>();
      client.closed.listen((_) {
        if (!closed.isCompleted) closed.complete();
      });

      await host.stop();
      await closed.future;
    });

    test('network.connect before client.connect still links', () async {
      final network = FakeConnectNetwork();
      final host = network.createHost();
      await host.start();
      final client = network.createClient();

      final peerFuture = peerOf(host);
      network.connect(client, host);
      final peer = await peerFuture;
      await client.connect('192.168.1.10', host.port);

      final received = Completer<Map<String, dynamic>>();
      peer.messages.listen((m) {
        if (!received.isCompleted) received.complete(m);
      });
      client.send({'late': 'link'});
      expect(await received.future, {'late': 'link'});
    });

    test('host addresses and port', () async {
      final network = FakeConnectNetwork();
      final host = network.createHost();
      expect(host.port, 0);
      expect(host.addresses, ['192.168.1.10']);
      await host.start(port: 4321);
      expect(host.port, 4321);
      await host.stop();
      await host.stop(); // idempotent
    });
  });

  group('LanConnectHostTransport', () {
    test('binds on anyIPv4 and reports actual port including port 0', () async {
      final host = LanConnectHostTransport();
      addTearDown(() => host.stop());
      await host.start(port: 0);
      expect(host.port, greaterThan(0));
      expect(host.addresses, isNotEmpty);
    });

    test('returns 404 for non-/connect paths', () async {
      final host = LanConnectHostTransport();
      addTearDown(() => host.stop());
      await host.start(port: 0);

      final client = HttpClient();
      addTearDown(() => client.close());
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${host.port}/not-connect'),
      );
      final response = await request.close();
      expect(response.statusCode, HttpStatus.notFound);
      await response.drain();
    });

    test('returns 400 for non-upgrade /connect requests', () async {
      final host = LanConnectHostTransport();
      addTearDown(() => host.stop());
      await host.start(port: 0);

      final client = HttpClient();
      addTearDown(() => client.close());
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${host.port}/connect'),
      );
      final response = await request.close();
      expect(response.statusCode, HttpStatus.badRequest);
      await response.drain();
    });
  });

  group('LanConnect round-trip', () {
    test('exchanges a JSON map on 127.0.0.1 port 0', () async {
      final host = LanConnectHostTransport();
      addTearDown(() => host.stop());
      await host.start(port: 0);

      final client = LanConnectClientTransport();
      addTearDown(() => client.close());

      await client.connect('127.0.0.1', host.port);
      final peer = await host.peers.first;

      // Client -> host.
      final hostReceived = Completer<Map<String, dynamic>>();
      peer.messages.listen((m) {
        if (!hostReceived.isCompleted) hostReceived.complete(m);
      });
      client.send({'v': 1, 'type': 'hello'});
      expect(await hostReceived.future, {'v': 1, 'type': 'hello'});

      // Host -> client.
      final clientReceived = Completer<Map<String, dynamic>>();
      client.messages.listen((m) {
        if (!clientReceived.isCompleted) clientReceived.complete(m);
      });
      peer.send({'v': 1, 'type': 'welcome'});
      expect(await clientReceived.future, {'v': 1, 'type': 'welcome'});
    });
  });
}
