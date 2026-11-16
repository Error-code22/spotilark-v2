import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/connect_store.dart';
import 'package:spotilark/features/connect/data/connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_host_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_playback_bridge.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/domain/connect_qr.dart';
import 'package:spotilark/features/connect/presentation/connect_qr_image.dart';
import 'package:spotilark/features/connect/presentation/connect_qr_scanner.dart';
import 'package:spotilark/features/connect/presentation/connect_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/online_track_action_sheet.dart';

void main() {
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

    await tester.tap(find.byType(SwitchListTile));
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

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      container.read(connectHostProvider).status,
      ConnectHostStatus.stopped,
    );

    // Removes the countdown row and its one-second ticker.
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

    await tester.tap(find.byType(SwitchListTile));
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
    final container = _clientContainer(store, transports);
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
    final container = _clientContainer(store, transports);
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
  _WidgetHostTransport transport,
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
}) {
  return ProviderContainer(
    overrides: [
      connectStoreProvider.overrideWithValue(store),
      connectClientTransportFactoryProvider.overrideWithValue(() {
        final transport = _WidgetClientTransport();
        transports.add(transport);
        return transport;
      }),
      connectDeviceNameProvider.overrideWithValue('Pixel'),
      connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 16, 12)),
      connectQrScanSupportedProvider.overrideWithValue(scanLauncher != null),
      if (scanLauncher != null)
        connectQrScanLauncherProvider.overrideWithValue(scanLauncher),
    ],
  );
}

/// In-memory ConnectStore so widget tests never open drift or touch a socket.
class _MemoryConnectStore implements ConnectStore {
  ConnectClientPairing? pairing;
  final Map<String, ConnectPairedDevice> devices = {};
  String id = 'test-device';
  int port = connectDefaultPort;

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
  Future<ConnectMediaResolution> resolve(ConnectResolve request) async {
    return ConnectMediaResolution(
      videoId: request.videoId,
      streamUrl: 'https://example.test/audio',
    );
  }
}
