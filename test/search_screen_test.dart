// M8f — local search end to end: the head magnifier pushes /search, the field
// filters the loaded library, and tapping a result plays the RESULTS list.
// Harness mirrors main_screen_test.dart: mocked MediaStore channel (unmocked
// platform messages never resolve under fakeAsync), real in-memory drift DB,
// fake playback handler, fake `spotilark/system` so no dialogs are involved.
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/platform/system_channel.dart';
import 'package:spotilark/core/platform/system_providers.dart';
import 'package:spotilark/core/router/app_router.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/search/presentation/search_screen.dart';

late AppDatabase db;
late _FakeHandler _handler;

/// Records what the UI asked playback to do.
class _FakeHandler implements PlaybackHandler {
  final queues = <List<MediaItem>>[];
  final starts = <int>[];

  @override
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    queues.add(items);
    starts.add(startIndex);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Granted notifications: the prompt never opens a dialog in this harness.
class _GrantedSystem extends SystemChannel {
  const _GrantedSystem();

  @override
  Future<bool> notificationsGranted() async => true;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => true;
}

Map<String, Object?> _row(
  int id,
  String title,
  String artist,
  String album,
  int albumId,
) {
  return {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'albumId': albumId,
    'durationMs': 200000,
    'dateAddedSec': 0,
    'folderPath': '/music',
    'fileName': '$title.mp3',
    'isHidden': false,
  };
}

void _mockMediaStore(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('spotilark/media_store'),
    (call) async {
      switch (call.method) {
        case 'hasAudioPermission':
        case 'requestAudioPermission':
          return true;
        case 'hasVideoPermission':
        case 'requestVideoPermission':
          return false;
        case 'scanAudio':
          return [
            _row(1, 'Bohemian Rhapsody', 'Queen', 'Jazz', 11),
            _row(2, 'Dancing Queen', 'ABBA', 'Gold', 22),
            _row(3, 'Killer Queen', 'Queen', 'Sheer Heart Attack', 33),
          ];
        case 'scanVideo':
          return <Object?>[];
        case 'albumArt':
        case 'videoThumb':
          return null;
      }
      return null;
    },
  );
}

Future<AppDatabase> _seededDb() async {
  final seeded = AppDatabase.forTesting(NativeDatabase.memory());
  await seeded.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Bohemian Rhapsody',
      artist: const Value('Queen'),
      album: const Value('Jazz'),
      albumId: const Value(11),
    ),
    TracksCompanion.insert(
      id: const Value(2),
      title: 'Dancing Queen',
      artist: const Value('ABBA'),
      album: const Value('Gold'),
      albumId: const Value(22),
    ),
    TracksCompanion.insert(
      id: const Value(3),
      title: 'Killer Queen',
      artist: const Value('Queen'),
      album: const Value('Sheer Heart Attack'),
      albumId: const Value(33),
    ),
  ]);
  return seeded;
}

Future<void> _pumpApp(WidgetTester tester, AppDatabase seeded) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(seeded),
        audioHandlerProvider.overrideWithValue(_handler),
        mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
        playbackStateProvider.overrideWith(
          (ref) => Stream<PlaybackState>.value(PlaybackState()),
        ),
        systemChannelProvider.overrideWithValue(const _GrantedSystem()),
      ],
      child: Consumer(
        builder: (context, ref, _) =>
            MaterialApp.router(routerConfig: ref.watch(appRouterProvider)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Unmount, then close with fake time advanced (drift stream-cache timers).
Future<void> _closeDb(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  setUp(() {
    _handler = _FakeHandler();
  });

  testWidgets(
    'head magnifier opens search; filtering is live; a tap plays the results',
    (tester) async {
      db = await _seededDb();
      _mockMediaStore(tester);
      await _pumpApp(tester, db);

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      expect(find.byType(SearchScreen), findsOneWidget);
      expect(find.text('Search your library'), findsOneWidget);

      // 'queen' hits two titles and one artist.
      await tester.enterText(find.byType(TextField), 'queen');
      await tester.pumpAndSettle();
      expect(find.text('Bohemian Rhapsody'), findsOneWidget);
      expect(find.text('Dancing Queen'), findsOneWidget);
      expect(find.text('Killer Queen'), findsOneWidget);

      // Narrow to ABBA.
      await tester.enterText(find.byType(TextField), 'abba');
      await tester.pumpAndSettle();
      expect(find.text('Dancing Queen'), findsOneWidget);
      expect(find.text('Bohemian Rhapsody'), findsNothing);

      await tester.tap(find.text('Dancing Queen'));
      await tester.pump();
      expect(_handler.queues, hasLength(1));
      expect(_handler.queues.single.single.title, 'Dancing Queen');
      expect(_handler.starts.single, 0);

      await _closeDb(tester);
    },
  );

  testWidgets('multi-token queries AND across fields; misses say so', (
    tester,
  ) async {
    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();

    // 'queen' (artist) + 'sheer' (album) → only Killer Queen.
    await tester.enterText(find.byType(TextField), 'queen sheer');
    await tester.pumpAndSettle();
    expect(find.text('Killer Queen'), findsOneWidget);
    expect(find.text('Dancing Queen'), findsNothing);
    expect(find.text('Bohemian Rhapsody'), findsNothing);

    await tester.enterText(find.byType(TextField), 'queen nowhere');
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    expect(find.text('Nothing for "queen nowhere".'), findsOneWidget);

    // Clearing returns to the hint state.
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Search your library'), findsOneWidget);

    await _closeDb(tester);
  });
}
