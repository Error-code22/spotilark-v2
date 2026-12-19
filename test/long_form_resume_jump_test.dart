/// Regression tests for the "long audio starts jumping" report.
///
/// just_audio's `currentIndexStream` re-emits the same index on every playback
/// event (buffer progress, position discontinuities), so the handler's
/// long-form resume path used to seek back to the saved checkpoint on each of
/// those repeats. Only real index changes may trigger resume/announcement, and
/// a checkpoint the player is already sitting on must not seek again.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/core/audio/audio_handler.dart';

void main() {
  group('distinctIndexChanges', () {
    test(
      'passes real index changes and drops repeated playback events',
      () async {
        final raw = StreamController<int?>();
        final seen = <int?>[];
        final sub = distinctIndexChanges(raw.stream).listen(seen.add);

        raw.add(null);
        raw.add(0);
        raw.add(0);
        raw.add(0);
        raw.add(1);
        raw.add(1);
        raw.add(0);
        await raw.close();
        await sub.cancel();

        expect(seen, [null, 0, 1, 0]);
      },
    );
  });

  group('shouldSeekToResume', () {
    test('skips a seek when already at or near the checkpoint', () {
      const saved = Duration(seconds: 45);
      expect(shouldSeekToResume(currentPosition: saved, saved: saved), isFalse);
      expect(
        shouldSeekToResume(
          currentPosition: saved + const Duration(seconds: 2),
          saved: saved,
        ),
        isFalse,
      );
      expect(
        shouldSeekToResume(
          currentPosition: saved - const Duration(seconds: 1),
          saved: saved,
        ),
        isFalse,
      );
    });

    test('seeks when playback drifted beyond the tolerance', () {
      const saved = Duration(seconds: 45);
      expect(
        shouldSeekToResume(
          currentPosition: saved + const Duration(seconds: 3),
          saved: saved,
        ),
        isTrue,
      );
      expect(
        shouldSeekToResume(
          currentPosition: saved - const Duration(seconds: 3),
          saved: saved,
        ),
        isTrue,
      );
    });
  });
}
