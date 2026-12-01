/// Tests that the media token wiring works end-to-end through the host controller.
library;

import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/fake_connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_playback_bridge.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/domain/media_access.dart';

void main() {
  group('Media host wiring', () {
    test(
      'media grant flows through fake transport and is validated by token store',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        final network = FakeConnectNetwork();
        final hostTransport = network.createHost();
        final clientTransport = network.createClient();
        final clientTransport2 = network.createClient();
        final clientTransports = <FakeConnectClientTransport>[
          clientTransport,
          clientTransport2,
        ];

        final bridge = _FakeBridge();
        var mintCount = 0;
        final tokenStore = MediaTokenStore(
          now: () => DateTime(2026, 11, 16, 12),
          // Unique 43-char tokens: a constant factory would make the second
          // pairing reuse the first token and hide revocation bugs.
          tokenFactory: () => '${'a' * 42}${++mintCount}',
        );

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            connectHostTransportFactoryProvider.overrideWithValue(
              () => hostTransport,
            ),
            connectClientTransportFactoryProvider.overrideWithValue(
              () => clientTransports.removeAt(0),
            ),
            connectPlaybackBridgeProvider.overrideWithValue(bridge),
            connectDeviceNameProvider.overrideWithValue('Test PC'),
            connectClockProvider.overrideWithValue(
              () => DateTime(2026, 11, 16, 12),
            ),
            connectRandomProvider.overrideWithValue(Random(1)),
            connectMediaTokenStoreProvider.overrideWithValue(tokenStore),
          ],
        );
        addTearDown(container.dispose);

        final host = container.read(connectHostProvider.notifier);
        await host.start();
        expect(container.read(connectHostProvider).isListening, isTrue);

        // Link the fake network
        network.connect(clientTransport, hostTransport);
        await pumpEventQueue();

        final client = container.read(connectClientProvider.notifier);
        await client.pair(
          host: '192.168.1.20',
          port: 8787,
          code: container.read(connectHostProvider).pairingCode!,
        );
        await pumpEventQueue();

        // Check client received welcome and media grant
        final clientState = container.read(connectClientProvider);
        expect(clientState.status, ConnectClientStatus.connected);
        expect(clientState.hostName, 'Test PC');

        // Find the media grant in the client transport messages
        final hello = clientTransport.messagesOfType<ConnectHello>().single;
        expect(hello.token, equals(null));

        final welcome = clientTransport.receivedOfType<ConnectWelcome>().single;
        expect(welcome.hostId, isNotEmpty);

        final grants = clientTransport.receivedOfType<ConnectMediaGrant>();
        expect(grants, hasLength(1));
        final grant = grants.single;
        expect(grant.token.length, equals(43));
        expect(grant.expiresAtMs, greaterThan(0));

        // Verify token is valid in the store for the paired peer
        final hostState = container.read(connectHostProvider);
        final peerId = hostState.connectedPeers.single.peerId;
        expect(tokenStore.isAllowed(grant.token, peerId: peerId), isTrue);

        // Unpair the device - get deviceId from host's paired devices
        final pairedDeviceId = container
            .read(connectHostProvider)
            .pairedDevices
            .single
            .deviceId;
        await host.unpairDevice(pairedDeviceId);
        await pumpEventQueue();

        // Token should now be invalid
        expect(tokenStore.isAllowed(grant.token, peerId: peerId), isFalse);

        // Pair a second device. The client controller is a singleton, so drop
        // the first connection first; the factory hands out the second fake.
        await client.disconnect();
        await pumpEventQueue();
        network.connect(clientTransport2, hostTransport);
        await pumpEventQueue();

        await client.pair(
          host: '192.168.1.20',
          port: 8787,
          code: container.read(connectHostProvider).pairingCode!,
        );
        await pumpEventQueue();

        // First token should be invalid, second should be valid
        final grants2 = clientTransport2.receivedOfType<ConnectMediaGrant>();
        expect(grants2, hasLength(1));
        final grant2 = grants2.single;

        expect(tokenStore.isAllowed(grant.token, peerId: peerId), isFalse);
        final peerId2 = container
            .read(connectHostProvider)
            .connectedPeers
            .firstWhere((p) => p.peerId != peerId)
            .peerId;
        expect(tokenStore.isAllowed(grant2.token, peerId: peerId2), isTrue);
      },
    );
  });
}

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
  }

  @override
  Future<void> playOnline(ConnectPlayOnline request) async {
    plays.add(request);
  }

  @override
  Future<String> playTrack(
    ConnectPlayTrack request, {
    required String peerId,
  }) async =>
      'request-id';

  @override
  Future<ConnectMediaResolution> resolve(ConnectResolve request) async {
    resolves.add(request);
    return const ConnectMediaResolution(
      videoId: 'abcdefghijk',
      streamUrl: 'https://example.test/abcdefghijk.m4a',
      title: 'Resolved',
    );
  }
}
