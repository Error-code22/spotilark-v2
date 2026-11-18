// M2 test — verifies the Music tab (formerly the whole library screen)
// renders real tracks from drift and handles the empty state, with the audio
// providers stubbed (there is no AudioService / just_audio platform in a
// widget test). M4: LibraryScreen became the MainScreen host; its list
// content lives on as SongsTab.
//
// The MediaStore channel is MOCKED (M4): album art requests go through it
// from SongTile, and unmocked platform messages never resolve under fakeAsync.
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/tabs/songs_tab.dart';
import 'package:spotilark/features/library/presentation/widgets/song_tile.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

import 'support/fake_library_scanner.dart';

/// Stubs the two providers that reach for the (absent) audio handler, so the
/// screen renders without a real AudioService.
List<Override> _audioStubs() => [
      mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
      playbackStateProvider
          .overrideWith((ref) => Stream<PlaybackState>.value(PlaybackState())),
    ];

/// In-zone platform responses (see header comment). SongsTab never rescans,
/// so only art + permission calls can arrive.
void _mockMediaStore(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('spotilark/media_store'),
    (call) async {
      switch (call.method) {
        case 'hasAudioPermission':
        case 'requestAudioPermission':
        case 'hasVideoPermission':
          return true;
        case 'albumArt':
        case 'videoThumb':
          return null;
      }
      return null;
    },
  );
}

/// Unmount, then close with fake time advanced — drift's `close()` waits on
/// `Timer.run` completers for cancelled stream queries, and fake-zone timers
/// only fire when virtual time advances (stream_queries.dart warns about
/// exactly this); see main_screen_test._closeDb for the full story.
Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox()); // unmount → cancel listeners
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  test('SongTile.formatDuration renders m:ss', () {
    expect(SongTile.formatDuration(0), '');
    expect(SongTile.formatDuration(-5), '');
    expect(SongTile.formatDuration(1000), '0:01');
    expect(SongTile.formatDuration(61_000), '1:01');
    expect(SongTile.formatDuration(3_600_000), '60:00');
  });

  testWidgets('Library screen lists tracks from the database', (tester) async {
    _mockMediaStore(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    // Seed two tracks directly (the mocked scanAudio would report the same
    // rows — SongTab itself never rescans).
    await db.applyScan([
      TracksCompanion.insert(
        id: const Value(1),
        title: 'Bohemian Rhapsody',
        artist: const Value('Queen'),
        durationMs: const Value(354000),
      ),
      TracksCompanion.insert(
        id: const Value(2),
        title: 'Billie Jean',
        artist: const Value('Michael Jackson'),
        durationMs: const Value(294000),
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // The scanner is the platform seam: injecting it keeps the test
          // hermetic on every platform (no real music folder is walked).
          libraryScannerProvider.overrideWithValue(FakeLibraryScanner()),
          ..._audioStubs(),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SongsTab()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bohemian Rhapsody'), findsOneWidget);
    expect(find.text('Billie Jean'), findsOneWidget);
    expect(find.text('Queen'), findsOneWidget);

    await _closeDb(tester, db);
  });

  testWidgets('Music tab shows empty state when no tracks', (tester) async {
    _mockMediaStore(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // The scanner is the platform seam: injecting it keeps the test
          // hermetic on every platform (no real music folder is walked).
          libraryScannerProvider.overrideWithValue(FakeLibraryScanner()),
          ..._audioStubs(),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SongsTab()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // With no rows the tab shows Lark's no_data_tips equivalent.
    expect(find.text('No music found'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db);
  });
}
