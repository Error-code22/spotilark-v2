// Session 26 — the playing-row indicator is a LIVE wave (not the old static
// graphic_eq glyph) and it follows the transport state; the cover shape
// setting drives the row cover radius.
//
// The repeating ticker makes pumpAndSettle unusable while `playing: true`
// (the M7 video-spinner lesson): use fixed pumps and unmount to dispose.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/db/library_sort.dart';
import 'package:spotilark/core/widgets/playing_wave.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/library/presentation/widgets/song_tile.dart';

late AppDatabase db;

Widget _host({required bool playing}) {
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: MaterialApp(
      home: Scaffold(
        body: SongTile(
          title: 'Cigarettes out the Window',
          artist: 'TV Girl',
          durationMs: 210000,
          // No albumId: the art channel is never called in this harness.
          isPlaying: true,
          playing: playing,
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  testWidgets('playing row renders the live wave, not a static glyph', (
    tester,
  ) async {
    await tester.pumpWidget(_host(playing: true));
    await tester.pump();

    final wave = tester.widget<PlayingWave>(find.byType(PlayingWave));
    expect(wave.animate, isTrue);
    expect(find.byIcon(Icons.graphic_eq), findsNothing);
    // No continuous vsync ticker is scheduled (that forced 60 fps whole-window
    // redraws on desktop); the bars advance on PlayingWave's low-frequency
    // timer instead.
    expect(tester.binding.transientCallbackCount, 0);
    final wavePaint = find.descendant(
      of: find.byType(PlayingWave),
      matching: find.byType(CustomPaint),
    );
    final before = tester.widget<CustomPaint>(wavePaint).painter;
    await tester.pump(PlayingWave.tickInterval + const Duration(milliseconds: 1));
    final after = tester.widget<CustomPaint>(wavePaint).painter;
    expect(identical(before, after), isFalse);

    await tester.pumpWidget(const SizedBox()); // dispose the timer
  });

  testWidgets('paused row freezes the wave and schedules no frames', (
    tester,
  ) async {
    await tester.pumpWidget(_host(playing: false));
    await tester.pump();

    final wave = tester.widget<PlayingWave>(find.byType(PlayingWave));
    expect(wave.animate, isFalse);
    expect(tester.binding.transientCallbackCount, 0);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cover shape setting drives the row cover radius', (
    tester,
  ) async {
    await tester.pumpWidget(_host(playing: false));
    await tester.pump();

    // Default "Circle": 48 dp art → 24 dp radius.
    expect(
      tester.widget<AlbumArt>(find.byType(AlbumArt)).borderRadius?.topLeft.x,
      24,
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SongTile)),
    );
    container.read(coverShapeProvider.notifier).set(CoverShape.squircle);
    await tester.pump();

    expect(
      tester.widget<AlbumArt>(find.byType(AlbumArt)).borderRadius?.topLeft.x,
      closeTo(48 * CoverShape.squircle.cornerRatio, 0.01),
    );

    await tester.pumpWidget(const SizedBox());
  });
}
