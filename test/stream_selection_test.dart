import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';
import 'package:spotilark/features/streaming/stream_selection.dart';

MediaStream _audio(
  int kbps, {
  String mime = 'audio/mp4',
  String codec = 'mp4a.40.2',
  String formatId = '',
}) {
  return MediaStream(
    url: 'https://example.test/audio/$kbps',
    hasAudio: true,
    hasVideo: false,
    mimeType: mime,
    codec: codec,
    bitrateKbps: kbps,
    formatId: formatId,
  );
}

MediaStream _video(int height, {bool muxed = false, int bitrateKbps = 1000}) {
  return MediaStream(
    url: 'https://example.test/video/$height',
    hasAudio: muxed,
    hasVideo: true,
    mimeType: 'video/mp4',
    codec: 'avc1',
    bitrateKbps: bitrateKbps,
    height: height,
    width: (height * 16 / 9).round(),
    formatId: '$height',
  );
}

class _FakeExtractor implements MediaExtractor {
  _FakeExtractor(this.result);

  final MediaExtraction result;
  int calls = 0;

  @override
  Future<MediaExtraction> extract(String videoId) async {
    calls++;
    return result;
  }
}

void main() {
  group('normalizeVideoId', () {
    test('accepts a raw id', () {
      expect(normalizeVideoId('dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    });

    test('unwraps common YouTube URL shapes', () {
      expect(
        normalizeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
      expect(
        normalizeVideoId('https://youtu.be/dQw4w9WgXcQ?t=42'),
        'dQw4w9WgXcQ',
      );
      expect(
        normalizeVideoId('https://youtube.com/shorts/dQw4w9WgXcQ'),
        'dQw4w9WgXcQ',
      );
    });
  });

  group('audio selection', () {
    test('picks the highest bitrate at or below the cap', () {
      final streams = [_audio(160), _audio(128), _audio(64), _audio(48)];
      final picked = selectAudioStream(streams, AudioQuality.dataSaver64);
      expect(picked?.bitrateKbps, 64);
    });

    test('degrades to the lowest stream when everything exceeds the cap', () {
      final streams = [_audio(160), _audio(128)];
      final picked = selectAudioStream(streams, AudioQuality.dataSaver32);
      expect(picked?.bitrateKbps, 128);
    });

    test('prefers AAC over Opus on a bitrate tie', () {
      final streams = [
        _audio(128, mime: 'audio/webm', codec: 'opus', formatId: 'webm'),
        _audio(128, formatId: 'm4a'),
      ];
      final picked = selectAudioStream(streams, AudioQuality.balanced128);
      expect(picked?.formatId, 'm4a');
    });

    test('allows a stream slightly above the cap when it is much closer', () {
      // Real YouTube audio: ~130 kbps AAC, then a 49 kbps fallback.
      final streams = [_audio(130), _audio(49)];
      final picked = selectAudioStream(streams, AudioQuality.balanced128);
      expect(picked?.bitrateKbps, 130);
      expect(audioExceedsCap(picked!, AudioQuality.balanced128), isFalse);
    });

    test('keeps the data-saver ceiling when the next stream is far above', () {
      final streams = [_audio(130), _audio(49)];
      final picked = selectAudioStream(streams, AudioQuality.dataSaver64);
      expect(picked?.bitrateKbps, 49);
    });

    test('marks a forced over-cap pick when nothing fits', () {
      final streams = [_audio(130), _audio(160)];
      final picked = selectAudioStream(streams, AudioQuality.dataSaver32);
      expect(picked?.bitrateKbps, 130);
      expect(audioExceedsCap(picked!, AudioQuality.dataSaver32), isTrue);
    });

    test('ignores muxed and empty URLs', () {
      final streams = [
        _video(360, muxed: true),
        const MediaStream(url: '', hasAudio: true, hasVideo: false),
        _audio(96),
      ];
      expect(
        selectAudioStream(streams, AudioQuality.balanced128)?.bitrateKbps,
        96,
      );
    });
  });

  group('video selection', () {
    test('picks the tallest rendition at or below the target', () {
      final streams = [_video(1080), _video(720), _video(480), _video(360)];
      final picked = selectVideoStream(streams, VideoQuality.p720);
      expect(picked?.height, 720);
    });

    test('best ignores the ceiling', () {
      final streams = [_video(1080), _video(720), _video(480)];
      expect(selectVideoStream(streams, VideoQuality.best)?.height, 1080);
    });

    test(
      'prefers higher bitrate at the same height over muxed convenience',
      () {
        final streams = [
          _video(720, bitrateKbps: 2500),
          _video(720, muxed: true, bitrateKbps: 1800),
        ];
        final picked = selectVideoStream(streams, VideoQuality.p720);
        expect(picked?.bitrateKbps, 2500);
        expect(picked?.isMuxed, isFalse);
      },
    );

    test('prefers muxed on an exact height and bitrate tie', () {
      final streams = [
        _video(720, bitrateKbps: 2500),
        _video(720, muxed: true, bitrateKbps: 2500),
      ];
      expect(selectVideoStream(streams, VideoQuality.p720)?.isMuxed, isTrue);
    });

    test('720p picks adaptive 720 over a muxed 360 fallback', () {
      // Typical YouTube layout: muxed 360 (itag 18) plus video-only DASH 720.
      final streams = [
        _video(360, muxed: true, bitrateKbps: 600),
        _video(720, bitrateKbps: 2500),
        _video(1080, bitrateKbps: 4500),
      ];
      final picked = selectVideoStream(streams, VideoQuality.p720);
      expect(picked?.height, 720);
      expect(picked?.isMuxed, isFalse);
    });

    test('falls back to the lowest stream above the target', () {
      final streams = [_video(1080), _video(720)];
      expect(selectVideoStream(streams, VideoQuality.p360)?.height, 720);
    });
  });

  group('StreamResolver', () {
    test('audio resolution caches one extraction', () async {
      final extractor = _FakeExtractor(
        MediaExtraction(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test',
          fetchedAt: DateTime.now(),
          audioStreams: [_audio(128)],
        ),
      );
      final resolver = StreamResolver(extractor);

      final first = await resolver.resolveAudio('dQw4w9WgXcQ');
      final second = await resolver.resolveAudio('dQw4w9WgXcQ');

      expect(extractor.calls, 1);
      expect(first.audio?.bitrateKbps, 128);
      expect(second.audio?.url, first.audio?.url);
    });

    test('video-only selection also returns a separate audio stream', () async {
      final extractor = _FakeExtractor(
        MediaExtraction(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test',
          fetchedAt: DateTime.now(),
          audioStreams: [_audio(128)],
          videoStreams: [_video(720)],
        ),
      );
      final resolver = StreamResolver(extractor);

      final media = await resolver.resolveVideo(
        'dQw4w9WgXcQ',
        quality: VideoQuality.p720,
      );

      expect(media.video?.height, 720);
      expect(media.video?.isMuxed, isFalse);
      expect(media.audio?.isAudioOnly, isTrue);
    });

    test('adaptive 720p returns separate audio alongside muxed 360p', () async {
      final extractor = _FakeExtractor(
        MediaExtraction(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test',
          fetchedAt: DateTime.now(),
          audioStreams: [_audio(128)],
          videoStreams: [
            _video(360, muxed: true, bitrateKbps: 600),
            _video(720, bitrateKbps: 2500),
          ],
        ),
      );
      final resolver = StreamResolver(extractor);

      final media = await resolver.resolveVideo(
        'dQw4w9WgXcQ',
        quality: VideoQuality.p720,
      );

      expect(media.video?.height, 720);
      expect(media.video?.isMuxed, isFalse);
      expect(media.audio?.isAudioOnly, isTrue);
    });

    test('falls back to muxed when video-only has no separate audio', () async {
      final extractor = _FakeExtractor(
        MediaExtraction(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test',
          fetchedAt: DateTime.now(),
          videoStreams: [
            _video(360, muxed: true, bitrateKbps: 600),
            _video(720, bitrateKbps: 2500),
          ],
        ),
      );
      final resolver = StreamResolver(extractor);

      final media = await resolver.resolveVideo(
        'dQw4w9WgXcQ',
        quality: VideoQuality.p720,
      );

      expect(media.video?.height, 360);
      expect(media.video?.isMuxed, isTrue);
      expect(media.audio, isNull);
    });

    test('muxed video does not request a second stream', () async {
      final extractor = _FakeExtractor(
        MediaExtraction(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test',
          fetchedAt: DateTime.now(),
          audioStreams: [_audio(128)],
          videoStreams: [_video(720, muxed: true)],
        ),
      );
      final resolver = StreamResolver(extractor);

      final media = await resolver.resolveVideo('dQw4w9WgXcQ');

      expect(media.video?.isMuxed, isTrue);
      expect(media.audio, isNull);
    });

    test('throws a typed error when the source has no audio', () async {
      final extractor = _FakeExtractor(
        MediaExtraction(
          videoId: 'dQw4w9WgXcQ',
          title: 'Test',
          fetchedAt: DateTime.now(),
        ),
      );
      final resolver = StreamResolver(extractor);

      expect(
        () => resolver.resolveAudio('dQw4w9WgXcQ'),
        throwsA(isA<StreamResolutionException>()),
      );
    });
  });
}
