// M7 — the video control layer (Lark §7.1 cl_video_ope): pure widget tests,
// no engine involved. The screen owns the engine; this layer is fully
// driven by injected state + callbacks, so everything here runs in the
// plain widget harness.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/video/presentation/widgets/video_controls.dart';

VideoControlsOverlay _overlay({
  required List<String> log,
  String title = 'Clip.mp4',
  Duration position = const Duration(seconds: 20),
  Duration duration = const Duration(minutes: 3, seconds: 1), // 3:01
  bool isPlaying = true,
  double rate = 1.0,
  bool locked = false,
  bool canGoPrevious = true,
  bool canGoNext = false,
}) => VideoControlsOverlay(
  title: title,
  position: position,
  duration: duration,
  isPlaying: isPlaying,
  rate: rate,
  locked: locked,
  canGoPrevious: canGoPrevious,
  canGoNext: canGoNext,
  onBack: () => log.add('back'),
  onPlayPause: () => log.add('playPause'),
  onPrevious: () => log.add('prev'),
  onNext: () => log.add('next'),
  onRateCycle: () => log.add('rate'),
  onPlayAsAudio: () => log.add('audio'),
  onRotate: () => log.add('rotate'),
  onMore: () => log.add('more'),
  onLock: () => log.add('lock'),
  onUnlock: () => log.add('unlock'),
  onSeekStart: (d) => log.add('seekStart:${d.inSeconds}'),
  onSeekUpdate: (d) => log.add('seekUpdate:${d.inSeconds}'),
  onSeekEnd: (d) => log.add('seekEnd:${d.inSeconds}'),
  onPictureInPicture: () => log.add('pip'),
);

Future<void> _pump(WidgetTester tester, VideoControlsOverlay overlay) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: overlay)));
}

void main() {
  testWidgets('head + bottom rows: title, m:ss labels, speed chip, bounds', (
    tester,
  ) async {
    final log = <String>[];
    await _pump(tester, _overlay(log: log));

    expect(find.text('Clip.mp4'), findsOneWidget);
    // formatDuration is m:ss (Lark row format): 20s -> 0:20, 3:01 -> 3:01.
    expect(find.text('0:20'), findsOneWidget);
    expect(find.text('3:01'), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);

    // Playing shows the pause icon; bounds grey the ends out.
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(
      tester.widget<IconButton>(find.byKey(const ValueKey('video-next'))),
      (i) => i.onPressed == null,
      reason: 'last item: next must be disabled',
    );
    expect(
      tester.widget<IconButton>(find.byKey(const ValueKey('video-prev'))),
      (i) => i.onPressed != null,
    );

    // Exactly one lock control when unlocked: the bottom row action.
    expect(find.byKey(const ValueKey('video-lock')), findsOneWidget);
    expect(find.byKey(const ValueKey('video-lock-bottom')), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNothing);

    await tester.tap(find.byKey(const ValueKey('video-back')));
    await tester.tap(find.byKey(const ValueKey('video-play')));
    await tester.tap(find.byKey(const ValueKey('video-speed')));
    await tester.tap(find.byKey(const ValueKey('video-lock')));
    expect(log, ['back', 'playPause', 'rate', 'lock']);
  });

  testWidgets('audio action routes to onPlayAsAudio, not the rate cycle', (
    tester,
  ) async {
    final log = <String>[];
    await _pump(tester, _overlay(log: log));

    await tester.tap(find.byKey(const ValueKey('video-headphones')));
    expect(log, ['audio']);
    expect(log, isNot(contains('rate')));
  });

  testWidgets('paused shows the play icon; fractional speed renders verbatim', (
    tester,
  ) async {
    final log = <String>[];
    await _pump(tester, _overlay(log: log, isPlaying: false, rate: 0.75));

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.text('0.75×'), findsOneWidget); // not rounded to 0.8
  });

  testWidgets('seek slider drags live: start/update/end all report durations', (
    tester,
  ) async {
    final log = <String>[];
    await _pump(tester, _overlay(log: log));

    // 3:01 total, starting at 0:20 — drag right must move past 0:20.
    await tester.drag(
      find.byKey(const ValueKey('video-seek')),
      const Offset(200, 0),
    );

    expect(
      log.first,
      startsWith('seekStart:'),
      reason: 'onChangeStart anchors the scrub',
    );
    final updates = log.where((e) => e.startsWith('seekUpdate:')).toList();
    expect(updates, isNotEmpty);
    final target = int.parse(updates.last.split(':').last);
    expect(target, greaterThan(20), reason: 'dragged right of the start');
    expect(
      log.last,
      startsWith('seekEnd:'),
      reason: 'onChangeEnd commits the scrub',
    );
  });

  testWidgets('locked: only the unlock pill remains; tapping it reports', (
    tester,
  ) async {
    final log = <String>[];
    await _pump(tester, _overlay(log: log, locked: true));

    expect(find.byKey(const ValueKey('video-unlock')), findsOneWidget);
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.byKey(const ValueKey('video-lock')), findsNothing);
    // Lark's locked state: nothing else (no head, no transport, no pgs).
    expect(find.byKey(const ValueKey('video-play')), findsNothing);
    expect(find.byKey(const ValueKey('video-back')), findsNothing);
    expect(find.byKey(const ValueKey('video-seek')), findsNothing);
    expect(find.text('Clip.mp4'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('video-unlock')));
    expect(log, ['unlock']);
  });

  testWidgets('zero duration (before the first demux): slider disabled', (
    tester,
  ) async {
    final log = <String>[];
    await _pump(
      tester,
      _overlay(log: log, position: Duration.zero, duration: Duration.zero),
    );

    // formatDuration('') for zero — no labels, and the slider takes no input.
    expect(
      tester.widget<Slider>(find.byKey(const ValueKey('video-seek'))).onChanged,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('video-seek')));
    expect(log, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
