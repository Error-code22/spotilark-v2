// Regression: landscape vinyl player keeps its action pills on screen.
//
// The lyric card used to sit above the Equalizer / speed / Lyrics / Queue
// pills and flex-grow, pushing the pills below the bottom of short windows
// (e.g. a half-height Windows window at 125% scaling). The pills must stay
// visible and tappable above the lyrics preview.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/player/presentation/widgets/now_playing_vinyl.dart';

Widget _app(Widget child) {
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF4B3380),
        brightness: Brightness.dark,
      ),
    ),
    home: Scaffold(body: child),
  );
}

VinylNowPlaying _player() {
  return VinylNowPlaying(
    title: 'DVRST - Close Eyes (Slowed + Reverb)',
    artist: 'Chill Nation',
    position: const Duration(seconds: 62),
    duration: const Duration(seconds: 143),
    isPlaying: true,
    labelArtwork: null,
    samples: const [0.2, 0.8, 0.4, 1.0, 0.6, 0.3],
    lyricLines: const [
      'The streets are dangerous',
      'I could die any day',
      'So I keep my head up',
    ],
    activeLyricIndex: 1,
    onPlayPause: () {},
    onNext: () {},
    onPrevious: () {},
    onSeek: (_) {},
    onBack10: () {},
    onForward10: () {},
    onCollapse: () {},
  );
}

void main() {
  for (final size in const [Size(1169, 370), Size(935, 344), Size(1280, 420)]) {
    testWidgets('landscape pills stay visible at ${size.width}x${size.height}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(_app(_player()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final key in const [
        'eq-tab',
        'speed-tab',
        'lyrics-tab',
        'queue-tab',
      ]) {
        final finder = find.byKey(ValueKey(key));
        expect(finder, findsOneWidget, reason: '$key should be mounted');
        final rect = tester.getRect(finder);
        expect(
          rect.top,
          greaterThanOrEqualTo(0),
          reason: '$key must not sit above the viewport',
        );
        expect(
          rect.bottom,
          lessThanOrEqualTo(size.height),
          reason: '$key must not be pushed below the viewport',
        );
        expect(
          finder.hitTestable(),
          findsOneWidget,
          reason: '$key must be tappable (not clipped or covered)',
        );
      }

      // The lyric preview stays below the pills.
      final pillsBottom = tester.getRect(find.byKey(const ValueKey('queue-tab'))).bottom;
      final lyricsTop = tester.getRect(find.byKey(const ValueKey('lyrics-card'))).top;
      expect(lyricsTop, greaterThanOrEqualTo(pillsBottom));
    });
  }

  testWidgets('transport icons use the bright onSurface colour', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1169, 370);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(_app(_player()));
    await tester.pumpAndSettle();

    final nextButton = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.skip_next_rounded),
        matching: find.byType(IconButton),
      ),
    );
    final theme = Theme.of(
      tester.element(find.byType(VinylNowPlaying)),
    ).colorScheme;
    expect(nextButton.color, theme.onSurface);
  });
}
