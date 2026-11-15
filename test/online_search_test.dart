import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/yt_dlp_online_search.dart';
import 'package:spotilark/features/streaming/yt_extractor_online_search.dart';
import 'package:yt_extractor/yt_extractor.dart' as yt;

void main() {
  group('isYouTubeVideoId', () {
    test('accepts ids and rejects channels/urls', () {
      expect(isYouTubeVideoId('dQw4w9WgXcQ'), isTrue);
      expect(isYouTubeVideoId('dQw4w9WgXc'), isFalse);
      expect(
        isYouTubeVideoId('https://youtube.com/watch?v=dQw4w9WgXcQ'),
        isFalse,
      );
      expect(isYouTubeVideoId('UC12345678901234567890'), isFalse);
    });
  });

  group('NewPipe search mapping', () {
    test('keeps video/live results and skips other content kinds', () {
      final tracks = onlineTracksFromSearchItems(const [
        yt.SearchItem(
          infoType: yt.InfoType.stream,
          name: 'Never Gonna Give You Up',
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          uploaderName: 'Rick Astley',
          duration: 213,
          thumbnails: [
            yt.YtImage(url: 'https://img.test/small.jpg', width: 120),
            yt.YtImage(url: 'https://img.test/large.jpg', width: 480),
          ],
        ),
        yt.SearchItem(
          infoType: yt.InfoType.channel,
          name: 'Rick Astley',
          url: 'https://www.youtube.com/channel/UCuAXFkgsw1L7xaCfnd5JJOw',
        ),
        yt.SearchItem(
          infoType: yt.InfoType.playlist,
          name: 'Best of Rick',
          url: 'https://www.youtube.com/playlist?list=PL123',
        ),
        yt.SearchItem(
          infoType: yt.InfoType.live,
          name: 'Live stream',
          url: 'https://www.youtube.com/watch?v=7FwDP17XPlk',
          duration: 0,
        ),
      ]);

      expect(tracks, hasLength(2));
      expect(tracks.first.videoId, 'dQw4w9WgXcQ');
      expect(tracks.first.title, 'Never Gonna Give You Up');
      expect(tracks.first.uploader, 'Rick Astley');
      expect(tracks.first.duration, const Duration(seconds: 213));
      expect(tracks.first.thumbnailUrl, 'https://img.test/large.jpg');
      expect(
        tracks.last.thumbnailUrl,
        'https://i.ytimg.com/vi/7FwDP17XPlk/mqdefault.jpg',
      );
    });

    test('deduplicates ids and honours the limit', () {
      const item = yt.SearchItem(
        infoType: yt.InfoType.stream,
        name: 'One',
        url: 'https://youtu.be/dQw4w9WgXcQ',
      );
      expect(onlineTracksFromSearchItems([item, item]), hasLength(1));
      expect(
        onlineTracksFromSearchItems([
          item,
          const yt.SearchItem(
            infoType: yt.InfoType.stream,
            name: 'Two',
            url: 'https://www.youtube.com/watch?v=7FwDP17XPlk',
          ),
        ], limit: 1),
        hasLength(1),
      );
    });
  });

  group('yt-dlp search mapping', () {
    test('maps flat entries and fills missing thumbnails', () {
      final tracks = parseYtDlpOnlineSearch(<String, dynamic>{
        'entries': <dynamic>[
          <String, dynamic>{
            'id': 'dQw4w9WgXcQ',
            'title': 'Never Gonna Give You Up',
            'uploader': 'Rick Astley',
            'duration': 213.4,
          },
          <String, dynamic>{
            'id': '7FwDP17XPlk',
            'title': 'Live version',
            'channel': 'Rick Astley',
            'duration': null,
            'thumbnails': <dynamic>[
              <String, dynamic>{'url': 'https://img.test/1.jpg', 'width': 120},
              <String, dynamic>{'url': 'https://img.test/2.jpg', 'width': 480},
            ],
          },
          <String, dynamic>{'id': 'not-an-id', 'title': 'Broken'},
        ],
      });

      expect(tracks, hasLength(2));
      expect(tracks.first.videoId, 'dQw4w9WgXcQ');
      expect(tracks.first.duration, const Duration(seconds: 213));
      expect(
        tracks.first.thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg',
      );
      expect(tracks.last.uploader, 'Rick Astley');
      expect(tracks.last.thumbnailUrl, 'https://img.test/2.jpg');
    });
  });
}
