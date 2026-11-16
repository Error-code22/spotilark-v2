import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/video/data/video_source_expiry.dart';

void main() {
  final resolvedAt = DateTime(2026, 11, 16, 12);

  group('isVideoSourceStale', () {
    test('local sources (null resolve time) never go stale', () {
      expect(
        isVideoSourceStale(null, now: resolvedAt.add(const Duration(days: 1))),
        isFalse,
      );
    });

    test('a fresh source is not stale', () {
      expect(
        isVideoSourceStale(
          resolvedAt,
          now: resolvedAt.add(
            videoSourceStaleAfter - const Duration(minutes: 1),
          ),
        ),
        isFalse,
      );
    });

    test('the exact stale threshold is stale', () {
      expect(
        isVideoSourceStale(
          resolvedAt,
          now: resolvedAt.add(videoSourceStaleAfter),
        ),
        isTrue,
      );
    });

    test('a source past the threshold is stale', () {
      expect(
        isVideoSourceStale(
          resolvedAt,
          now: resolvedAt.add(
            videoSourceStaleAfter + const Duration(minutes: 1),
          ),
        ),
        isTrue,
      );
    });

    test('auto-pause happens before the resume-refresh threshold', () {
      expect(videoAutoPauseAfter, lessThan(videoSourceStaleAfter));
    });
  });
}
