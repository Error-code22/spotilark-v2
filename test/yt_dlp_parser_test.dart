import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/yt_dlp_media_extractor.dart';

void main() {
  test('maps yt-dlp formats into audio and video renditions', () {
    final extraction = parseYtDlpExtraction(
      <String, dynamic>{
        'id': 'dQw4w9WgXcQ',
        'title': 'Never Gonna Give You Up',
        'uploader': 'Rick Astley',
        'duration': 213,
        'thumbnail': 'https://example.test/thumb.jpg',
        'formats': <dynamic>[
          <String, dynamic>{
            'format_id': '140',
            'url': 'https://example.test/audio.m4a',
            'ext': 'm4a',
            'acodec': 'mp4a.40.2',
            'vcodec': 'none',
            'abr': 128.4,
          },
          <String, dynamic>{
            'format_id': '251',
            'url': 'https://example.test/audio.webm',
            'ext': 'webm',
            'acodec': 'opus',
            'vcodec': 'none',
            'abr': 160,
          },
          <String, dynamic>{
            'format_id': '137',
            'url': 'https://example.test/video-720.mp4',
            'ext': 'mp4',
            'acodec': 'none',
            'vcodec': 'avc1.64001F',
            'height': 720,
            'width': 1280,
            'fps': 30,
            'vbr': 2500.5,
          },
          <String, dynamic>{
            'format_id': '18',
            'url': 'https://example.test/muxed-360.mp4',
            'ext': 'mp4',
            'acodec': 'mp4a.40.2',
            'vcodec': 'avc1.42001E',
            'height': 360,
            'width': 640,
            'fps': 30,
            'tbr': 600,
          },
          <String, dynamic>{
            'format_id': 'drm',
            'url': 'https://example.test/drm.mp4',
            'ext': 'mp4',
            'acodec': 'none',
            'vcodec': 'none',
          },
        ],
      },
      fallbackVideoId: 'fallback',
      fetchedAt: DateTime(2026, 1, 1),
    );

    expect(extraction.videoId, 'dQw4w9WgXcQ');
    expect(extraction.title, 'Never Gonna Give You Up');
    expect(extraction.uploader, 'Rick Astley');
    expect(extraction.duration, const Duration(seconds: 213));
    expect(extraction.thumbnailUrl, 'https://example.test/thumb.jpg');
    expect(extraction.audioStreams, hasLength(2));
    expect(extraction.videoStreams, hasLength(2));

    final aac = extraction.audioStreams.first;
    expect(aac.isAudioOnly, isTrue);
    expect(aac.mimeType, 'audio/mp4');
    expect(aac.bitrateKbps, 128);

    final videoOnly = extraction.videoStreams.firstWhere(
      (stream) => stream.height == 720,
    );
    expect(videoOnly.isVideoOnly, isTrue);
    expect(videoOnly.mimeType, 'video/mp4');
    expect(videoOnly.bitrateKbps, 2501);

    final muxed = extraction.videoStreams.firstWhere(
      (stream) => stream.height == 360,
    );
    expect(muxed.isMuxed, isTrue);
  });

  test('uses the last thumbnail and handles missing duration', () {
    final extraction = parseYtDlpExtraction(
      <String, dynamic>{
        'id': 'abc',
        'title': 'No duration',
        'thumbnails': <dynamic>[
          <String, dynamic>{'url': 'https://example.test/1.jpg'},
          <String, dynamic>{'url': 'https://example.test/2.jpg'},
        ],
      },
      fallbackVideoId: 'abc',
      fetchedAt: DateTime(2026, 1, 1),
    );

    expect(extraction.duration, Duration.zero);
    expect(extraction.thumbnailUrl, 'https://example.test/2.jpg');
    expect(extraction.audioStreams, isEmpty);
    expect(extraction.videoStreams, isEmpty);
  });

  test('skips manifest-only (m3u8) renditions', () {
    final extraction = parseYtDlpExtraction(
      <String, dynamic>{
        'id': 'abc',
        'title': 'Manifest test',
        'formats': <dynamic>[
          <String, dynamic>{
            'format_id': '269',
            'url': 'https://example.test/video.m3u8',
            'ext': 'mp4',
            'acodec': 'none',
            'vcodec': 'avc1.4D400B',
            'height': 144,
            'protocol': 'm3u8_native',
          },
          <String, dynamic>{
            'format_id': '18',
            'url': 'https://example.test/muxed.mp4',
            'ext': 'mp4',
            'acodec': 'mp4a.40.2',
            'vcodec': 'avc1.42001E',
            'height': 240,
            'protocol': 'https',
          },
        ],
      },
      fallbackVideoId: 'abc',
      fetchedAt: DateTime(2026, 1, 1),
    );

    expect(
      extraction.videoStreams.map((stream) => stream.formatId),
      ['18'],
    );
  });
}
