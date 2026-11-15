import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_url_cache.dart';

MediaExtraction _extraction(DateTime fetchedAt) {
  return MediaExtraction(
    videoId: 'dQw4w9WgXcQ',
    title: 'Test',
    fetchedAt: fetchedAt,
  );
}

void main() {
  test(
    'serves a cached extraction until it enters the refresh margin',
    () async {
      var now = DateTime(2026, 1, 1, 12);
      final cache = StreamUrlCache(now: () => now);
      var loads = 0;

      Future<MediaExtraction> load() async {
        loads++;
        return _extraction(now);
      }

      final first = await cache.get('dQw4w9WgXcQ', load);
      now = now.add(const Duration(hours: 5));
      final second = await cache.get('dQw4w9WgXcQ', load);

      expect(loads, 1);
      expect(identical(first, second), isTrue);

      // 6 h TTL minus 15 min margin => stale at 5 h 45 min.
      now = now.add(const Duration(minutes: 50));
      await cache.get('dQw4w9WgXcQ', load);
      expect(loads, 2);
    },
  );

  test('deduplicates an in-flight extraction', () async {
    final cache = StreamUrlCache(now: () => DateTime(2026, 1, 1, 12));
    final gate = Completer<MediaExtraction>();
    var loads = 0;

    Future<MediaExtraction> load() {
      loads++;
      return gate.future;
    }

    final first = cache.get('dQw4w9WgXcQ', load);
    final second = cache.get('dQw4w9WgXcQ', load);

    expect(identical(first, second), isTrue);
    gate.complete(_extraction(DateTime(2026, 1, 1, 12)));
    await first;
    expect(loads, 1);
    expect(cache.length, 1);
  });

  test('a failed extraction can be retried', () async {
    final cache = StreamUrlCache(now: () => DateTime(2026, 1, 1, 12));
    var loads = 0;

    Future<MediaExtraction> load() async {
      loads++;
      if (loads == 1) throw StateError('network down');
      return _extraction(DateTime(2026, 1, 1, 12));
    }

    await expectLater(
      cache.get('dQw4w9WgXcQ', load),
      throwsA(isA<StateError>()),
    );
    final retried = await cache.get('dQw4w9WgXcQ', load);

    expect(retried.videoId, 'dQw4w9WgXcQ');
    expect(loads, 2);
  });

  test('refresh bypasses a still-valid entry', () async {
    final cache = StreamUrlCache(now: () => DateTime(2026, 1, 1, 12));
    var loads = 0;

    Future<MediaExtraction> load() async {
      loads++;
      return _extraction(DateTime(2026, 1, 1, 12));
    }

    await cache.get('dQw4w9WgXcQ', load);
    await cache.refresh('dQw4w9WgXcQ', load);

    expect(loads, 2);
  });

  test('invalidate and clear drop entries', () async {
    final cache = StreamUrlCache(now: () => DateTime(2026, 1, 1, 12));

    Future<MediaExtraction> load() async {
      return _extraction(DateTime(2026, 1, 1, 12));
    }

    await cache.get('a', load);
    await cache.get('b', load);
    expect(cache.length, 2);

    cache.invalidate('a');
    expect(cache.length, 1);

    cache.clear();
    expect(cache.length, 0);
  });
}
