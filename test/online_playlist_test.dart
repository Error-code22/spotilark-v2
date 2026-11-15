import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/streaming/online_playlist.dart';
import 'package:spotilark/features/streaming/yt_dlp_online_playlist.dart';

void main() {
  group('YouTube playlist links', () {
    test('extracts list ids from the supported URL shapes', () {
      expect(
        youTubePlaylistIdFromUrl(
          'https://www.youtube.com/playlist?list=PL123456789',
        ),
        'PL123456789',
      );
      expect(
        youTubePlaylistIdFromUrl(
          'https://music.youtube.com/playlist?list=PL123456789&si=abc',
        ),
        'PL123456789',
      );
      expect(
        youTubePlaylistIdFromUrl(
          'https://youtu.be/dQw4w9WgXcQ?list=PL123456789',
        ),
        'PL123456789',
      );
      expect(youTubePlaylistIdFromUrl('PL123456789'), 'PL123456789');
    });

    test('rejects video-only, foreign and malformed links', () {
      expect(
        youTubePlaylistIdFromUrl('https://youtu.be/dQw4w9WgXcQ'),
        isNull,
      );
      expect(
        youTubePlaylistIdFromUrl('https://vimeo.com/playlist?list=PL123456789'),
        isNull,
      );
      expect(
        youTubePlaylistIdFromUrl('https://www.youtube.com/playlist?list=short'),
        isNull,
      );
      expect(youTubePlaylistIdFromUrl('not a link'), isNull);
    });

    test('normalizes to the canonical playlist URL', () {
      expect(
        normalizeYouTubePlaylistUrl(
          'https://youtu.be/dQw4w9WgXcQ?list=PL123456789',
        ),
        'https://www.youtube.com/playlist?list=PL123456789',
      );
      expect(normalizeYouTubePlaylistUrl('PL123456789'), isNotNull);
      expect(normalizeYouTubePlaylistUrl('https://youtu.be/dQw4w9WgXcQ'),
          isNull);
    });
  });

  group('yt-dlp flat playlist parser', () {
    test('maps entries, dedupes ids and falls back to YouTube thumbnails',
        () {
      final playlist = parseYtDlpPlaylist(
        {
          'title': 'Road trip',
          'uploader': 'Uploader',
          'entries': [
            {
              'id': 'dQw4w9WgXcQ',
              'title': 'First',
              'uploader': 'Rick',
              'duration': 213,
              'thumbnails': [
                {'url': 'https://img.test/small.jpg', 'width': 120},
                {'url': 'https://img.test/large.jpg', 'width': 480},
              ],
            },
            // Duplicate id: dropped.
            {'id': 'dQw4w9WgXcQ', 'title': 'First again'},
            // Missing id, but a watch URL still identifies it.
            {'url': 'https://www.youtube.com/watch?v=abcdefghijk', 'title': 'Second'},
            // Malformed row: dropped.
            {'id': 'too-short', 'title': 'Nope'},
            {'title': 'No identity'},
          ],
        },
        sourceUrl: 'https://www.youtube.com/playlist?list=PL123456789',
      );

      expect(playlist.title, 'Road trip');
      expect(playlist.uploader, 'Uploader');
      expect(playlist.tracks, hasLength(2));

      final first = playlist.tracks.first;
      expect(first.videoId, 'dQw4w9WgXcQ');
      expect(first.title, 'First');
      expect(first.uploader, 'Rick');
      expect(first.duration, const Duration(seconds: 213));
      expect(first.thumbnailUrl, 'https://img.test/large.jpg');

      final second = playlist.tracks.last;
      expect(second.videoId, 'abcdefghijk');
      expect(second.thumbnailUrl, contains('abcdefghijk'));
    });

    test('honours the import cap', () {
      final playlist = parseYtDlpPlaylist(
        {
          'title': 'Long',
          'entries': [
            for (var i = 0; i < 10; i++)
              {'id': 'video00000$i', 'title': 'Track $i'},
          ],
        },
        sourceUrl: 'https://www.youtube.com/playlist?list=PL123456789',
        limit: 3,
      );

      expect(playlist.tracks, hasLength(3));
    });
  });
}
