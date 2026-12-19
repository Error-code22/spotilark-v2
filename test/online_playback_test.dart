import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/core/utils/youtube_artwork.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/online_playback.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';

class _FakeExtractor implements MediaExtractor {
  _FakeExtractor(this.result);

  final MediaExtraction result;

  @override
  Future<MediaExtraction> extract(String videoId) async => result;
}

MediaExtraction _extraction({
  String title = 'Never Gonna Give You Up',
  String uploader = 'Rick Astley',
  String? thumbnail = 'https://img.test/thumb.jpg',
  Map<String, String> headers = const {},
}) {
  return MediaExtraction(
    videoId: 'dQw4w9WgXcQ',
    title: title,
    uploader: uploader,
    duration: const Duration(seconds: 213),
    thumbnailUrl: thumbnail,
    fetchedAt: DateTime(2026, 1, 1),
    audioStreams: [
      MediaStream(
        url: 'https://cdn.test/audio.m4a?expires=1',
        hasAudio: true,
        hasVideo: false,
        mimeType: 'audio/mp4',
        codec: 'mp4a.40.2',
        bitrateKbps: 128,
        headers: headers,
      ),
    ],
  );
}

void main() {
  test(
    'builds a stable session item with the resolved url in extras',
    () async {
      final resolver = StreamResolver(
        _FakeExtractor(
          _extraction(headers: const {'Referer': 'https://youtube.com'}),
        ),
      );

      final item = await onlineMediaItemFor(
        resolver,
        'https://youtu.be/dQw4w9WgXcQ',
        hint: const OnlineTrack(
          videoId: 'dQw4w9WgXcQ',
          title: 'Search hint',
          uploader: 'Search uploader',
          duration: Duration(seconds: 200),
          thumbnailUrl: 'https://img.test/search.jpg',
        ),
      );

      expect(item.id, 'youtube:dQw4w9WgXcQ');
      expect(item.title, 'Never Gonna Give You Up');
      expect(item.artist, 'Rick Astley');
      expect(item.duration, const Duration(seconds: 213));
      expect(item.artUri.toString(), 'https://img.test/thumb.jpg');
      expect(item.extras?['source'], 'youtube');
      expect(item.extras?['videoId'], 'dQw4w9WgXcQ');
      expect(item.extras?['streamUrl'], 'https://cdn.test/audio.m4a?expires=1');
      expect(item.extras?['streamHeaders'], {'Referer': 'https://youtube.com'});
      expect(item.extras?['artUrl'], 'https://img.test/thumb.jpg');
      expect(item.extras?['audioBitrateKbps'], 128);
      // Playlist metadata rides along for lyrics matching even though the
      // player shows the extracted YouTube title/uploader.
      expect(item.extras?['lyricsTitle'], 'Search hint');
      expect(item.extras?['lyricsArtist'], 'Search uploader');
    },
  );

  test(
    'falls back to the search hint when extraction metadata is empty',
    () async {
      final resolver = StreamResolver(
        _FakeExtractor(_extraction(title: '', uploader: '', thumbnail: null)),
      );

      final item = await onlineMediaItemFor(
        resolver,
        'dQw4w9WgXcQ',
        hint: const OnlineTrack(
          videoId: 'dQw4w9WgXcQ',
          title: 'Never Gonna Give You Up',
          uploader: 'Rick Astley',
          duration: Duration(seconds: 213),
          thumbnailUrl: 'https://img.test/search.jpg',
        ),
      );

      expect(item.title, 'Never Gonna Give You Up');
      expect(item.artist, 'Rick Astley');
      expect(item.duration, const Duration(seconds: 213));
      expect(item.extras?['artUrl'], 'https://img.test/search.jpg');
    },
  );

  group('bestYouTubeArtwork', () {
    test('upgrades a ytimg hqdefault still to maxres', () {
      expect(
        bestYouTubeArtwork(
          'dQw4w9WgXcQ',
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
        ),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      );
    });

    test('builds maxres when the extractor reported no still', () {
      expect(
        bestYouTubeArtwork('dQw4w9WgXcQ', null),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      );
    });

    test('keeps non-YouTube artwork untouched', () {
      expect(
        bestYouTubeArtwork('dQw4w9WgXcQ', 'https://img.test/thumb.jpg'),
        'https://img.test/thumb.jpg',
      );
    });
  });

  group('youtubeMaxresArtwork', () {
    test('upgrades stored ytimg stills, signed query dropped', () {
      expect(
        youtubeMaxresArtwork(
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?sqp=abc&rs=xyz',
        ),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      );
    });

    test('leaves non-YouTube and empty values alone', () {
      expect(
        youtubeMaxresArtwork('https://img.test/thumb.jpg'),
        'https://img.test/thumb.jpg',
      );
      expect(youtubeMaxresArtwork(null), isNull);
      expect(youtubeMaxresArtwork(''), '');
    });

    test('derives the hqdefault fallback from the same still', () {
      expect(
        youtubeFallbackArtwork('https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg'),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      expect(youtubeFallbackArtwork('https://img.test/thumb.jpg'), isNull);
    });
  });
}
