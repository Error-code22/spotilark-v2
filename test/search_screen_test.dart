// M8f — unified hybrid search: one query field, local results instantly,
// YouTube results appear inline below after debounce. No mode switch.
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/platform/system_channel.dart';
import 'package:spotilark/core/platform/system_providers.dart'
    show systemChannelProvider;
import 'package:spotilark/core/router/app_router.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/identify/data/identify_flow.dart';
import 'package:spotilark/features/identify/data/identify_providers.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';
import 'package:spotilark/features/search/presentation/search_screen.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';

import 'package:spotilark/features/library/data/library_providers.dart'
    show libraryScannerProvider, playlistControllerProvider, PlaylistController;
import 'package:spotilark/features/streaming/media_availability.dart'
    show OnlineStatusController, OnlineStatus, onlineStatusProvider;
import 'package:spotilark/features/streaming/online_playlist.dart';
import 'package:spotilark/features/streaming/spotify_playlist.dart';
import 'package:spotilark/features/streaming/spotify_url_importer.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart'
    show
        onlineSearchProvider,
        streamResolverProvider,
        onlinePlaylistImporterProvider,
        spotifyPlaylistImporterProvider;

import 'support/fake_library_scanner.dart';

late AppDatabase db;
late _FakeHandler _handler;
late OnlineSearch _onlineSearch;
late _FakeOnlineSearch _fakeOnlineSearch; // For call counting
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
    // Only the Rick Astley queries have online results; anything else lets
    // tests exercise the "nothing anywhere" state without a live network.
    return query.toLowerCase().contains('rick') ? results : const [];
  }
}

class _FakeExtractor implements MediaExtractor {
  _FakeExtractor(this.result);

  final MediaExtraction result;

  @override
  Future<MediaExtraction> extract(String videoId) async => result;
}

/// Identify flow frozen on a finished state, standing in for the previous
/// search session's shared result.
class _StaleIdentifyFlow extends IdentifyFlow {
  _StaleIdentifyFlow(IdentifyState state) : _state = state;

  IdentifyState _state;
  bool resetCalled = false;

  @override
  IdentifyState build() => _state;

  @override
  void reset() {
    resetCalled = true;
    _state = const IdentifyState(status: IdentifyStatus.idle);
    state = _state;
  }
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

Future<void> _pumpApp(
  WidgetTester tester,
  AppDatabase seeded, {
  List<Override> extraOverrides = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...extraOverrides,
        databaseProvider.overrideWithValue(seeded),
        // The scanner is the platform seam: injecting it keeps the test
        // hermetic on every platform (no real music folder is walked).
        libraryScannerProvider.overrideWithValue(
          scannerFromMaps(
            audio: [
              _row(1, 'Bohemian Rhapsody', 'Queen', 'Jazz', 11),
              _row(2, 'Dancing Queen', 'ABBA', 'Gold', 22),
              _row(3, 'Killer Queen', 'Queen', 'Sheer Heart Attack', 33),
            ],
            videoPermission: false,
          ),
        ),
        audioHandlerProvider.overrideWithValue(_handler),
        mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
        playbackStateProvider.overrideWith(
          (ref) => Stream<PlaybackState>.value(PlaybackState()),
        ),
        systemChannelProvider.overrideWithValue(const _GrantedSystem()),
        onlineSearchProvider.overrideWithValue(_onlineSearch),
        streamResolverProvider.overrideWithValue(StreamResolver(_extractor)),
        onlineStatusProvider.overrideWith(() => _FakeOnlineStatusController()),
        onlinePlaylistImporterProvider.overrideWithValue(
          _FakePlaylistImporter(),
        ),
        spotifyPlaylistImporterProvider.overrideWithValue(
          _FakeSpotifyImporter(),
        ),
        playlistControllerProvider.overrideWithValue(_FakePlaylistController()),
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
    _fakeOnlineSearch = _FakeOnlineSearch(const [
      OnlineTrack(
        videoId: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up (Official Video)',
        uploader: 'Rick Astley',
        duration: Duration(seconds: 213),
      ),
    ]);
    _onlineSearch = _fakeOnlineSearch;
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
    'head magnifier opens search; local filtering is live; a tap plays the results',
    (tester) async {
      db = await _seededDb();
      _mockMediaStore(tester);
      await _pumpApp(tester, db);

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      expect(find.byType(SearchScreen), findsOneWidget);
      expect(find.text('Search everything'), findsOneWidget);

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

  testWidgets('a ?q= deep link searches YouTube at once', (tester) async {
    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    final context = tester.element(find.byType(Scaffold).first);
    GoRouter.of(context).go('/search?q=Rick%20Astley');
    await tester.pumpAndSettle();

    expect(find.byType(SearchScreen), findsOneWidget);
    // The field carries the query and the search ran without any typing.
    expect(find.widgetWithText(TextField, 'Rick Astley'), findsOneWidget);
    expect(_fakeOnlineSearch.calls, greaterThan(0));
    expect(
      find.text('Never Gonna Give You Up (Official Video)'),
      findsOneWidget,
    );

    await _closeDb(tester);
  });

  testWidgets(
    'a stale inline identify result does not follow you into search',
    (tester) async {
      db = await _seededDb();
      _mockMediaStore(tester);

      // Simulate a match that finished on a previous search visit: the flow is
      // app-global, so its `done` state survives the route.
      final flow = _StaleIdentifyFlow(
        const IdentifyState(
          status: IdentifyStatus.done,
          result: RecognitionSuccess(
            key: 'stale',
            title: 'Stale Song',
            artist: 'Stale Artist',
            album: '',
            score: 0.9,
            matchedTrackId: null,
          ),
        ),
      );
      await _pumpApp(
        tester,
        db,
        extraOverrides: [identifyFlowProvider.overrideWith(() => flow)],
      );

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      expect(find.byType(SearchScreen), findsOneWidget);
      expect(find.text('Stale Song'), findsNothing);
      expect(find.text('Search everything'), findsOneWidget);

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
    // Combined "no matches" message when both local and online are empty.
    expect(find.text('No matches'), findsOneWidget);
    expect(
      find.text('Nothing for "queen nowhere" in your library or on YouTube.'),
      findsOneWidget,
    );

    // Clearing returns to the hint state.
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('Search everything'), findsOneWidget);

    await _closeDb(tester);
  });

  testWidgets('YouTube results appear inline below local after debounce', (
    tester,
  ) async {
    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();

    // Type a query that matches local AND triggers online (min 2 chars).
    await tester.enterText(find.byType(TextField), 'rick');
    // Wait for debounce (450ms) + online search.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(_fakeOnlineSearch.calls, 1);

    // Local section header present (local has no 'rick' matches, so no local rows).
    // But "On YouTube" section header should be there.
    expect(find.text('On YouTube'), findsOneWidget);
    expect(
      find.text('Never Gonna Give You Up (Official Video)'),
      findsOneWidget,
    );
    expect(find.textContaining('Rick Astley'), findsOneWidget);

    await _closeDb(tester);
  });

  testWidgets('tapping online result opens format popup and plays audio', (
    tester,
  ) async {
    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'rick');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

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

  testWidgets('online result ellipsis opens actions and adds to a playlist', (
    tester,
  ) async {
    db = await _seededDb();
    await db.createPlaylist('Road trip');
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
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

  testWidgets('More from the uploader opens a targeted search', (tester) async {
    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'rick');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More from Rick Astley'));
    await tester.pumpAndSettle();

    // A fresh search screen, already carrying the uploader's name.
    expect(find.widgetWithText(TextField, 'Rick Astley'), findsOneWidget);
    expect(
      find.text('Never Gonna Give You Up (Official Video)'),
      findsOneWidget,
    );

    await _closeDb(tester);
  });

  testWidgets(
    'import playlist and paste link buttons always visible in AppBar',
    (tester) async {
      db = await _seededDb();
      _mockMediaStore(tester);
      await _pumpApp(tester, db);

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      // Both buttons should be present without switching modes.
      expect(find.byTooltip('Import playlist'), findsOneWidget);
      expect(find.byTooltip('Play YouTube link'), findsOneWidget);

      await _closeDb(tester);
    },
  );

  testWidgets('online search errors show inline, local results remain', (
    tester,
  ) async {
    // Use a failing search for this test.
    _onlineSearch = _FakeOnlineSearchFailing();

    db = await _seededDb();
    _mockMediaStore(tester);
    await _pumpApp(tester, db);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'rick');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    // Local section should still render (empty in this case, but no error replacement).
    // Online section should show error inline with retry button.
    expect(find.text('On YouTube'), findsOneWidget);
    expect(find.text('YouTube is unreachable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await _closeDb(tester);
  });
}

/// Fake online search that always throws.
class _FakeOnlineSearchFailing implements OnlineSearch {
  int calls = 0;

  @override
  Future<List<OnlineTrack>> search(String query) async {
    calls++;
    throw OnlineSearchException('Network error', null);
  }
}

/// Fake playlist importer that returns a minimal playlist.
class _FakePlaylistImporter implements OnlinePlaylistImporter {
  @override
  Future<OnlinePlaylist> import(String url) async {
    return OnlinePlaylist(
      title: 'Test Playlist',
      sourceUrl: url,
      tracks: const [
        OnlineTrack(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test Track',
          uploader: 'Test Uploader',
          duration: Duration(seconds: 180),
        ),
      ],
    );
  }
}

/// Fake Spotify playlist importer backed by the shared embed importer
/// interface (all platforms).
class _FakeSpotifyImporter implements SpotifyPlaylistImporter {
  @override
  Future<ImportedPlaylist> importPlaylist(String url) async {
    return const ImportedPlaylist(
      title: 'Test Playlist',
      tracks: [
        SpotifyTrack(
          title: 'Test Spotify Track',
          artist: 'Test Artist',
          durationMs: 200000,
        ),
      ],
    );
  }
}

/// Fake playlist controller for import.
class _FakePlaylistController implements PlaylistController {
  int _nextId = 1;
  final bool _addOnlineResult = true;

  @override
  Future<int?> importOnlinePlaylist(OnlinePlaylist playlist) async {
    return _nextId++;
  }

  @override
  Future<int?> importLocalPlaylist({
    required String name,
    required List<PlaylistEntryDraft> entries,
  }) async => _nextId++;

  @override
  Future<int?> create(String name, {String? sourceUrl}) async => null;

  @override
  Future<void> rename(int id, String name) async {}

  @override
  Future<void> delete(int id) async {}

  @override
  Future<bool?> addTracks(int playlistId, List<int> trackIds) async => null;

  @override
  Future<bool?> addOnlineTrack(int playlistId, OnlineTrack track) async {
    return _addOnlineResult;
  }

  @override
  Future<void> removeEntry(int playlistId, int entryId) async {}

  @override
  Future<void> removeEntries(int playlistId, Iterable<int> entryIds) async {}

  @override
  Future<void> removeTrack(int playlistId, int trackId) async {}

  @override
  Future<void> reorderEntries(
    int playlistId,
    List<int> orderedEntryIds,
  ) async {}

  @override
  Future<void> reorder(int playlistId, List<int> orderedTrackIds) async {}

  @override
  Future<void> setCover(int playlistId, String? path) async {}
}

/// Fake online status controller for tests.
class _FakeOnlineStatusController extends OnlineStatusController {
  @override
  OnlineStatus build() => OnlineStatus.unknown;
}
