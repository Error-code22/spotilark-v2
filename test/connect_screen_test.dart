import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

import 'package:spotilark/core/auth/account_gateway.dart';
import 'package:spotilark/core/auth/account_providers.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/connect_relay.dart';
import 'package:spotilark/features/connect/data/connect_store.dart';
import 'package:spotilark/features/connect/data/connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_host_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_playback_bridge.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/domain/connect_qr.dart';
import 'package:spotilark/features/connect/domain/connect_relay_models.dart';
import 'package:spotilark/features/connect/presentation/connect_qr_image.dart';
import 'package:spotilark/features/connect/presentation/connect_qr_scanner.dart';
import 'package:spotilark/features/connect/presentation/connect_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/online_track_action_sheet.dart';

void main() {
  group('connectHostsByDefault', () {
    test('explicit host mode always hosts', () {
      expect(
        connectHostsByDefault(isAndroid: true, mode: ConnectMode.host),
        isTrue,
      );
      expect(
        connectHostsByDefault(isAndroid: false, mode: ConnectMode.host),
        isTrue,
      );
    });

    test('explicit client mode never hosts', () {
      expect(
        connectHostsByDefault(isAndroid: true, mode: ConnectMode.client),
        isFalse,
      );
      expect(
        connectHostsByDefault(isAndroid: false, mode: ConnectMode.client),
        isFalse,
      );
    });

    test('auto hosts on desktop and is a client on Android', () {
      expect(
        connectHostsByDefault(isAndroid: false, mode: ConnectMode.auto),
        isTrue,
      );
      expect(
        connectHostsByDefault(isAndroid: true, mode: ConnectMode.auto),
        isFalse,
      );
    });
  });

  testWidgets('explicit host mode has no role switch and shows the title', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetHostTransport();
    final container = _hostContainer(store, transport);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.host)),
      ),
    );
    await tester.pump();

    expect(find.text('Phone remote'), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-mode-switch')), findsNothing);
    expect(find.text('Control a device'), findsNothing);
    expect(find.text('Host this phone'), findsNothing);
  });

  testWidgets('Android host hides the PC-only Identify controls', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetHostTransport();
    final container = _hostContainer(store, transport, isAndroid: true);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.host)),
      ),
    );
    await tester.pump();

    expect(find.text('Phone host'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(find.text('Identify'), findsNothing);
    expect(find.byKey(const ValueKey('connect-identify')), findsNothing);
    expect(
      find.byKey(const ValueKey('connect-identify-history')),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('auto mode on Android opens as a client and can host', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetHostTransport();
    final container = _hostContainer(store, transport, isAndroid: true);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Connect to device'), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-mode-switch')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('connect-mode-host')));
    await tester.pump();

    expect(find.text('Host this phone'), findsWidgets);
    expect(find.text('Enable Connect'), findsOneWidget);
  });

  testWidgets('host mode starts, shows code/address, rotates and stops', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetHostTransport();
    final container = _hostContainer(store, transport);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.host)),
      ),
    );
    await tester.pump();

    expect(find.text('Enable Connect'), findsOneWidget);
    expect(find.text('Not listening'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    final started = container.read(connectHostProvider);
    expect(started.status, ConnectHostStatus.listening);
    expect(started.pairingCode, isNotNull);
    expect(find.text(started.pairingCode!), findsOneWidget);
    expect(find.text('192.168.1.20:8787'), findsOneWidget);
    expect(find.textContaining('Expires in'), findsOneWidget);

    final qr = tester.widget<ConnectQrImage>(
      find.byKey(const ValueKey('connect-qr')),
    );
    final qrPayload = qr.payload;
    expect(qrPayload.host, '192.168.1.20');
    expect(qrPayload.port, 8787);
    expect(qrPayload.code, started.pairingCode);

    final firstCode = started.pairingCode;
    await tester.ensureVisible(find.byTooltip('New code'));
    await tester.pump();
    await tester.tap(find.byTooltip('New code'));
    await tester.pump();
    expect(container.read(connectHostProvider).pairingCode, isNot(firstCode));

    final rotatedQr = tester.widget<ConnectQrImage>(
      find.byKey(const ValueKey('connect-qr')),
    );
    final rotatedPayload = rotatedQr.payload;
    expect(
      rotatedPayload.code,
      container.read(connectHostProvider).pairingCode,
      reason: 'the QR refreshes together with the pairing code',
    );
    expect(rotatedPayload.code, isNot(firstCode));

    await tester.ensureVisible(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      container.read(connectHostProvider).status,
      ConnectHostStatus.stopped,
    );

    // Removes the countdown row and its one-second ticker.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('host Identify switches persist and default off', (tester) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetHostTransport();
    final container = _hostContainer(store, transport);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.host)),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    final identify = find.byKey(const ValueKey('connect-identify'));
    await tester.ensureVisible(identify);
    await tester.pump();

    // Off by default: a paired phone must not silently turn this PC into a
    // Shazam client.
    expect(tester.widget<SwitchListTile>(identify).value, isFalse);
    expect(await store.settingsStore.get('identify.enabled'), isNot('true'));

    await tester.tap(identify);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.widget<SwitchListTile>(identify).value, isTrue);
    expect(await store.settingsStore.get('identify.enabled'), 'true');

    // History stays on unless the user turns it off.
    final history = find.byKey(const ValueKey('connect-identify-history'));
    expect(tester.widget<SwitchListTile>(history).value, isTrue);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('host shows remote access, pending phones and a relay QR', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetRelayHostTransport();
    final container = _relayHostContainer(store, transport);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.host)),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(find.text('Remote access'), findsOneWidget);
    expect(find.textContaining('Remote access is on'), findsOneWidget);
    expect(find.text('Pixel 9'), findsOneWidget);

    final qr = tester
        .widget<ConnectQrImage>(find.byKey(const ValueKey('connect-qr')))
        .payload;
    expect(qr.relay?.channelId, _WidgetRelayHostTransport.channelId);
    expect(qr.relayToken, hasLength(64));
    expect(qr.hostId, store.id);

    await tester.ensureVisible(
      find.byKey(const ValueKey('connect-relay-allow-phone-9')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-relay-allow-phone-9')));
    await tester.pump();
    await tester.pump();

    expect(transport.approved, ['phone-9']);
    expect(find.text('Pixel 9'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('host mode surfaces a bind error', (tester) async {
    final store = _MemoryConnectStore();
    final transport = _WidgetHostTransport()
      ..startError = const SocketException('port busy');
    final container = _hostContainer(store, transport);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.host)),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-enable')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(find.textContaining('Could not start Connect'), findsOneWidget);
    expect(find.textContaining('port busy'), findsOneWidget);
    expect(container.read(connectHostProvider).status, ConnectHostStatus.error);
  });

  testWidgets('client pairs, shows host playback and sends a remote command', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transports = <_WidgetClientTransport>[];
    final container = _clientContainer(store, transports);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.client)),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey('connect-host')),
      '192.168.1.20',
    );
    await tester.enterText(
      find.byKey(const ValueKey('connect-code')),
      '123456',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('connect-connect')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('connect-connect')));
    await tester.pump();
    await tester.pump();

    expect(transports, hasLength(1));
    final hello = transports.single.messagesOfType<ConnectHello>().single;
    expect(hello.token, isNull);

    transports.single.receive(
      const ConnectPairRequired(
        reason: 'pairingRequired',
        attemptsRemaining: connectMaxPairingAttempts,
      ),
    );
    await tester.pump();
    expect(
      transports.single.messagesOfType<ConnectPairRequest>().single.code,
      '123456',
    );

    transports.single.receive(
      const ConnectPaired(
        token: 'token-1',
        hostId: 'host-1',
        hostName: 'Studio PC',
      ),
    );
    transports.single.receive(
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
    await tester.pump();
    await tester.pump();

    expect(
      container.read(connectClientProvider).status,
      ConnectClientStatus.connected,
    );
    expect(find.text('Studio PC'), findsWidgets);
    expect(find.text('Host song'), findsOneWidget);
    expect(find.text('Host artist'), findsOneWidget);

    await tester.ensureVisible(find.byIcon(Icons.pause_circle_filled));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.pause_circle_filled));
    await tester.pump();

    final command = transports.single.messagesOfType<ConnectCommand>().single;
    expect(command.action, ConnectCommandAction.pause);
    expect(
      container.read(connectClientProvider).playback.playing,
      isFalse,
      reason: 'the pause button updates optimistically',
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('client scans a QR code and pairs without typing', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transports = <_WidgetClientTransport>[];
    final container = _clientContainer(
      store,
      transports,
      scanLauncher: (_) async => ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '654321',
        expiresAt: DateTime(2026, 11, 16, 12, 5),
      ).encode(),
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.client)),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('connect-scan-qr')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('connect-scan-qr')));
    // Fixed pumps, not pumpAndSettle: the connecting card shows an endless
    // progress indicator, so the tree never goes idle.
    await tester.pump();
    await tester.pump();

    expect(transports, hasLength(1));
    expect(container.read(connectClientProvider).targetHost, '192.168.1.20');
    expect(container.read(connectClientProvider).targetPort, 8787);

    transports.single.receive(
      const ConnectPairRequired(
        reason: 'pairingRequired',
        attemptsRemaining: connectMaxPairingAttempts,
      ),
    );
    await tester.pump();

    expect(
      transports.single.messagesOfType<ConnectPairRequest>().single.code,
      '654321',
    );
    final codeField = tester.widget<TextField>(
      find.byKey(const ValueKey('connect-code')),
    );
    expect(codeField.controller?.text, '654321');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('remote QR while signed out asks for sign-in, then waits', (
    tester,
  ) async {
    const channelId = '22222222-2222-4222-8222-222222222222';
    const token =
        '0123456789abcdef0123456789abcdef'
        '0123456789abcdef0123456789abcdef';
    const hostId = 'host-0123456789012345678901234567890123456789';
    final store = _MemoryConnectStore();
    final transports = <_WidgetClientTransport>[];
    final account = _WidgetAccountGateway();
    final relay = _WidgetRelayApi();
    final container = _clientContainer(
      store,
      transports,
      account: account,
      relay: relay,
      scanLauncher: (_) async => const ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '654321',
        relay: ConnectRelayChannel(channelId: channelId),
        relayToken: token,
        hostId: hostId,
      ).encode(),
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.client)),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('connect-scan-qr')));
    await tester.pumpAndSettle();

    expect(
      container.read(connectClientProvider).status,
      ConnectClientStatus.needsSignIn,
    );
    expect(find.byKey(const ValueKey('connect-sign-in-email')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('connect-sign-in-email')),
      'me@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('connect-sign-in-password')),
      'secret123',
    );
    // Let the scan confirmation snackbar expire before tapping the button it
    // covers at the bottom of the viewport.
    await tester.pump(const Duration(seconds: 5));
    final submit = find.byKey(const ValueKey('connect-sign-in-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(account.currentUser?.email, 'me@example.com');
    expect(relay.redeemedTokens, [token]);
    expect(
      container.read(connectClientProvider).status,
      ConnectClientStatus.waitingForApproval,
    );
    expect(find.text('Waiting for approval'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an expired QR fills the address but does not connect', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transports = <_WidgetClientTransport>[];
    final container = _clientContainer(
      store,
      transports,
      scanLauncher: (_) async => ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '654321',
        // The test clock is 12:00; this code rotated an hour earlier.
        expiresAt: DateTime(2026, 11, 16, 11),
      ).encode(),
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ConnectScreen(mode: ConnectMode.client)),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('connect-scan-qr')));
    await tester.pumpAndSettle();

    expect(transports, isEmpty, reason: 'no socket for a stale code');
    expect(find.textContaining('expired'), findsOneWidget);

    final hostField = tester.widget<TextField>(
      find.byKey(const ValueKey('connect-host')),
    );
    final codeField = tester.widget<TextField>(
      find.byKey(const ValueKey('connect-code')),
    );
    expect(hostField.controller?.text, '192.168.1.20');
    expect(codeField.controller?.text, isEmpty);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the action sheet offers Play on PC only while connected', (
    tester,
  ) async {
    final store = _MemoryConnectStore()
      ..pairing = ConnectClientPairing(
        hostId: 'host-1',
        hostName: 'Studio PC',
        hostAddress: '192.168.1.20',
        port: 8787,
        token: 'token-1',
        pairedAt: DateTime(2026, 11, 16, 12),
      );
    // The sheet has five actions plus the header; give it room so every row
    // is tappable without fighting the modal scroll view.
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final transports = <_WidgetClientTransport>[];
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = _clientContainer(store, transports, database: db);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: _SheetHost()),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Open actions'));
    await tester.pumpAndSettle();

    expect(transports, hasLength(1));
    final hello = transports.single.messagesOfType<ConnectHello>().single;
    expect(hello.token, 'token-1', reason: 'restore reconnects with the token');

    transports.single.receive(
      const ConnectWelcome(
        hostId: 'host-1',
        hostName: 'Studio PC',
        capabilities: ConnectCapabilities.all,
        playback: ConnectPlaybackSnapshot.idle,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Play on Studio PC'), findsOneWidget);

    await tester.tap(find.text('Play on Studio PC'));
    await tester.pumpAndSettle();

    final play = transports.single.messagesOfType<ConnectPlayOnline>().single;
    expect(play.videoId, 'abcdefghijk');
    expect(play.title, 'A video');
    expect(find.text('Playing on Studio PC'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the action sheet hides Play on PC when disconnected', (
    tester,
  ) async {
    final store = _MemoryConnectStore();
    final transports = <_WidgetClientTransport>[];
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = _clientContainer(store, transports, database: db);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: _SheetHost()),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Open actions'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Play on PC'), findsNothing);
    expect(find.text('Play on Studio PC'), findsNothing);
    expect(find.text('Play audio'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}

class _SheetHost extends StatelessWidget {
  const _SheetHost();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showOnlineTrackActionSheet(
              context,
              videoId: 'abcdefghijk',
              title: 'A video',
              uploader: 'Uploader',
              duration: const Duration(seconds: 90),
              onPlay: () async {},
            ),
            child: const Text('Open actions'),
          ),
        ),
      ),
    );
  }
}

ProviderContainer _hostContainer(
  _MemoryConnectStore store,
  _WidgetHostTransport transport, {
  bool isAndroid = false,
}) {
  return ProviderContainer(
    overrides: [
      connectStoreProvider.overrideWithValue(store),
      connectHostTransportFactoryProvider.overrideWithValue(() => transport),
      connectPlaybackBridgeProvider.overrideWithValue(_FakeBridge()),
      connectDeviceNameProvider.overrideWithValue('Test PC'),
      connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 16, 12)),
      connectRandomProvider.overrideWithValue(Random(1)),
      connectIsAndroidProvider.overrideWithValue(isAndroid),
    ],
  );
}

ProviderContainer _relayHostContainer(
  _MemoryConnectStore store,
  _WidgetRelayHostTransport transport,
) {
  return ProviderContainer(
    overrides: [
      connectStoreProvider.overrideWithValue(store),
      connectHostTransportFactoryProvider.overrideWithValue(() => transport),
      connectPlaybackBridgeProvider.overrideWithValue(_FakeBridge()),
      connectDeviceNameProvider.overrideWithValue('Test PC'),
      connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 16, 12)),
      connectRandomProvider.overrideWithValue(Random(1)),
    ],
  );
}

ProviderContainer _clientContainer(
  _MemoryConnectStore store,
  List<_WidgetClientTransport> transports, {
  ConnectQrScanLauncher? scanLauncher,
  AccountGateway? account,
  ConnectRelayApi? relay,
  bool lanReachable = false,
  AppDatabase? database,
}) {
  return ProviderContainer(
    overrides: [
      if (database != null) databaseProvider.overrideWithValue(database),
      connectStoreProvider.overrideWithValue(store),
      connectClientTransportFactoryProvider.overrideWithValue(() {
        final transport = _WidgetClientTransport();
        transports.add(transport);
        return transport;
      }),
      connectDeviceNameProvider.overrideWithValue('Pixel'),
      connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 16, 12)),
      connectQrScanSupportedProvider.overrideWithValue(scanLauncher != null),
      connectLanProbeProvider.overrideWithValue((_, _) async => lanReachable),
      connectApprovalPollIntervalProvider.overrideWithValue(
        const Duration(milliseconds: 10),
      ),
      connectApprovalTimeoutProvider.overrideWithValue(
        const Duration(seconds: 5),
      ),
      if (scanLauncher != null)
        connectQrScanLauncherProvider.overrideWithValue(scanLauncher),
      if (account != null) accountGatewayProvider.overrideWithValue(account),
      if (relay != null) connectRelayProvider.overrideWithValue(relay),
    ],
  );
}

/// In-memory ConnectStore so widget tests never open drift or touch a socket.
class _MemoryConnectStore implements ConnectStore {
  ConnectClientPairing? pairing;
  ConnectRelayChannel? relayHost;
  final Map<String, ConnectPairedDevice> devices = {};
  String id = 'test-device';
  int port = connectDefaultPort;
  bool shareLibrary = true;
  bool allowOfflineSaves = false;
  final AppSettingsStore settingsStore = _MemorySettings();

  @override
  Future<ConnectClientPairing?> loadClientPairing() async => pairing;

  @override
  Future<void> saveClientPairing(ConnectClientPairing value) async {
    pairing = value;
  }

  @override
  Future<void> clearClientPairing() async {
    pairing = null;
  }

  @override
  Future<List<ConnectPairedDevice>> loadPairedDevices() async {
    return devices.values.toList(growable: false);
  }

  @override
  Future<void> savePairedDevices(List<ConnectPairedDevice> value) async {
    devices
      ..clear()
      ..addEntries(value.map((device) => MapEntry(device.deviceId, device)));
  }

  @override
  Future<void> addPairedDevice(ConnectPairedDevice device) async {
    devices[device.deviceId] = device;
  }

  @override
  Future<void> removePairedDevice(String deviceId) async {
    devices.remove(deviceId);
  }

  @override
  Future<String> deviceId() async => id;

  @override
  Future<int> loadHostPort() async => port;

  @override
  Future<void> saveHostPort(int value) async {
    port = value;
  }

  @override
  Future<ConnectRelayChannel?> loadRelayHostChannel() async => relayHost;

  @override
  Future<void> saveRelayHostChannel(ConnectRelayChannel channel) async {
    relayHost = channel;
  }

  @override
  Future<void> clearRelayHostChannel() async {
    relayHost = null;
  }

  @override
  Future<bool> loadShareLibrary() async => shareLibrary;

  @override
  Future<void> setShareLibrary(bool value) async {
    shareLibrary = value;
  }

  @override
  Future<bool> loadAllowOfflineSaves() async => allowOfflineSaves;

  @override
  Future<void> setAllowOfflineSaves(bool value) async {
    allowOfflineSaves = value;
  }

  @override
  Future<bool> loadAllowRemoteFriends() async => false;

  @override
  Future<void> setAllowRemoteFriends(bool value) async {
    // No-op for tests.
  }
}

/// Minimal in-memory [AppSettingsStore] so widget tests never open drift.
class _MemorySettings implements AppSettingsStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> get(String key) async => _values[key];

  @override
  Future<void> set(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

class _WidgetHostTransport implements ConnectHostTransport {
  final StreamController<ConnectPeer> _peers =
      StreamController<ConnectPeer>.broadcast();
  Object? startError;
  bool stopped = false;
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
    _port = port;
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }
}

class _WidgetRelayHostTransport
    implements ConnectHostTransport, ConnectRelayHostInfo {
  static const channelId = '11111111-1111-4111-8111-111111111111';

  final StreamController<ConnectPeer> _peers =
      StreamController<ConnectPeer>.broadcast();
  final StreamController<void> _changes = StreamController<void>.broadcast();
  final List<ConnectRelayMember> _pending = <ConnectRelayMember>[
    const ConnectRelayMember(
      deviceId: 'phone-9',
      displayName: 'Pixel 9',
      platform: 'android',
      status: connectRelayMemberPending,
    ),
  ];
  final List<String> approved = <String>[];
  final List<String> denied = <String>[];
  final List<String> removed = <String>[];
  final List<String> kicked = <String>[];
  final ConnectRelayChannel channel = const ConnectRelayChannel(
    channelId: channelId,
    ownerId: 'account-1',
    hostDeviceId: 'test-device-0123456789012345678901234567890123',
  );
  String _token = 'a' * 64;
  int _port = 0;
  bool stopped = false;
  int restarts = 0;

  @override
  Stream<ConnectPeer> get peers => _peers.stream;

  @override
  int get port => _port;

  @override
  List<String> get addresses => const ['192.168.1.20'];

  @override
  Future<void> start({int port = 8787}) async {
    _port = port;
  }

  @override
  Future<void> stop() async {
    if (stopped) return;
    stopped = true;
    if (!_peers.isClosed) await _peers.close();
    if (!_changes.isClosed) await _changes.close();
  }

  @override
  ConnectRelayChannel? get relayChannel => stopped ? null : channel;

  @override
  String? get relayError => null;

  @override
  bool get relayStarting => false;

  @override
  String? get pairingToken => _token;

  @override
  List<ConnectRelayMember> get pendingMembers =>
      List<ConnectRelayMember>.unmodifiable(_pending);

  @override
  Stream<void> get relayChanges => _changes.stream;

  @override
  Future<void> refreshPairingToken() async {
    _token = _token == 'a' * 64 ? 'b' * 64 : 'a' * 64;
    _changes.add(null);
  }

  @override
  Future<void> approveMember(String deviceId) async {
    approved.add(deviceId);
    _pending.removeWhere((member) => member.deviceId == deviceId);
    _changes.add(null);
  }

  @override
  Future<void> denyMember(String deviceId) async {
    denied.add(deviceId);
    _pending.removeWhere((member) => member.deviceId == deviceId);
    _changes.add(null);
  }

  @override
  Future<void> kick(String deviceId) async {
    kicked.add(deviceId);
  }

  @override
  Future<void> removeMember(String deviceId) async {
    removed.add(deviceId);
    await kick(deviceId);
  }

  @override
  Future<void> restartRelay() async {
    restarts++;
  }
}

class _WidgetAccountGateway implements AccountGateway {
  AccountUser? _user;
  final StreamController<AccountUser?> _changes =
      StreamController<AccountUser?>.broadcast();

  @override
  bool get isConfigured => true;

  @override
  AccountUser? get currentUser => _user;

  @override
  Stream<AccountUser?> get changes => _changes.stream;

  @override
  Future<AccountUser?> restore() async => _user;

  @override
  Future<AccountUser> signIn({
    required String email,
    required String password,
  }) async {
    final user = AccountUser(id: 'account-1', email: email.trim());
    _user = user;
    _changes.add(user);
    return user;
  }

  @override
  Future<AccountUser?> signUp({
    required String email,
    required String password,
  }) => signIn(email: email, password: password);

  @override
  Future<void> signOut() async {
    _user = null;
    _changes.add(null);
  }

  @override
  Future<SupabaseClient> client() async {
    throw const AccountException('No Supabase client in this test.');
  }

  @override
  void dispose() {
    unawaited(_changes.close());
  }
}

class _WidgetRelayApi implements ConnectRelayApi {
  static const channel = ConnectRelayChannel(
    channelId: '22222222-2222-4222-8222-222222222222',
    ownerId: 'account-1',
    hostDeviceId: 'host-1',
  );

  final List<String> redeemedTokens = <String>[];
  String membership = connectRelayMemberPending;

  @override
  bool get isConfigured => true;

  @override
  Future<String> deviceId() async => 'test-device';

  @override
  Future<ConnectRelayChannel> ensureHostChannel({
    required String deviceId,
    required String displayName,
  }) async => channel;

  @override
  Future<String> createPairingToken(ConnectRelayChannel channel) async =>
      'a' * 64;

  @override
  Future<ConnectRelayChannel> redeemPairing({
    required String token,
    required String deviceId,
    required String displayName,
  }) async {
    redeemedTokens.add(token);
    return channel;
  }

  @override
  Future<String?> memberStatus(
    ConnectRelayChannel channel,
    String deviceId,
  ) async => membership;

  @override
  Future<List<ConnectRelayMember>> listMembers(
    ConnectRelayChannel channel,
  ) async => const <ConnectRelayMember>[];

  @override
  Future<void> approveMember(
    ConnectRelayChannel channel,
    String deviceId,
  ) async {
    membership = connectRelayMemberActive;
  }

  @override
  Future<void> denyMember(ConnectRelayChannel channel, String deviceId) async {
    membership = connectRelayMemberBlocked;
  }

  @override
  Future<void> removeMember(
    ConnectRelayChannel channel,
    String deviceId,
  ) async {}

  @override
  Future<void> leaveChannel(
    ConnectRelayChannel channel,
    String deviceId,
  ) async {}

  @override
  void dispose() {}
}

class _WidgetClientTransport implements ConnectClientTransport {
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

  List<T> messagesOfType<T extends ConnectMessage>() {
    return sent
        .map(ConnectMessage.decode)
        .whereType<T>()
        .toList(growable: false);
  }
}

class _FakeBridge implements ConnectPlaybackBridge {
  @override
  ConnectPlaybackSnapshot snapshot() => ConnectPlaybackSnapshot.idle;

  @override
  Future<void> execute(ConnectCommand command) async {}

  @override
  Future<void> playOnline(ConnectPlayOnline request) async {}

  @override
  Future<String> playTrack(
    ConnectPlayTrack request, {
    required String peerId,
  }) async => 'request-id';

  @override
  Future<ConnectMediaResolution> resolve(ConnectResolve request) async {
    return ConnectMediaResolution(
      videoId: request.videoId,
      streamUrl: 'https://example.test/audio',
    );
  }
}
