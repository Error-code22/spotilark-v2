/// Widget tests for the Identify entry on the Connect screen.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/presentation/connect_screen.dart';
import 'package:spotilark/features/identify/data/identify_flow.dart';
import 'package:spotilark/features/identify/data/identify_providers.dart';

/// Fake ConnectClientController that allows external state control for testing.
class _FakeConnectClientController extends ConnectClientController {
  _FakeConnectClientController({ConnectClientState? initialState})
    : _testState = initialState ?? const ConnectClientState();

  ConnectClientState _testState;

  @override
  ConnectClientState build() {
    ref.onDispose(() {});
    return _testState;
  }

  void setTestState(ConnectClientState state) {
    _testState = state;
    this.state = state;
  }
}

/// Fake IdentifyFlow that allows external state control for testing.
class _FakeIdentifyFlow extends IdentifyFlow {
  _FakeIdentifyFlow({IdentifyState? initialState})
    : _testState =
          initialState ?? const IdentifyState(status: IdentifyStatus.idle);

  IdentifyState _testState;

  @override
  IdentifyState build() {
    ref.onDispose(() {});
    return _testState;
  }

  void setTestState(IdentifyState state) {
    _testState = state;
    this.state = state;
  }
}

GoRouter _testConnectRouter() {
  return GoRouter(
    initialLocation: '/settings/connect',
    routes: [
      GoRoute(
        path: '/settings/connect',
        name: 'settings-connect',
        builder: (_, _) => const ConnectScreen(mode: ConnectMode.client),
      ),
      GoRoute(
        path: '/identify',
        name: 'identify',
        builder: (_, _) => const _TestScreen(label: 'Identify Page'),
      ),
    ],
  );
}

Widget buildConnectTestWidget({
  required AppDatabase database,
  ConnectClientState? initialClientState,
  _FakeConnectClientController? client,
  _FakeIdentifyFlow? flow,
}) {
  final testClient =
      client ?? _FakeConnectClientController(initialState: initialClientState);
  final testFlow = flow ?? _FakeIdentifyFlow();

  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(database),
      connectClientProvider.overrideWith(() => testClient),
      identifyFlowProvider.overrideWith(() => testFlow),
    ],
    child: MaterialApp.router(routerConfig: _testConnectRouter()),
  );
}

void main() {
  group('ConnectScreen Identify entry', () {
    late AppDatabase testDb;

    setUp(() {
      testDb = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await testDb.close();
    });

    testWidgets(
      'Identify entry is hidden when canRecognize is false (not connected)',
      (tester) async {
        await tester.pumpWidget(
          buildConnectTestWidget(
            database: testDb,
            initialClientState: const ConnectClientState(
              status: ConnectClientStatus.idle,
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Identify'), findsNothing);
        expect(find.text('Identify a song'), findsNothing);
      },
    );

    testWidgets('Identify entry is hidden when connected over relay', (
      tester,
    ) async {
      final now = DateTime.now();
      final pairedAt = DateTime(now.year, now.month, now.day);

      await tester.pumpWidget(
        buildConnectTestWidget(
          database: testDb,
          initialClientState: ConnectClientState(
            status: ConnectClientStatus.connected,
            route: ConnectClientRoute.relay,
            capabilities: [ConnectCapabilities.recognize],
            pairing: ConnectClientPairing(
              hostId: 'test',
              hostName: 'Test PC',
              hostAddress: '192.168.1.1',
              port: 8787,
              token: 'token',
              pairedAt: pairedAt,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Identify'), findsNothing);
      expect(find.text('Identify a song'), findsNothing);
    });

    testWidgets(
      'Identify entry is hidden when host lacks recognize capability',
      (tester) async {
        final now = DateTime.now();
        final pairedAt = DateTime(now.year, now.month, now.day);

        await tester.pumpWidget(
          buildConnectTestWidget(
            database: testDb,
            initialClientState: ConnectClientState(
              status: ConnectClientStatus.connected,
              route: ConnectClientRoute.local,
              capabilities: [ConnectCapabilities.playOnHost], // no recognize
              pairing: ConnectClientPairing(
                hostId: 'test',
                hostName: 'Test PC',
                hostAddress: '192.168.1.1',
                port: 8787,
                token: 'token',
                pairedAt: pairedAt,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Identify'), findsNothing);
        expect(find.text('Identify a song'), findsNothing);
      },
    );

    testWidgets('Identify entry is shown when canRecognize is true', (
      tester,
    ) async {
      final now = DateTime.now();
      final pairedAt = DateTime(now.year, now.month, now.day);

      await tester.pumpWidget(
        buildConnectTestWidget(
          database: testDb,
          initialClientState: ConnectClientState(
            status: ConnectClientStatus.connected,
            route: ConnectClientRoute.local,
            capabilities: [
              ConnectCapabilities.recognize,
              ConnectCapabilities.playOnHost,
            ],
            pairing: ConnectClientPairing(
              hostId: 'test',
              hostName: 'Test PC',
              hostAddress: '192.168.1.1',
              port: 8787,
              token: 'token',
              pairedAt: pairedAt,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Identify'), findsOneWidget);
      expect(find.text('Identify a song'), findsOneWidget);
      expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
    });

    testWidgets('tapping Identify a song navigates to Identify page', (
      tester,
    ) async {
      final now = DateTime.now();
      final pairedAt = DateTime(now.year, now.month, now.day);

      await tester.pumpWidget(
        buildConnectTestWidget(
          database: testDb,
          initialClientState: ConnectClientState(
            status: ConnectClientStatus.connected,
            route: ConnectClientRoute.local,
            capabilities: [ConnectCapabilities.recognize],
            pairing: ConnectClientPairing(
              hostId: 'test',
              hostName: 'Test PC',
              hostAddress: '192.168.1.1',
              port: 8787,
              token: 'token',
              pairedAt: pairedAt,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Identify a song'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Identify a song'));
      await tester.pumpAndSettle();

      expect(find.text('Identify Page'), findsOneWidget);
    });

    testWidgets(
      'Identify entry appears below Remote library when both are visible',
      (tester) async {
        final now = DateTime.now();
        final pairedAt = DateTime(now.year, now.month, now.day);

        await tester.pumpWidget(
          buildConnectTestWidget(
            database: testDb,
            initialClientState: ConnectClientState(
              status: ConnectClientStatus.connected,
              route: ConnectClientRoute.local,
              capabilities: [
                ConnectCapabilities.recognize,
                ConnectCapabilities.remoteLibrary,
                ConnectCapabilities.playOnHost,
              ],
              pairing: ConnectClientPairing(
                hostId: 'test',
                hostName: 'Test PC',
                hostAddress: '192.168.1.1',
                port: 8787,
                token: 'token',
                pairedAt: pairedAt,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // Both should be visible
        expect(find.text('Remote library'), findsOneWidget);
        expect(find.text('Browse PC library'), findsOneWidget);
        expect(find.text('Identify'), findsOneWidget);
        expect(find.text('Identify a song'), findsOneWidget);

        // Verify order: Remote library comes before Identify
        final remoteLibraryFinder = find.text('Remote library');
        final identifyFinder = find.text('Identify');

        final remoteLibraryRenderObject =
            tester.renderObject(remoteLibraryFinder) as RenderBox;
        final identifyRenderObject =
            tester.renderObject(identifyFinder) as RenderBox;

        // Remote library should be above Identify in the scroll view
        expect(
          remoteLibraryRenderObject.localToGlobal(Offset.zero).dy,
          lessThan(identifyRenderObject.localToGlobal(Offset.zero).dy),
        );
      },
    );
  });
}

class _TestScreen extends StatelessWidget {
  const _TestScreen({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(label)));
}
