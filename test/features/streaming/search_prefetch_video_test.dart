/// Tests for video search result pre-fetch (Report A fix).
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/downloads/data/download_models.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/search_prefetch.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';

class _CountingExtractor implements MediaExtractor {
  int calls = 0;
  String? lastVideoId;

  @override
  Future<MediaExtraction> extract(String videoId) async {
    calls++;
    lastVideoId = videoId;
    final now = DateTime.now();
    return MediaExtraction(
      videoId: videoId,
      title: 'Test video',
      fetchedAt: now,
      audioStreams: const [
        MediaStream(
          url: 'https://example.test/audio',
          hasAudio: true,
          hasVideo: false,
          bitrateKbps: 128,
        ),
      ],
      videoStreams: const [
        MediaStream(
          url: 'https://example.test/video',
          hasAudio: true,
          hasVideo: true,
          height: 720,
          formatId: '18',
        ),
      ],
    );
  }
}

const String _prefetchKey = 'settings.streaming.prefetchSearchResult';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('warmVideoSearchResult', () {
    test('warms extraction cache when enabled and skips when disabled', () async {
      final extractor = _CountingExtractor();
      final resolver = StreamResolver(extractor);

      await warmVideoSearchResult(
        'https://youtu.be/dQw4w9WgXcQ',
        resolver,
        const DownloadState(),
        db,
      );
      expect(extractor.calls, 1);
      expect(extractor.lastVideoId, 'dQw4w9WgXcQ');

      // A second warm uses the cached extraction (no extra network call).
      await warmVideoSearchResult(
        'dQw4w9WgXcQ',
        resolver,
        const DownloadState(),
        db,
      );
      expect(extractor.calls, 1);

      await AppSettingsStore(db).set(_prefetchKey, '0');
      await warmVideoSearchResult(
        'aaaaaaaaaaa',
        resolver,
        const DownloadState(),
        db,
      );
      expect(extractor.calls, 1, reason: 'disabled toggle must not extract');
    });

    test('skips extraction when the video is already downloaded', () async {
      final extractor = _CountingExtractor();
      final resolver = StreamResolver(extractor);
      final downloads = DownloadState(
        tracks: {
          'dQw4w9WgXcQ': DownloadedTrack(
            videoId: 'dQw4w9WgXcQ',
            title: 'Saved video',
            path: '/tmp/dQw4w9WgXcQ.mp4',
            bytes: 1024,
            downloadedAt: DateTime(2026, 1, 1),
            kind: DownloadMediaKind.video,
          ),
        },
      );

      await warmVideoSearchResult(
        'dQw4w9WgXcQ',
        resolver,
        downloads,
        db,
      );
      expect(extractor.calls, 0);
    });
  });
}
