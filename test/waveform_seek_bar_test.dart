import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/utils/format.dart';
import 'package:spotilark/features/player/presentation/widgets/waveform_seek_bar.dart';

Widget _host({
  required Duration position,
  required Duration duration,
  required ValueChanged<Duration> onSeek,
  String trackId = 'content://media/external/audio/media/1',
}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 300,
          child: WaveformSeekBar(
            position: position,
            duration: duration,
            trackId: trackId,
            onSeek: onSeek,
            accent: Colors.deepPurple,
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('formatClock shows the player zero state', () {
    expect(formatClock(Duration.zero), '0:00');
    expect(formatClock(const Duration(seconds: 61)), '1:01');
    expect(formatClock(const Duration(hours: 1, minutes: 1)), '61:00');
  });

  testWidgets('renders the transport clock and seeks on tap', (tester) async {
    Duration? target;
    await tester.pumpWidget(
      _host(
        position: Duration.zero,
        duration: const Duration(minutes: 3),
        onSeek: (value) => target = value,
      ),
    );

    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);

    final bar = find.byType(WaveformSeekBar);
    final rect = tester.getRect(bar);
    await tester.tapAt(rect.center);
    await tester.pump();

    expect(target, const Duration(milliseconds: 90000));
  });

  testWidgets('drag previews the target and commits once on release', (
    tester,
  ) async {
    final targets = <Duration>[];
    await tester.pumpWidget(
      _host(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 2),
        onSeek: targets.add,
      ),
    );

    final bar = find.byType(WaveformSeekBar);
    final rect = tester.getRect(bar);
    // Start at 25% and drag to 75% of the waveform area (top 56 dp).
    final y = rect.top + 20;
    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width * 0.25, y),
    );
    await gesture.moveTo(Offset(rect.left + rect.width * 0.75, y));
    await tester.pump();

    // The label follows the finger while the audio is untouched.
    expect(find.text('1:30'), findsOneWidget);
    expect(targets, isEmpty);

    await gesture.up();
    await tester.pump();

    expect(targets, hasLength(1));
    expect(targets.single, const Duration(milliseconds: 90000));
  });

  testWidgets('does not seek before the engine reports a duration', (
    tester,
  ) async {
    final targets = <Duration>[];
    await tester.pumpWidget(
      _host(
        position: Duration.zero,
        duration: Duration.zero,
        onSeek: targets.add,
      ),
    );

    await tester.tapAt(tester.getRect(find.byType(WaveformSeekBar)).center);
    await tester.pump();

    expect(targets, isEmpty);
    expect(find.text('0:00'), findsNWidgets(2));
  });
}
