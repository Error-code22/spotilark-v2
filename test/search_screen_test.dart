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
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

late AppDatabase db;
late _FakeHandler _handler;
late _FakeOnlineSearch _onlineSearch;
late _FakeExtractor _extractor;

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

class _FakeOnlineSearch implements OnlineSearch {
  _FakeOnlineSearch(this.results);

  final List<OnlineTrack> results;
  int calls = 0;

  @override
  Future<List<OnlineTrack>> search(String query) async {
    calls++;
    return results;
  }
}

class _FakeExtractor implements MediaExtractor {
  _FakeExtractor(this.result);

  final MediaExtraction result;

  @override
  Future<MediaExtraction> extract(String videoId) async => result;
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
        onlineSearchProvider.overrideWithValue(_onlineSearch),
        streamResolverProvider.overrideWithValue(StreamResolver(_extractor)),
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
    _onlineSearch = _FakeOnlineSearch(const [
      OnlineTrack(
        videoId: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up (Official Video)',
        uploader: 'Rick Astley',
        duration: Duration(seconds: 213),
      ),
    ]);
    _extractor = _FakeExtractor(
      MediaExtraction(
        videoId: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up',
        uploader: 'Rick Astley',
        duration: const Duration(seconds: 213),
        thumbnailUrl: 'https://img.test/thumb.jpg',
        fetchedAt: DateTime(2026, 1, 1),
        audioStreams: const [
          MediaStream(
            url: 'https://cdn.test/audio.m4a',
            hasAudio: true,
            hasVideo: false,
            mimeType: 'audio/mp4',
            codec: 'mp4a.40.2',
            bitrateKbps: 128,
          ),
        ],
      ),
    );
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

  testWidgets('YouTube source searches online and plays the tapped result', (
    tester,
  ) async {
    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    expect(find.text('Search YouTube'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'rick');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(_onlineSearch.calls, 1);
    expect(
      find.text('Never Gonna Give You Up (Official Video)'),
      findsOneWidget,
    );
    expect(find.textContaining('Rick Astley'), findsOneWidget);

    await tester.tap(find.text('Never Gonna Give You Up (Official Video)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play as audio (MP3)'));
    await tester.pumpAndSettle();

    expect(_handler.queues, hasLength(1));
    final item = _handler.queues.single.single;
    expect(item.id, 'youtube:dQw4w9WgXcQ');
    expect(item.title, 'Never Gonna Give You Up');
    expect(item.extras?['streamUrl'], 'https://cdn.test/audio.m4a');

    await _closeDb(tester);
  });

  testWidgets('YouTube result ellipsis opens actions and adds to a playlist', (
    tester,
  ) async {
    db = await _seededDb();
    await db.createPlaylist('Road trip');
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'rick');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Play audio'), findsOneWidget);
    expect(find.text('Add to playlist'), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);

    await tester.tap(find.text('Add to playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Road trip'), findsOneWidget);

    await tester.tap(find.text('Road trip'));
    await tester.pumpAndSettle();
    expect(find.text('Added to Road trip'), findsOneWidget);

    await _closeDb(tester);
  });
}
