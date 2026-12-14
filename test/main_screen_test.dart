// M4 test — the six-tab host: default Music tab, chip switching, the
// back-returns-to-Music behaviour, and the sort sheet. Uses a real in-memory
// drift DB; audio providers are stubbed (no AudioService in widget tests).
//
// The MediaStore channel is MOCKED: under fakeAsync, unmocked platform
// messages never resolve, so the rescan would sit in `scanning` forever and
// album art would never settle (verified experimentally, session 12).
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/db/library_sort.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/main_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

import 'support/fake_library_scanner.dart';

List<Override> _stubs(AppDatabase db) => [
  databaseProvider.overrideWithValue(db),
  // The scanner is the platform seam: injecting it keeps the test hermetic
  // on every platform (no real music folder is walked).
  libraryScannerProvider.overrideWithValue(
    scannerFromMaps(
      audio: [
        _row(1, 'Bohemian Rhapsody', 'Queen', 'Jazz', 11, 354000),
        _row(2, 'Dancing Queen', 'ABBA', 'Gold', 22, 230000),
      ],
      videoPermission: false,
    ),
  ),
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState()),
  ),
];

/// One MediaStore audio row as the Kotlin scanner would report it.
Map<String, Object?> _row(
  int id,
  String title,
  String artist,
  String album,
  int albumId,
  int durationMs,
) {
  return {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'albumId': albumId,
    'durationMs': durationMs,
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
            _row(1, 'Bohemian Rhapsody', 'Queen', 'Jazz', 11, 354000),
            _row(2, 'Dancing Queen', 'ABBA', 'Gold', 22, 230000),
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
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Bohemian Rhapsody',
      artist: const Value('Queen'),
      album: const Value('Jazz'),
      albumId: const Value(11),
      durationMs: const Value(354000),
    ),
    TracksCompanion.insert(
      id: const Value(2),
      title: 'Dancing Queen',
      artist: const Value('ABBA'),
      album: const Value('Gold'),
      albumId: const Value(22),
      durationMs: const Value(230000),
    ),
  ]);
  return db;
}

Future<void> _pumpHost(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: _stubs(db),
      child: const MaterialApp(home: MainScreen()),
    ),
  );
  // initState's post-frame rescan completes against the mocked channel and
  // re-writes the seeded rows (same values — idempotent).
  await tester.pumpAndSettle();
}

/// Pumps MainScreen inside a minimal GoRouter so navigation-dependent
/// callbacks (Connect, Settings, Search) can be exercised.
Future<void> _pumpHostWithRouter(WidgetTester tester, AppDatabase db) async {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => MainScreen()),
      GoRoute(
        path: '/settings/connect',
        name: 'settings-connect',
        builder: (_, _) => const Scaffold(body: Text('CONNECT PAGE')),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => const Scaffold(body: Text('SETTINGS PAGE')),
      ),
      GoRoute(
        path: '/search',
        builder: (_, _) => const Scaffold(body: Text('SEARCH PAGE')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: _stubs(db),
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

/// Unmount, then close with fake time advanced.
///
/// drift's `StreamQueryStore.close()` waits on `Timer.run` completers for
/// cancelled stream queries (stream_queries.dart — "Drift uses timers
/// internally so that after you stopped listening to a stream, it can keep
/// its cache just a bit longer"). Under fakeAsync those timers only fire
/// when virtual time advances, so a bare `await db.close()` deadlocks.
Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox()); // unmount → cancel listeners
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  testWidgets('defaults to the Music tab and lists audio tracks', (
    tester,
  ) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHost(tester, db);

    expect(find.text('Bohemian Rhapsody'), findsOneWidget);
    expect(find.text('Dancing Queen'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db);
  });

  testWidgets('tapping the Artists chip shows grouped artists', (tester) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHost(tester, db);

    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();

    expect(find.text('ABBA'), findsOneWidget);
    expect(find.text('Queen'), findsOneWidget);
    expect(find.textContaining('1 song'), findsWidgets);
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db);
  });

  testWidgets('back at a non-Music tab returns to Music first', (tester) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHost(tester, db);

    await tester.tap(find.text('Albums'));
    await tester.pumpAndSettle();
    expect(find.text('Gold'), findsOneWidget);

    // The system back press is intercepted by MainScreen's PopScope (it
    // lives INSIDE a route, unlike the player shell) and jumps to Music
    // instead of leaving the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(
      find.text('Bohemian Rhapsody'),
      findsOneWidget,
      reason: 'back must land on the default Music tab',
    );
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db);
  });

  testWidgets('sort sheet opens with the per-tab options and applies', (
    tester,
  ) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHost(tester, db);

    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();

    // Music-tab options per Lark's sheet (§3.7); "Most count" is NOT for
    // songs — it belongs to folders/artists/albums only.
    expect(find.text('Sort by'), findsOneWidget);
    expect(find.text('A to Z'), findsOneWidget);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.text('Longest duration'), findsOneWidget);
    expect(find.text('Most count'), findsNothing);

    await tester.tap(find.text('Newest'));
    await tester.pumpAndSettle();
    expect(find.text('Sort by'), findsNothing, reason: 'sheet closes');
    expect(find.text('Bohemian Rhapsody'), findsOneWidget);

    // Session 26 — the music sheet also exposes the cover-shape switch; it
    // applies live (segmented buttons do not close the sheet).
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    expect(find.text('Cover shape'), findsOneWidget);
    await tester.ensureVisible(find.text('Squircle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Squircle'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AlbumArt>(find.byType(AlbumArt).first)
          .borderRadius
          ?.topLeft
          .x,
      closeTo(48 * CoverShape.squircle.cornerRatio, 0.01),
    );

    await _closeDb(tester, db);
  });

  testWidgets('long-press starts selection: count, delete, undo', (
    tester,
  ) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHost(tester, db);

    await tester.longPress(find.text('Bohemian Rhapsody'));
    await tester.pumpAndSettle();

    // §17.3: the head becomes "N selected", the tab strip and its actions go
    // away, and the operation bar appears.
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Info'), findsOneWidget);
    expect(find.byTooltip('Sort'), findsNothing);
    expect(find.text('Music'), findsNothing, reason: 'tab strip hidden');

    // Tap-to-toggle the second row (playback must NOT start while selecting).
    await tester.tap(find.text('Dancing Queen'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);

    // Select-all keeps both.
    await tester.tap(find.byTooltip('Select all'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Bohemian Rhapsody'), findsNothing);
    expect(find.text('Dancing Queen'), findsNothing);
    expect(find.text('2 songs removed'), findsOneWidget);

    // Undo puts them back (the drift stream is the truth).
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Bohemian Rhapsody'), findsOneWidget);
    expect(find.text('Dancing Queen'), findsOneWidget);

    await _closeDb(tester, db);
  });

  testWidgets('selection adds its songs to a freshly created playlist', (
    tester,
  ) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHost(tester, db);

    await tester.longPress(find.text('Bohemian Rhapsody'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Add to playlist'), findsOneWidget);
    await tester.tap(find.text('New playlist'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Road trip');
    await tester.pump(); // Create enables on text change
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(find.text('Added 1 song to the playlist'), findsOneWidget);
    expect(find.text('1 selected'), findsNothing, reason: 'selection cleared');

    // Drift reads inside testWidgets must be pumped (S18 trap).
    final members = <Track>[];
    final sub = db.watchPlaylistTracks(1).listen(members.addAll);
    await tester.pump(const Duration(milliseconds: 10));
    sub.cancel().ignore();
    expect(members.single.title, 'Bohemian Rhapsody');

    await _closeDb(tester, db);
  });

  testWidgets('Connect menu item navigates to settings-connect route', (
    tester,
  ) async {
    _mockMediaStore(tester);
    final db = await _seededDb();
    await _pumpHostWithRouter(tester, db);

    // Connect now lives in the hamburger menu (tooltip 'More options').
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();

    // Should navigate to the Connect screen
    expect(find.text('CONNECT PAGE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db);
  });
}
