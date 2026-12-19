// M12 P1b — phone-side browse of a paired host's library.
//
// Three layers are covered here:
//   1. `ConnectClientState.canBrowseRemoteLibrary` (the capability gate)
//   2. `ConnectClientController.fetchLibraryPage` (request/reply correlation)
//   3. `RemoteLibraryNotifier` + `RemoteLibraryPage` (paging and states)
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/connect_store.dart';
import 'package:spotilark/features/connect/data/connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/domain/connect_relay_models.dart';
import 'package:spotilark/features/connect/presentation/remote_library_page.dart';
import 'package:spotilark/features/connect/presentation/remote_library_provider.dart';

ConnectLibraryItem _item(int id, {String? title}) => ConnectLibraryItem(
  id: id,
  title: title ?? 'Song $id',
  artist: 'Artist $id',
  album: 'Album $id',
  durationMs: 180000,
  sizeBytes: 5000000,
  mimeType: 'audio/mpeg',
);

void main() {
  group('canBrowseRemoteLibrary', () {
    test('connected host advertising remote-library can be browsed', () {
      const state = ConnectClientState(
        status: ConnectClientStatus.connected,
        capabilities: [ConnectCapabilities.remoteLibrary],
      );

      expect(state.canBrowseRemoteLibrary, isTrue);
    });

    test('connected host without the capability cannot be browsed', () {
      const state = ConnectClientState(
        status: ConnectClientStatus.connected,
        capabilities: [ConnectCapabilities.remoteControl],
      );

      expect(state.canBrowseRemoteLibrary, isFalse);
    });

    test('before the welcome arrives the capability is not known yet', () {
      const state = ConnectClientState(status: ConnectClientStatus.connecting);

      expect(state.canBrowseRemoteLibrary, isTrue);
    });
  });

  group('RemoteLibraryNotifier', () {
    late ProviderContainer container;
    late _FakeClient client;

    RemoteLibraryNotifier notifier() =>
        container.read(remoteLibraryProvider.notifier);
    RemoteLibraryState state() => container.read(remoteLibraryProvider);

    setUp(() {
      container = ProviderContainer(
        overrides: [connectClientProvider.overrideWith(_FakeClient.new)],
      );
      client = container.read(connectClientProvider.notifier) as _FakeClient;
    });

    tearDown(() => container.dispose());

    test('loadFirst replaces the list and remembers the cursor', () async {
      client.pages.add(
        (cursor, query) => _page([_item(1), _item(2)], next: 'c2', total: 4),
      );

      await notifier().loadFirst();

      expect(state().items, hasLength(2));
      expect(state().total, 4);
      expect(state().nextCursor, 'c2');
      expect(state().loading, isFalse);
      expect(state().error, isNull);
    });

    test('loadMore appends and stops when the cursor runs out', () async {
      client.pages
        ..add(
          (cursor, query) => _page([_item(1), _item(2)], next: 'c2', total: 3),
        )
        ..add((cursor, query) => _page([_item(3)], total: 3));

      await notifier().loadFirst();
      await notifier().loadMore();

      expect(state().items.map((i) => i.id), [1, 2, 3]);
      expect(state().nextCursor, isNull);
      expect(state().hasMore, isFalse);

      // A third call must not hit the network.
      final calls = client.calls.length;
      await notifier().loadMore();
      expect(client.calls, hasLength(calls));
    });

    test('a short page (null cursor) does not leave a stale cursor', () async {
      client.pages.add(
        (cursor, query) => _page([_item(1)], next: 'c2', total: 2),
      );
      client.pages.add((cursor, query) => _page([_item(2)], total: 2));

      await notifier().loadFirst();
      await notifier().loadMore();

      expect(state().nextCursor, isNull);
    });

    test('setQuery debounces and restarts from the first page', () async {
      client.pages
        ..add((cursor, query) => _page([_item(1)], next: 'c2', total: 2))
        ..add((cursor, query) => _page([_item(9)], total: 1));

      await notifier().loadFirst();
      notifier().setQuery('beatles');
      expect(client.calls, hasLength(1), reason: 'still inside the debounce');

      await Future<void>.delayed(const Duration(milliseconds: 350));
      await pumpEventQueue();

      expect(client.calls, hasLength(2));
      expect(client.calls.last.query, 'beatles');
      expect(client.calls.last.cursor, isNull);
      expect(state().items.single.id, 9);
      expect(state().query, 'beatles');
    });

    test('a capability failure maps to the exact §9 copy', () async {
      client.error = const ConnectProtocolException(
        'This PC does not offer library browsing.',
      );

      await notifier().loadFirst();

      expect(
        state().error,
        'Update Spotilark on the host to browse its library.',
      );
      expect(state().items, isEmpty);
    });

    test('a timeout keeps the timeout copy', () async {
      client.error = TimeoutException('Your PC took too long to answer.');

      await notifier().loadFirst();

      expect(state().error, 'The host took too long to answer.');
    });

    test('retry re-runs the first page after a failure', () async {
      client.error = const ConnectProtocolException('boom');
      await notifier().loadFirst();
      expect(state().error, isNotNull);

      client.error = null;
      client.pages.add((cursor, query) => _page([_item(1)], total: 1));
      await notifier().retry();

      expect(state().error, isNull);
      expect(state().items.single.id, 1);
    });
  });

  group('fetchLibraryPage', () {
    late ProviderContainer container;
    late _ClientTransport transport;
    late ConnectClientController controller;

    setUp(() async {
      container = ProviderContainer(
        overrides: [
          connectStoreProvider.overrideWithValue(_MemoryConnectStore()),
          connectClientTransportFactoryProvider.overrideWithValue(() {
            transport = _ClientTransport();
            return transport;
          }),
          connectDeviceNameProvider.overrideWithValue('Pixel'),
          connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 28)),
          connectLanProbeProvider.overrideWithValue((_, _) async => true),
          connectApprovalPollIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 10),
          ),
          connectApprovalTimeoutProvider.overrideWithValue(
            const Duration(seconds: 5),
          ),
        ],
      );
      transport = _ClientTransport();
      controller = container.read(connectClientProvider.notifier);
    });

    tearDown(() => container.dispose());

    Future<void> connect() async {
      await controller.pair(host: '192.168.1.20', port: 8787, code: '123456');
      await pumpEventQueue();
      transport.receive(
        const ConnectPairRequired(
          reason: 'pairingRequired',
          attemptsRemaining: connectMaxPairingAttempts,
        ),
      );
      await pumpEventQueue();
      transport.receive(
        const ConnectPaired(
          token: 'token-1',
          hostId: 'host-1',
          hostName: 'Studio PC',
        ),
      );
      transport.receive(
        const ConnectWelcome(
          hostId: 'host-1',
          hostName: 'Studio PC',
          capabilities: ConnectCapabilities.all,
        ),
      );
      await pumpEventQueue();
      expect(
        container.read(connectClientProvider).status,
        ConnectClientStatus.connected,
      );
    }

    test('resolves when a result with the matching id arrives', () async {
      await connect();

      final future = controller.fetchLibraryPage(limit: 2, query: 'a');
      await pumpEventQueue();

      final request = transport.messagesOfType<ConnectLibraryPage>().single;
      expect(request.limit, 2);
      expect(request.query, 'a');

      transport.receive(
        ConnectLibraryPageResult(
          requestId: request.requestId,
          total: 1,
          items: [_item(7)],
        ),
      );

      final result = await future;
      expect(result.items.single.id, 7);
      expect(result.total, 1);
    });

    test('a reply with an unknown id is ignored', () async {
      await connect();

      final future = controller.fetchLibraryPage(
        timeout: const Duration(seconds: 1),
      );
      await pumpEventQueue();
      final request = transport.messagesOfType<ConnectLibraryPage>().single;

      transport.receive(
        const ConnectLibraryPageResult(
          requestId: 'someone-else',
          total: 99,
          items: [],
        ),
      );
      await pumpEventQueue();
      var done = false;
      unawaited(future.then((_) => done = true, onError: (_) => done = true));
      await pumpEventQueue();
      expect(
        done,
        isFalse,
        reason: 'stale reply must not complete the request',
      );

      transport.receive(
        ConnectLibraryPageResult(
          requestId: request.requestId,
          total: 0,
          items: const [],
        ),
      );
      await future;
    });

    test(
      'a malformed result decodes to defaults instead of throwing',
      () async {
        await connect();

        final future = controller.fetchLibraryPage();
        await pumpEventQueue();
        final request = transport.messagesOfType<ConnectLibraryPage>().single;

        transport.receiveRaw({
          'v': connectProtocolVersion,
          'type': 'libraryPageResult',
          'payload': {
            'requestId': request.requestId,
            'total': 'many',
            'items': 'not-a-list',
          },
        });

        final result = await future;
        expect(result.total, 0);
        expect(result.items, isEmpty);
      },
    );

    test('a matching ConnectError rejects the request', () async {
      await connect();

      final future = controller.fetchLibraryPage();
      await pumpEventQueue();
      final request = transport.messagesOfType<ConnectLibraryPage>().single;

      transport.receive(
        ConnectError(
          code: 'error',
          message: 'nope',
          requestId: request.requestId,
        ),
      );

      await expectLater(
        future,
        throwsA(
          isA<ConnectProtocolException>().having(
            (e) => e.message,
            'message',
            'nope',
          ),
        ),
      );
    });

    test('asking an unpaired host fails before sending', () async {
      await expectLater(
        controller.fetchLibraryPage(),
        throwsA(isA<ConnectProtocolException>()),
      );
      expect(transport.messagesOfType<ConnectLibraryPage>(), isEmpty);
    });
  });

  group('RemoteLibraryPage', () {
    late ProviderContainer container;
    late _FakeClient client;

    Widget app() => UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RemoteLibraryPage()),
    );

    setUp(() {
      container = ProviderContainer(
        overrides: [connectClientProvider.overrideWith(_FakeClient.new)],
      );
      client = container.read(connectClientProvider.notifier) as _FakeClient;
    });

    tearDown(() => container.dispose());

    testWidgets('renders rows with a host badge', (tester) async {
      client.pages.add(
        (cursor, query) => _page([
          _item(1, title: 'First'),
          _item(2, title: 'Second'),
        ], total: 2),
      );

      await tester.pumpWidget(app());
      await tester.pump();
      await tester.pump();

      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      // Badge now shows host name (Test Host from _FakeClient.build)
      expect(find.text('Test Host'), findsNWidgets(2));
    });

    testWidgets('empty host library shows the §9 copy', (tester) async {
      client.pages.add((cursor, query) => _page(const [], total: 0));

      await tester.pumpWidget(app());
      await tester.pump();
      await tester.pump();

      expect(find.text('Library is empty.'), findsOneWidget);
    });

    testWidgets('failure shows the §9 copy and Retry recovers', (tester) async {
      client.error = const ConnectProtocolException('boom');

      await tester.pumpWidget(app());
      await tester.pump();
      await tester.pump();

      expect(find.text('Couldn\'t load the library.'), findsOneWidget);

      client.error = null;
      client.pages.add((cursor, query) => _page([_item(5)], total: 1));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Song 5'), findsOneWidget);
    });

    testWidgets('tapping a row starts remote playback on all platforms', (
      tester,
    ) async {
      client.pages.add((cursor, query) => _page([_item(3)], total: 1));

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await tester.pumpWidget(app());
        await tester.pump();
        await tester.pump();

        await tester.tap(find.text('Song 3'));
        await tester.pump();

        // No Android-only snackbar should appear
        expect(
          find.text('Playing from your PC works on Android for now.'),
          findsNothing,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}

// ── Fakes ────────────────────────────────────────────────────────────────────

ConnectLibraryPageResult _page(
  List<ConnectLibraryItem> items, {
  String? next,
  int total = 0,
}) => ConnectLibraryPageResult(
  requestId: 'ignored',
  total: total,
  nextCursor: next,
  items: items,
);

typedef _PageScript =
    ConnectLibraryPageResult Function(String? cursor, String query);

class _FakeClient extends ConnectClientController {
  final List<_PageScript> pages = [];
  final List<({String? cursor, String query})> calls = [];
  Object? error;

  @override
  ConnectClientState build() => const ConnectClientState(
    status: ConnectClientStatus.connected,
    capabilities: [ConnectCapabilities.remoteLibrary],
    hostName: 'Test Host',
  );

  @override
  Future<ConnectLibraryPageResult> fetchLibraryPage({
    String? cursor,
    int limit = 100,
    String query = '',
    Duration timeout = const Duration(seconds: 10),
  }) async {
    calls.add((cursor: cursor, query: query));
    final failure = error;
    if (failure != null) throw failure;
    if (pages.isEmpty) {
      return _page(const [], total: 0);
    }
    final script = pages.length > 1 ? pages.removeAt(0) : pages.single;
    return script(cursor, query);
  }
}

class _ClientTransport implements ConnectClientTransport {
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

  void receive(ConnectMessage message) => receiveRaw(message.toJson());

  void receiveRaw(Map<String, dynamic> json) {
    if (!_incoming.isClosed) _incoming.add(json);
  }

  List<T> messagesOfType<T extends ConnectMessage>() =>
      sent.map(ConnectMessage.decode).whereType<T>().toList(growable: false);
}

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
