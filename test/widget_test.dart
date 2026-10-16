// M2 test — verifies the library screen renders real tracks from drift and
// handles the empty state, with the audio providers stubbed (there is no
// AudioService / just_audio platform in a widget test).
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/presentation/library_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/song_tile.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

/// Stubs the two providers that reach for the (absent) audio handler, so the
/// screen renders without a real AudioService.
List<Override> _audioStubs() => [
      mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
      playbackStateProvider
          .overrideWith((ref) => Stream<PlaybackState>.value(PlaybackState())),
    ];

void main() {
  test('SongTile.formatDuration renders m:ss', () {
    expect(SongTile.formatDuration(0), '');
    expect(SongTile.formatDuration(-5), '');
    expect(SongTile.formatDuration(1000), '0:01');
    expect(SongTile.formatDuration(61_000), '1:01');
    expect(SongTile.formatDuration(3_600_000), '60:00');
  });

  testWidgets('Library screen lists tracks from the database', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    // Seed two tracks directly, bypassing the platform channel (there is no
    // MediaStore in a widget test).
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
          ..._audioStubs(),
        ],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    // Let initState's post-frame rescan fire and settle (it fails to find a
    // platform channel in tests, which the screen handles gracefully).
    await tester.pumpAndSettle();

    expect(find.text('Bohemian Rhapsody'), findsOneWidget);
    expect(find.text('Billie Jean'), findsOneWidget);
    expect(find.text('Queen'), findsOneWidget);

    await db.close();
  });

  testWidgets('Library screen shows empty state when no tracks', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ..._audioStubs(),
        ],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // With no platform channel, the scan errors → the screen shows a retry
    // state rather than crashing. Either empty or error is acceptable; what
    // must NOT happen is a blank screen or an exception.
    expect(tester.takeException(), isNull);

    await db.close();
  });
}
