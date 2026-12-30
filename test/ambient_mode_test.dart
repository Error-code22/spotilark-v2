import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/lyrics/lrc_parser.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/widgets/ambient_mode.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

MediaItem _item() => const MediaItem(
  id: 'test-1',
  title: 'Ambient Song',
  artist: 'Ambient Artist',
  duration: Duration(minutes: 3),
);

LrcDocument _lyrics() => LrcParser.parse(
  '[00:00.00]First line\n'
  '[00:20.00]Second line\n'
  '[01:00.00]Third line\n',
);

Widget _app({
  required VoidCallback onExit,
  Duration position = const Duration(seconds: 30),
  LrcDocument? lyrics,
  MediaItem? item,
  bool playing = true,
}) {
  return ProviderScope(
    overrides: [
      playbackStateProvider.overrideWith(
        (ref) => Stream<PlaybackState>.value(
          PlaybackState(playing: playing),
        ),
      ),
      positionTickerProvider.overrideWith(
        (ref) => Stream<Duration>.value(position),
      ),
      lyricsForTrackProvider.overrideWith((ref, itemId) async => lyrics),
    ],
    child: MaterialApp(
      home: AmbientMode(
        item: item ?? _item(),
        albumId: null,
        artUrl: null,
        artFallbackUrl: null,
        coverColor: const Color(0xFF6C63FF),
        onExit: onExit,
      ),
    ),
  );
}

/// Pumps a few frames without `pumpAndSettle` (the drift and pulse controllers
/// repeat forever while a song plays, so the tree never settles).
Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  testWidgets('shows clock, cover, title, artist and the active lyric line', (
    tester,
  ) async {
    await tester.pumpWidget(_app(onExit: () {}, lyrics: _lyrics()));
    await _pumpFrames(tester);

    expect(find.text('Ambient Song'), findsOneWidget);
    expect(find.text('Ambient Artist'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.data != null &&
            RegExp(r'^\d{1,2}:\d{2}$').hasMatch(w.data!),
      ),
      findsOneWidget,
      reason: 'the clock renders HH:MM without an AM/PM suffix',
    );
    expect(find.text('Second line'), findsOneWidget);
    expect(find.text('Third line'), findsOneWidget);
  });

  testWidgets('lights words when the active line has word timings', (
    tester,
  ) async {
    final wordLyrics = LrcParser.parse(
      '[00:10.00]<00:10.00>Hello <00:10.50>world\n',
    );
    await tester.pumpWidget(
      _app(
        onExit: () {},
        lyrics: wordLyrics,
        position: const Duration(milliseconds: 10700),
      ),
    );
    await _pumpFrames(tester);

    expect(
      find.text('Hello world', findRichText: true),
      findsOneWidget,
      reason: 'word-timed lines render as a styled span run',
    );
  });

  testWidgets('tapping anywhere exits Ambient Mode', (tester) async {
    var exited = false;
    await tester.pumpWidget(
      _app(onExit: () => exited = true, lyrics: _lyrics()),
    );
    await _pumpFrames(tester);

    await tester.tap(find.text('Ambient Song'));
    await tester.pump();
    expect(exited, isTrue);
  });

  testWidgets('any key exits Ambient Mode', (tester) async {
    var exited = false;
    await tester.pumpWidget(
      _app(onExit: () => exited = true, lyrics: _lyrics()),
    );
    await _pumpFrames(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(exited, isTrue);
  });

  testWidgets('renders paused without throwing and keeps the lyric line', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(onExit: () {}, lyrics: _lyrics(), playing: false),
    );
    await _pumpFrames(tester);

    expect(find.text('Ambient Song'), findsOneWidget);
    expect(find.text('Second line'), findsOneWidget);
  });

  test('ambientModeOpenProvider opens, closes and toggles', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(ambientModeOpenProvider), isFalse);
    container.read(ambientModeOpenProvider.notifier).open();
    expect(container.read(ambientModeOpenProvider), isTrue);
    container.read(ambientModeOpenProvider.notifier).toggle();
    expect(container.read(ambientModeOpenProvider), isFalse);
    container.read(ambientModeOpenProvider.notifier).toggle();
    expect(container.read(ambientModeOpenProvider), isTrue);
    container.read(ambientModeOpenProvider.notifier).close();
    expect(container.read(ambientModeOpenProvider), isFalse);
  });
}
