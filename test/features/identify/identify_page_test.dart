/// Widget tests for the Identify page.
library;

import 'dart:async';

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
import 'package:spotilark/features/identify/data/identify_flow.dart';
import 'package:spotilark/features/identify/data/identify_providers.dart';
import 'package:spotilark/features/identify/presentation/identify_page.dart';
import 'package:spotilark/features/identify/data/recognition_history.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

/// Fake IdentifyFlow that allows external state control for testing.
class _FakeIdentifyFlow extends IdentifyFlow {
  _FakeIdentifyFlow({IdentifyState? initialState})
    : _testState =
          initialState ?? const IdentifyState(status: IdentifyStatus.idle);

  IdentifyState _testState;
  bool startCalled = false;
  bool cancelCalled = false;
  bool resetCalled = false;

  @override
  IdentifyState build() {
    ref.onDispose(() {});
    return _testState;
  }

  void setTestState(IdentifyState state) {
    _testState = state;
    this.state = state;
  }

  @override
  Future<void> start() async {
    startCalled = true;
  }

  @override
  void cancel() {
    cancelCalled = true;
  }

  @override
  void reset() {
    resetCalled = true;
  }
}

/// Fake ConnectClientController that allows external state control for testing.
class _FakeConnectClientController extends ConnectClientController {
  _FakeConnectClientController({ConnectClientState? initialState})
    : _testState = initialState ?? const ConnectClientState();

  ConnectClientState _testState;

  /// The last trackRef passed to [playTrackOnHost], for assertions.
  Map<String, dynamic>? lastTrackRef;

  @override
  ConnectClientState build() {
    ref.onDispose(() {});
    return _testState;
  }

  @override
  Future<bool> playTrackOnHost({
    required Map<String, dynamic> trackRef,
    String quality = 'balanced128',
  }) async {
    lastTrackRef = trackRef;
    return true;
  }

  void setTestState(ConnectClientState state) {
    _testState = state;
    this.state = state;
  }
}

GoRouter _testIdentifyRouter() {
  return GoRouter(
    initialLocation: '/identify',
    routes: [
      GoRoute(
        path: '/identify',
        name: IdentifyPage.routeName,
        builder: (_, _) => const IdentifyPage(),
      ),
      GoRoute(
        path: '/search',
        name: 'search',
        builder: (_, state) => _TestScreen(
          label: 'Search: ${state.uri.queryParameters['q'] ?? ''}',
        ),
      ),
      GoRoute(
        path: '/media/:id',
        name: 'media-info',
        builder: (_, state) =>
            _TestScreen(label: 'Media Info: ${state.pathParameters['id']}'),
      ),
    ],
  );
}

Widget buildIdentifyTestWidget({
  required AppDatabase database,
  IdentifyState? initialState,
  ConnectClientState? initialClientState,
  _FakeIdentifyFlow? flow,
  _FakeConnectClientController? client,
}) {
  final testFlow = flow ?? _FakeIdentifyFlow(initialState: initialState);
  final testClient =
      client ?? _FakeConnectClientController(initialState: initialClientState);

  return ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(database),
      identifyFlowProvider.overrideWith(() => testFlow),
      connectClientProvider.overrideWith(() => testClient),
      // Fake media extractor so Play on PC's direct-URL resolution
      // falls through to the youtube fallback in tests.
      mediaExtractorProvider.overrideWithValue(const _FakeMediaExtractor()),
    ],
    child: MaterialApp.router(routerConfig: _testIdentifyRouter()),
  );
}

/// Fake media extractor that returns no playable streams, so the host falls
/// back to the youtube path in tests.
class _FakeMediaExtractor implements MediaExtractor {
  const _FakeMediaExtractor();

  @override
  Future<MediaExtraction> extract(String videoId) async {
    return MediaExtraction(
      videoId: videoId,
      title: '',
      fetchedAt: DateTime.now(),
      audioStreams: const [],
      videoStreams: const [],
    );
  }
}

void main() {
  group('IdentifyPage', () {
    late AppDatabase testDb;

    setUp(() {
      testDb = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await testDb.close();
    });

    testWidgets('shows idle view with start button', (tester) async {
      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(status: IdentifyStatus.idle),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Hold your phone near the music'), findsOneWidget);
      expect(find.text('Start listening'), findsOneWidget);
      expect(find.byIcon(Icons.mic), findsOneWidget);
    });

    testWidgets('tapping Start listening calls flow.start()', (tester) async {
      final testFlow = _FakeIdentifyFlow(
        initialState: const IdentifyState(status: IdentifyStatus.idle),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(database: testDb, flow: testFlow),
      );

      await tester.tap(find.text('Start listening'));
      await tester.pumpAndSettle();

      expect(testFlow.startCalled, isTrue);
    });

    testWidgets('shows recording view with elapsed and cancel', (tester) async {
      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.recording,
            elapsed: Duration(seconds: 3),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Listening…'), findsOneWidget);
      expect(find.text('3 s / 10 s'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('tapping Cancel during recording calls flow.cancel()', (
      tester,
    ) async {
      final testFlow = _FakeIdentifyFlow(
        initialState: const IdentifyState(
          status: IdentifyStatus.recording,
          elapsed: Duration(seconds: 2),
        ),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(database: testDb, flow: testFlow),
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(testFlow.cancelCalled, isTrue);
    });

    testWidgets('shows sending view with spinner and cancel', (tester) async {
      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(status: IdentifyStatus.sending),
        ),
      );

      // Use pump instead of pumpAndSettle to avoid infinite animation from CircularProgressIndicator
      await tester.pump();

      expect(find.text('Asking your PC…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('shows done view with result card and actions', (tester) async {
      const result = RecognitionSuccess(
        key: 'test-key',
        title: 'Test Song',
        artist: 'Test Artist',
        album: 'Test Album',
        artworkUrl: 'https://example.com/art.jpg',
        score: 0.87,
        matchedTrackId: 42,
      );

      final now = DateTime.now();
      final pairedAt = DateTime(now.year, now.month, now.day);

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.done,
            result: result,
          ),
          initialClientState: ConnectClientState(
            status: ConnectClientStatus.connected,
            capabilities: [
              ConnectCapabilities.playOnHost,
              ConnectCapabilities.remoteLibrary,
              ConnectCapabilities.recognize,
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

      // Result card
      expect(find.text('Test Song'), findsOneWidget);
      expect(find.text('Test Artist'), findsOneWidget);
      expect(find.text('Test Album'), findsOneWidget);
      expect(find.text('(87% match)'), findsOneWidget);

      // Actions
      expect(find.text('Find on YouTube'), findsOneWidget);
      // Play on phone is always offered; without a Shazam video id it falls
      // back to a YouTube search.
      expect(find.text('Play on phone'), findsOneWidget);
      // matchedTrackId is the PC's library id, so it cannot address this phone.
      expect(find.text('Open track'), findsNothing);
      expect(find.text('Listen again'), findsOneWidget);
    });

    testWidgets('Play on PC sends the Shazam YouTube video id when present', (
      tester,
    ) async {
      const result = RecognitionSuccess(
        key: 'test-key',
        title: 'Location 58 (feat. AJAY & Mr Right)',
        artist: 'BURUKLYN BOYZ',
        album: '',
        score: 0.9,
        youtubeVideoId: 'L4jNLQLB3Oc',
      );
      final client = _FakeConnectClientController(
        initialState: const ConnectClientState(
          status: ConnectClientStatus.connected,
          capabilities: [ConnectCapabilities.playLocalTrack],
        ),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.done,
            result: result,
          ),
          client: client,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Play on PC'), findsOneWidget);
      await tester.tap(find.text('Play on PC'));
      await tester.pumpAndSettle();

      expect(client.lastTrackRef?['kind'], 'youtube');
      expect(client.lastTrackRef?['id'], 'L4jNLQLB3Oc');
      expect(client.lastTrackRef?['artist'], 'BURUKLYN BOYZ');
      expect(
        client.lastTrackRef?['query'],
        'BURUKLYN BOYZ Location 58 (feat. AJAY & Mr Right)',
      );
    });

    testWidgets('Play on PC searches when Shazam has no YouTube video', (
      tester,
    ) async {
      const result = RecognitionSuccess(
        key: 'test-key',
        title: 'Narcotics',
        artist: 'Sinorix',
        album: '',
        score: 0.9,
      );
      final client = _FakeConnectClientController(
        initialState: const ConnectClientState(
          status: ConnectClientStatus.connected,
          capabilities: [ConnectCapabilities.playLocalTrack],
        ),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.done,
            result: result,
          ),
          client: client,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play on PC'));
      await tester.pumpAndSettle();

      expect(client.lastTrackRef?['kind'], 'youtube-search');
      expect(client.lastTrackRef?['artist'], 'Sinorix');
      expect(client.lastTrackRef?['title'], 'Narcotics');
    });

    testWidgets('done view omits album when empty', (tester) async {
      const result = RecognitionSuccess(
        key: 'test-key',
        title: 'Test Song',
        artist: 'Test Artist',
        album: '',
        artworkUrl: null,
        score: 0.5,
        matchedTrackId: null,
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.done,
            result: result,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Test Song'), findsOneWidget);
      expect(find.text('Test Artist'), findsOneWidget);
      expect(find.text('Test Album'), findsNothing);
      expect(find.text('(50% match)'), findsOneWidget);
      expect(find.text('Find on YouTube'), findsOneWidget);
    });

    testWidgets('done view omits match percentage when score is 0', (
      tester,
    ) async {
      const result = RecognitionSuccess(
        key: 'test-key',
        title: 'Test Song',
        artist: 'Test Artist',
        album: 'Test Album',
        artworkUrl: null,
        score: 0.0,
        matchedTrackId: 1,
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.done,
            result: result,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('(0% match)'), findsNothing);
    });

    testWidgets('shows error view with exact error copy and try again', (
      tester,
    ) async {
      const errorText =
          'Couldn\'t identify this. Try again closer to the speaker.';

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(
            status: IdentifyStatus.error,
            error: errorText,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text(errorText), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('tapping Try again calls flow.start()', (tester) async {
      final testFlow = _FakeIdentifyFlow(
        initialState: const IdentifyState(
          status: IdentifyStatus.error,
          error: 'Some error',
        ),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(database: testDb, flow: testFlow),
      );

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(testFlow.startCalled, isTrue);
    });

    testWidgets('recent recognitions list shows records and tap opens dialog', (
      tester,
    ) async {
      // Insert test records
      await testDb.insertRecognition(
        RecognitionRecord(
          shazamKey: 'key1',
          title: 'Song One',
          artist: 'Artist One',
          album: 'Album One',
          artworkUrl: null,
          score: 0.9,
          matchedTrackId: 1,
          deviceLabel: 'Phone',
          clipMs: 5000,
          createdAtMs: DateTime(2024, 1, 15, 10, 30).millisecondsSinceEpoch,
        ),
      );
      await testDb.insertRecognition(
        RecognitionRecord(
          shazamKey: 'key2',
          title: 'Song Two',
          artist: 'Artist Two',
          album: '',
          artworkUrl: null,
          score: 0.8,
          matchedTrackId: null,
          deviceLabel: 'Phone',
          clipMs: 4000,
          createdAtMs: DateTime(2024, 1, 14, 8, 15).millisecondsSinceEpoch,
        ),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(status: IdentifyStatus.idle),
        ),
      );

      await tester.pumpAndSettle();

      // List shows newest first
      expect(find.text('Song One'), findsOneWidget);
      expect(find.text('Song Two'), findsOneWidget);
      expect(find.text('Artist One'), findsOneWidget);
      expect(find.text('2024-01-15 10:30'), findsOneWidget);

      // Tap first item opens dialog - find the list tile, not the dialog title
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();

      // In the dialog, find widgets by their specific location
      expect(find.text('Song One'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Artist One'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Album One'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('90%'),
        ),
        findsOneWidget,
      );
      expect(find.text('Close'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('clear history button shows confirm dialog and clears list', (
      tester,
    ) async {
      await testDb.insertRecognition(
        RecognitionRecord(
          shazamKey: 'key1',
          title: 'Song One',
          artist: 'Artist One',
          album: 'Album One',
          artworkUrl: null,
          score: 0.9,
          matchedTrackId: null,
          deviceLabel: 'Phone',
          clipMs: 5000,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      await tester.pumpWidget(
        buildIdentifyTestWidget(
          database: testDb,
          initialState: const IdentifyState(status: IdentifyStatus.idle),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Song One'), findsOneWidget);

      // Tap Clear
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      // Confirm dialog
      expect(find.text('Clear history?'), findsOneWidget);
      await tester.tap(find.text('Clear').last); // The confirm button
      await tester.pumpAndSettle();

      // List should be empty now
      expect(find.text('No recognitions yet'), findsOneWidget);
    });

    testWidgets('history reloads when flow transitions to done', (
      tester,
    ) async {
      // Create a fake flow for this test so we can mutate it during the test
      final testFlow = _FakeIdentifyFlow(
        initialState: const IdentifyState(status: IdentifyStatus.idle),
      );
      final testClient = _FakeConnectClientController();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(testDb),
            identifyFlowProvider.overrideWith(() => testFlow),
            connectClientProvider.overrideWith(() => testClient),
          ],
          child: MaterialApp.router(routerConfig: _testIdentifyRouter()),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('No recognitions yet'), findsOneWidget);

      // Add a record directly to DB
      await testDb.insertRecognition(
        RecognitionRecord(
          shazamKey: 'key-new',
          title: 'New Song',
          artist: 'New Artist',
          album: '',
          artworkUrl: null,
          score: 0.95,
          matchedTrackId: null,
          deviceLabel: 'Phone',
          clipMs: 3000,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      // Simulate flow transition to done
      testFlow.setTestState(
        const IdentifyState(
          status: IdentifyStatus.done,
          result: RecognitionSuccess(
            key: 'key-new',
            title: 'New Song',
            artist: 'New Artist',
            album: '',
            artworkUrl: null,
            score: 0.95,
            matchedTrackId: null,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Should find "New Song" in both the result card and the history list
      expect(find.text('New Song'), findsWidgets);
    });
  });
}

class _TestScreen extends StatelessWidget {
  const _TestScreen({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(label)));
}
