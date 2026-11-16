import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/connect_transport.dart';
import 'package:spotilark/features/connect/data/fake_connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_host_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_playback_bridge.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

void main() {
  group('ConnectHostController', () {
    test(
      'starts listening with a code, LAN address and empty pairings',
      () async {
        final rig = await _createHostRig();
        final state = rig.state;

        expect(state.status, ConnectHostStatus.listening);
        expect(state.port, connectDefaultPort);
        expect(state.addresses, ['192.168.1.20']);
        expect(state.pairingCode, matches(RegExp(r'^\d{6}$')));
        expect(state.pairingCodeExpiresAt, isNotNull);
        expect(state.pairedDevices, isEmpty);
      },
    );

    test('hello without a token asks for the six-digit code', () async {
      final rig = await _createHostRig();
      final peer = rig.transport.newPeer();
      await pumpEventQueue();

      peer.receive(
        const ConnectHello(
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
        ),
      );
      await pumpEventQueue();

      final required = peer.messagesOfType<ConnectPairRequired>().single;
      expect(required.reason, 'pairingRequired');
      expect(required.codeLength, connectPairingCodeLength);
      expect(required.attemptsRemaining, connectMaxPairingAttempts);
      expect(required.ttlSeconds, connectPairingCodeTtl.inSeconds);
    });

    test('an authenticated command before pairing is rejected', () async {
      final rig = await _createHostRig();
      final peer = rig.transport.newPeer();
      await pumpEventQueue();
      peer.receive(
        const ConnectHello(
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
        ),
      );
      await pumpEventQueue();

      peer.receive(const ConnectCommand(action: ConnectCommandAction.play));
      await pumpEventQueue();

      expect(rig.bridge.commands, isEmpty);
      expect(peer.messagesOfType<ConnectError>().single.code, 'authRequired');
    });

    test(
      'the right code pairs, saves the device and welcomes the phone',
      () async {
        final rig = await _createHostRig();
        final peer = await _pairPeer(rig);

        final paired = peer.messagesOfType<ConnectPaired>().single;
        expect(paired.token, isNotEmpty);
        expect(paired.hostName, 'Test PC');
        expect(peer.messagesOfType<ConnectWelcome>(), hasLength(1));
        expect(rig.state.pairedDevices, hasLength(1));
        expect(rig.state.pairedDevices.single.deviceId, 'phone-1');
        expect(rig.state.connectedPeers, hasLength(1));
        expect(rig.state.connectedPeers.single.authenticated, isTrue);
      },
    );

    test('a successful pairing burns the code it was created with', () async {
      final rig = await _createHostRig();
      final oldCode = rig.state.pairingCode!;
      await _pairPeer(rig, code: oldCode);
      expect(rig.state.pairingCode, isNot(oldCode));

      final peer = rig.transport.newPeer();
      await pumpEventQueue();
      peer.receive(
        const ConnectHello(
          deviceId: 'phone-2',
          deviceName: 'Other phone',
          deviceType: ConnectDeviceType.mobile,
        ),
      );
      await pumpEventQueue();
      peer.receive(
        ConnectPairRequest(
          code: oldCode,
          deviceId: 'phone-2',
          deviceName: 'Other phone',
          deviceType: ConnectDeviceType.mobile,
        ),
      );
      await pumpEventQueue();

      final required = peer.messagesOfType<ConnectPairRequired>().last;
      expect(required.reason, 'invalidCode');
      expect(rig.state.pairedDevices, hasLength(1));
    });

    test(
      'five wrong codes exhaust the attempt limit and rotate the code',
      () async {
        final rig = await _createHostRig();
        final peer = rig.transport.newPeer();
        await pumpEventQueue();
        peer.receive(
          const ConnectHello(
            deviceId: 'phone-1',
            deviceName: 'Pixel',
            deviceType: ConnectDeviceType.mobile,
          ),
        );
        await pumpEventQueue();

        final code = rig.state.pairingCode!;
        final wrong = code == '000000' ? '000001' : '000000';
        for (var attempt = 1; attempt <= 4; attempt++) {
          peer.receive(
            ConnectPairRequest(
              code: wrong,
              deviceId: 'phone-1',
              deviceName: 'Pixel',
              deviceType: ConnectDeviceType.mobile,
            ),
          );
          await pumpEventQueue();
          final required = peer.messagesOfType<ConnectPairRequired>().last;
          expect(required.reason, 'invalidCode');
          expect(
            required.attemptsRemaining,
            connectMaxPairingAttempts - attempt,
          );
        }

        peer.receive(
          ConnectPairRequest(
            code: wrong,
            deviceId: 'phone-1',
            deviceName: 'Pixel',
            deviceType: ConnectDeviceType.mobile,
          ),
        );
        await pumpEventQueue();

        final exhausted = peer.messagesOfType<ConnectPairRequired>().last;
        expect(exhausted.reason, 'tooManyAttempts');
        expect(exhausted.attemptsRemaining, connectMaxPairingAttempts);
        expect(rig.state.pairingCode, isNot(code));
      },
    );

    test('an expired code is rejected and replaced', () async {
      var now = DateTime(2026, 11, 16, 12);
      final rig = await _createHostRig(clock: () => now);
      final oldCode = rig.state.pairingCode!;
      now = now.add(connectPairingCodeTtl + const Duration(seconds: 1));

      final peer = rig.transport.newPeer();
      await pumpEventQueue();
      peer.receive(
        const ConnectHello(
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
        ),
      );
      await pumpEventQueue();
      peer.receive(
        ConnectPairRequest(
          code: oldCode,
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
        ),
      );
      await pumpEventQueue();

      expect(
        peer.messagesOfType<ConnectPairRequired>().last.reason,
        'codeExpired',
      );
      expect(rig.state.pairingCode, isNot(oldCode));
    });

    test('a saved token reconnects without a code', () async {
      final rig = await _createHostRig();
      final first = await _pairPeer(rig);
      final token = first.messagesOfType<ConnectPaired>().single.token;
      await first.close();
      await pumpEventQueue();

      final second = rig.transport.newPeer();
      await pumpEventQueue();
      second.receive(
        ConnectHello(
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
          token: token,
        ),
      );
      await pumpEventQueue();

      expect(second.messagesOfType<ConnectPairRequired>(), isEmpty);
      expect(second.messagesOfType<ConnectWelcome>(), hasLength(1));
      expect(rig.state.connectedPeers, hasLength(1));
    });

    test('revoking a device invalidates its token', () async {
      final rig = await _createHostRig();
      final peer = await _pairPeer(rig);
      final token = peer.messagesOfType<ConnectPaired>().single.token;

      await rig.controller.unpairDevice('phone-1');
      await pumpEventQueue();
      expect(rig.state.pairedDevices, isEmpty);

      final second = rig.transport.newPeer();
      await pumpEventQueue();
      second.receive(
        ConnectHello(
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
          token: token,
        ),
      );
      await pumpEventQueue();

      final required = second.messagesOfType<ConnectPairRequired>().single;
      expect(required.reason, 'invalidToken');
    });

    test('remote commands execute and broadcast a new state', () async {
      final rig = await _createHostRig();
      rig.bridge.current = const ConnectPlaybackSnapshot(
        durationMs: 180000,
        positionMs: 10000,
        title: 'Song',
        mediaId: 'youtube:abc',
        index: 0,
        queueLength: 1,
      );
      final peer = await _pairPeer(rig);

      peer.receive(
        const ConnectCommand(
          action: ConnectCommandAction.seek,
          positionMs: 42000,
        ),
      );
      await pumpEventQueue();

      expect(rig.bridge.commands.single.action, ConnectCommandAction.seek);
      expect(rig.bridge.commands.single.positionMs, 42000);
      final state = peer.messagesOfType<ConnectState>().last;
      expect(state.stateSeq, 1);
      expect(state.playback.positionMs, 42000);
    });

    test('resolve delegation replies with the same request id', () async {
      final rig = await _createHostRig();
      final peer = await _pairPeer(rig);

      peer.receive(
        const ConnectResolve(
          requestId: 'req-1',
          videoId: 'abcdefghijk',
          quality: 'dataSaver64',
        ),
      );
      await pumpEventQueue();

      final resolved = peer.messagesOfType<ConnectResolved>().single;
      expect(resolved.requestId, 'req-1');
      expect(
        resolved.resolution?.streamUrl,
        'https://example.test/abcdefghijk.m4a',
      );
      expect(rig.bridge.resolves.single.requestId, 'req-1');
    });

    test('playOnline is delegated to the host player', () async {
      final rig = await _createHostRig();
      final peer = await _pairPeer(rig);

      peer.receive(
        const ConnectPlayOnline(
          videoId: 'abcdefghijk',
          title: 'A video',
          uploader: 'Uploader',
          durationMs: 90000,
        ),
      );
      await pumpEventQueue();

      expect(rig.bridge.plays.single.videoId, 'abcdefghijk');
      expect(rig.bridge.plays.single.title, 'A video');
      final state = peer.messagesOfType<ConnectState>().last;
      expect(state.playback.title, 'A video');
      expect(state.playback.playing, isTrue);
    });

    test('stop closes live peers and keeps pairings', () async {
      final rig = await _createHostRig();
      final peer = await _pairPeer(rig);

      await rig.controller.stop();
      await pumpEventQueue();

      expect(peer.closed, isTrue);
      expect(rig.state.status, ConnectHostStatus.stopped);
      expect(rig.state.pairedDevices, hasLength(1));
      expect(rig.state.pairingCode, isNull);
    });

    test('a bind failure surfaces as an error state', () async {
      final rig = await _createHostRig(start: false);
      rig.transport.startError = const SocketException('port busy');

      await rig.controller.start();
      await pumpEventQueue();

      expect(rig.state.status, ConnectHostStatus.error);
      expect(rig.state.error, contains('Could not start Connect'));
      expect(rig.state.error, contains('port busy'));
    });
  });

  group('ConnectClientController', () {
    test('pairs, stores the token and connects on welcome', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      final state = rig.state;
      expect(state.status, ConnectClientStatus.connected);
      expect(state.hostName, 'Studio PC');
      expect(state.playback.title, 'Host song');
      expect(state.capabilities, ConnectCapabilities.all);
      expect(state.pairing?.token, 'token-1');

      final saved = await rig.container
          .read(connectStoreProvider)
          .loadClientPairing();
      expect(saved?.token, 'token-1');
      expect(saved?.hostAddress, '192.168.1.20');
      expect(saved?.port, 8787);
    });

    test('a rejected code waits for a new one without reconnecting', () async {
      final rig = await _createClientRig();
      await rig.client.pair(host: '192.168.1.20', port: 8787, code: '123456');
      await pumpEventQueue();
      rig.transport.receive(
        const ConnectPairRequired(
          reason: 'pairingRequired',
          attemptsRemaining: 5,
        ),
      );
      await pumpEventQueue();
      rig.transport.receive(
        const ConnectPairRequired(reason: 'invalidCode', attemptsRemaining: 4),
      );
      await pumpEventQueue();

      expect(rig.state.status, ConnectClientStatus.waitingForCode);
      expect(rig.state.attemptsRemaining, 4);
      expect(rig.state.error, contains('Wrong code'));

      await rig.client.submitPairingCode('654321');
      await pumpEventQueue();
      final request = rig.transport.messagesOfType<ConnectPairRequest>().last;
      expect(request.code, '654321');
      expect(rig.transports, hasLength(1), reason: 'same socket is reused');
    });

    test('reconnect uses the saved token and a fresh transport', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);
      final firstTransport = rig.transport;

      await rig.client.disconnect();
      await pumpEventQueue();
      await rig.client.connectSaved();
      await pumpEventQueue();

      expect(rig.transports, hasLength(2));
      expect(rig.transport, isNot(firstTransport));
      final hello = rig.transport.messagesOfType<ConnectHello>().single;
      expect(hello.token, 'token-1');
    });

    test('state snapshots are applied only in sequence order', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      rig.transport.receive(
        const ConnectState(
          stateSeq: 2,
          playback: ConnectPlaybackSnapshot(positionMs: 2000),
        ),
      );
      await pumpEventQueue();
      expect(rig.state.playback.positionMs, 2000);

      rig.transport.receive(
        const ConnectState(
          stateSeq: 1,
          playback: ConnectPlaybackSnapshot(positionMs: 1000),
        ),
      );
      await pumpEventQueue();
      expect(rig.state.playback.positionMs, 2000);

      rig.transport.receive(
        const ConnectState(
          stateSeq: 3,
          playback: ConnectPlaybackSnapshot(positionMs: 3000),
        ),
      );
      await pumpEventQueue();
      expect(rig.state.playback.positionMs, 3000);
    });

    test('resolve completes with the host response', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      final future = rig.client.resolve('abcdefghijk');
      await pumpEventQueue();
      final request = rig.transport.messagesOfType<ConnectResolve>().single;
      rig.transport.receive(
        ConnectResolved(
          requestId: request.requestId,
          resolution: const ConnectMediaResolution(
            videoId: 'abcdefghijk',
            streamUrl: 'https://example.test/resolved.m4a',
            title: 'Resolved',
          ),
        ),
      );

      final resolution = await future;
      expect(resolution.streamUrl, 'https://example.test/resolved.m4a');
      expect(resolution.title, 'Resolved');
    });

    test('playOnHost sends the video metadata hint', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      final sent = rig.client.playOnHost(
        videoId: 'abcdefghijk',
        title: 'A video',
        uploader: 'Uploader',
        duration: const Duration(seconds: 90),
        thumbnailUrl: 'https://example.test/thumb.jpg',
      );
      expect(sent, isTrue);

      final play = rig.transport.messagesOfType<ConnectPlayOnline>().single;
      expect(play.videoId, 'abcdefghijk');
      expect(play.title, 'A video');
      expect(play.durationMs, 90000);
      expect(play.thumbnailUrl, 'https://example.test/thumb.jpg');
    });

    test('a lost socket surfaces an error but keeps the pairing', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      rig.transport.drop();
      await pumpEventQueue();

      expect(rig.state.status, ConnectClientStatus.error);
      expect(rig.state.error, contains('lost'));
      expect(rig.state.pairing, isNotNull);
    });

    test('unpair clears the stored token', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      await rig.client.unpair();
      await pumpEventQueue();

      expect(rig.state.pairing, isNull);
      expect(rig.state.status, ConnectClientStatus.idle);
      expect(
        await rig.container.read(connectStoreProvider).loadClientPairing(),
        isNull,
      );
    });

    test('a host-side unpair clears the token and keeps its message', () async {
      final rig = await _createClientRig();
      await _pairClient(rig);

      rig.transport.receive(
        const ConnectError(
          code: 'unpaired',
          message: 'This device was unpaired by the PC.',
        ),
      );
      await pumpEventQueue();

      expect(rig.state.pairing, isNull);
      expect(rig.state.status, ConnectClientStatus.error);
      expect(rig.state.error, contains('unpaired by the PC'));
      expect(
        await rig.container.read(connectStoreProvider).loadClientPairing(),
        isNull,
      );

      // The host closes the socket right after; that must not replace the
      // explanation with a generic "connection lost".
      rig.transport.drop();
      await pumpEventQueue();
      expect(rig.state.error, contains('unpaired by the PC'));
    });
  });

  group('Connect host and client together', () {
    test(
      'pair, authenticate and run a remote command over fake transports',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final network = FakeConnectNetwork();
        final hostTransport = network.createHost();
        final clientTransport = network.createClient();
        final bridge = _FakeBridge();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            connectHostTransportFactoryProvider.overrideWithValue(
              () => hostTransport,
            ),
            connectClientTransportFactoryProvider.overrideWithValue(
              () => clientTransport,
            ),
            connectPlaybackBridgeProvider.overrideWithValue(bridge),
            connectDeviceNameProvider.overrideWithValue('Test PC'),
            connectClockProvider.overrideWithValue(
              () => DateTime(2026, 11, 16, 12),
            ),
            connectRandomProvider.overrideWithValue(Random(1)),
          ],
        );
        addTearDown(container.dispose);

        final host = container.read(connectHostProvider.notifier);
        await host.start();
        expect(container.read(connectHostProvider).isListening, isTrue);

        network.connect(clientTransport, hostTransport);
        await pumpEventQueue();

        final client = container.read(connectClientProvider.notifier);
        await client.pair(
          host: '192.168.1.20',
          port: 8787,
          code: container.read(connectHostProvider).pairingCode!,
        );
        await pumpEventQueue();

        final clientState = container.read(connectClientProvider);
        expect(clientState.status, ConnectClientStatus.connected);
        expect(clientState.hostName, 'Test PC');
        expect(
          container.read(connectHostProvider).connectedPeers,
          hasLength(1),
        );

        bridge.current = const ConnectPlaybackSnapshot(
          durationMs: 60000,
          title: 'Local song',
          index: 0,
          queueLength: 1,
        );
        client.sendCommand(
          ConnectCommandAction.seek,
          position: const Duration(seconds: 30),
        );
        await pumpEventQueue();

        expect(bridge.commands, hasLength(1));
        expect(bridge.commands.single.positionMs, 30000);
        expect(clientState.pairing?.token, isNotEmpty);
      },
    );
  });
}

// ── Host test rig ───────────────────────────────────────────────────────────

class _HostRig {
  _HostRig(this.container, this.transport, this.bridge);

  final ProviderContainer container;
  final _TestHostTransport transport;
  final _FakeBridge bridge;

  ConnectHostController get controller =>
      container.read(connectHostProvider.notifier);
  ConnectHostState get state => container.read(connectHostProvider);
}

Future<_HostRig> _createHostRig({
  DateTime Function()? clock,
  bool start = true,
}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final transport = _TestHostTransport();
  final bridge = _FakeBridge();
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      connectHostTransportFactoryProvider.overrideWithValue(() => transport),
      connectPlaybackBridgeProvider.overrideWithValue(bridge),
      connectDeviceNameProvider.overrideWithValue('Test PC'),
      connectClockProvider.overrideWithValue(
        clock ?? () => DateTime(2026, 11, 16, 12),
      ),
      connectRandomProvider.overrideWithValue(Random(1)),
    ],
  );
  addTearDown(container.dispose);
  final rig = _HostRig(container, transport, bridge);
  if (start) await rig.controller.start();
  return rig;
}

Future<_TestPeer> _pairPeer(
  _HostRig rig, {
  String deviceId = 'phone-1',
  String? code,
}) async {
  final peer = rig.transport.newPeer();
  await pumpEventQueue();
  peer.receive(
    ConnectHello(
      deviceId: deviceId,
      deviceName: 'Pixel',
      deviceType: ConnectDeviceType.mobile,
    ),
  );
  await pumpEventQueue();
  expect(
    peer.messagesOfType<ConnectPairRequired>().last.reason,
    'pairingRequired',
  );

  peer.receive(
    ConnectPairRequest(
      code: code ?? rig.state.pairingCode!,
      deviceId: deviceId,
      deviceName: 'Pixel',
      deviceType: ConnectDeviceType.mobile,
    ),
  );
  await pumpEventQueue();
  expect(peer.messagesOfType<ConnectPaired>(), isNotEmpty);
  return peer;
}

class _TestHostTransport implements ConnectHostTransport {
  final StreamController<ConnectPeer> _peers =
      StreamController<ConnectPeer>.broadcast();
  final Set<_TestPeer> _live = <_TestPeer>{};
  bool stopped = false;
  bool started = false;
  Object? startError;
  int _port = 0;

  @override
  Stream<ConnectPeer> get peers => _peers.stream;

  @override
  int get port => _port;

  @override
  List<String> get addresses => const ['192.168.1.20'];

  @override
  Future<void> start({int port = 8787}) async {
    if (startError != null) throw startError!;
    started = true;
    _port = port;
  }

  @override
  Future<void> stop() async {
    if (stopped) return;
    stopped = true;
    for (final peer in _live.toList(growable: false)) {
      await peer.close();
    }
    _live.clear();
    if (!_peers.isClosed) await _peers.close();
  }

  _TestPeer newPeer() {
    final peer = _TestPeer('peer-${_live.length + 1}');
    _live.add(peer);
    _peers.add(peer);
    return peer;
  }
}

class _TestPeer implements ConnectPeer {
  _TestPeer(this.id);

  @override
  final String id;

  @override
  final String label = '192.168.1.42';

  final StreamController<Map<String, dynamic>> _incoming =
      StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _incoming.stream;

  @override
  void send(Map<String, dynamic> message) => sent.add(message);

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }

  void receive(ConnectMessage message) {
    if (!_incoming.isClosed) _incoming.add(message.toJson());
  }

  List<T> messagesOfType<T extends ConnectMessage>() {
    return sent
        .map(ConnectMessage.decode)
        .whereType<T>()
        .toList(growable: false);
  }
}

// ── Client test rig ─────────────────────────────────────────────────────────

class _ClientRig {
  _ClientRig(this.container, this.transports);

  final ProviderContainer container;
  final List<_TestClientTransport> transports;

  ConnectClientController get client =>
      container.read(connectClientProvider.notifier);
  ConnectClientState get state => container.read(connectClientProvider);
  _TestClientTransport get transport => transports.last;
}

Future<_ClientRig> _createClientRig() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final transports = <_TestClientTransport>[];
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      connectClientTransportFactoryProvider.overrideWithValue(() {
        final transport = _TestClientTransport();
        transports.add(transport);
        return transport;
      }),
      connectDeviceNameProvider.overrideWithValue('Pixel'),
      connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 16, 12)),
    ],
  );
  addTearDown(container.dispose);
  // Materialize the controller so its restore microtask runs before pairing.
  container.read(connectClientProvider);
  await pumpEventQueue();
  return _ClientRig(container, transports);
}

Future<void> _pairClient(_ClientRig rig) async {
  await rig.client.pair(host: '192.168.1.20', port: 8787, code: '123456');
  await pumpEventQueue();

  final hello = rig.transport.messagesOfType<ConnectHello>().single;
  expect(hello.token, isNull);
  expect(hello.deviceName, 'Pixel');

  rig.transport.receive(
    const ConnectPairRequired(
      reason: 'pairingRequired',
      attemptsRemaining: connectMaxPairingAttempts,
    ),
  );
  await pumpEventQueue();

  final request = rig.transport.messagesOfType<ConnectPairRequest>().single;
  expect(request.code, '123456');
  expect(request.deviceId, isNotEmpty);

  rig.transport.receive(
    const ConnectPaired(
      token: 'token-1',
      hostId: 'host-1',
      hostName: 'Studio PC',
    ),
  );
  rig.transport.receive(
    const ConnectWelcome(
      hostId: 'host-1',
      hostName: 'Studio PC',
      capabilities: ConnectCapabilities.all,
      playback: ConnectPlaybackSnapshot(
        playing: true,
        positionMs: 12000,
        durationMs: 180000,
        mediaId: 'youtube:abc',
        title: 'Host song',
        artist: 'Host artist',
        index: 0,
        queueLength: 1,
      ),
    ),
  );
  await pumpEventQueue();
}

class _TestClientTransport implements ConnectClientTransport {
  final StreamController<Map<String, dynamic>> _incoming =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _closed = StreamController<void>.broadcast();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool connected = false;
  bool isClosed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _incoming.stream;

  @override
  Stream<void> get closed => _closed.stream;

  @override
  Future<void> connect(String host, int port) async {
    connected = true;
  }

  @override
  void send(Map<String, dynamic> message) {
    if (!connected || isClosed) return;
    sent.add(message);
  }

  @override
  Future<void> close() async {
    if (isClosed) return;
    isClosed = true;
    connected = false;
    if (!_incoming.isClosed) await _incoming.close();
    if (!_closed.isClosed) await _closed.close();
  }

  void receive(ConnectMessage message) {
    if (!_incoming.isClosed) _incoming.add(message.toJson());
  }

  /// Simulates the socket dying without going through the controller.
  void drop() {
    if (!_closed.isClosed) _closed.add(null);
  }

  List<T> messagesOfType<T extends ConnectMessage>() {
    return sent
        .map(ConnectMessage.decode)
        .whereType<T>()
        .toList(growable: false);
  }
}

// ── Fake playback bridge ────────────────────────────────────────────────────

class _FakeBridge implements ConnectPlaybackBridge {
  ConnectPlaybackSnapshot current = const ConnectPlaybackSnapshot();
  final List<ConnectCommand> commands = <ConnectCommand>[];
  final List<ConnectPlayOnline> plays = <ConnectPlayOnline>[];
  final List<ConnectResolve> resolves = <ConnectResolve>[];

  @override
  ConnectPlaybackSnapshot snapshot() => current;

  @override
  Future<void> execute(ConnectCommand command) async {
    commands.add(command);
    final playing = switch (command.action) {
      ConnectCommandAction.play => true,
      ConnectCommandAction.pause => false,
      _ => current.playing,
    };
    current = current.copyWith(
      playing: playing,
      positionMs: command.action == ConnectCommandAction.seek
          ? command.positionMs
          : current.positionMs,
    );
  }

  @override
  Future<void> playOnline(ConnectPlayOnline request) async {
    plays.add(request);
    current = current.copyWith(
      playing: true,
      mediaId: 'youtube:${request.videoId}',
      title: request.title.isEmpty ? 'Online video' : request.title,
      artist: request.uploader,
      durationMs: request.durationMs,
      queueLength: 1,
      index: 0,
    );
  }

  @override
  Future<ConnectMediaResolution> resolve(ConnectResolve request) async {
    resolves.add(request);
    return ConnectMediaResolution(
      videoId: request.videoId,
      streamUrl: 'https://example.test/${request.videoId}.m4a',
      title: 'Resolved',
    );
  }
}
