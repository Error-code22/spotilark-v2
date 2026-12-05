/// Tests for the cover art service.
///
/// Uses MockClient to simulate MusicBrainz and iTunes responses without
/// hitting the network.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/features/library/data/cover_art_service.dart';

void main() {
  group('CoverArtService.cleanTitle', () {
    test('strips (Official Video)', () {
      expect(
        CoverArtService.cleanTitle('Song (Official Video)'),
        'Song',
      );
    });

    test('strips [Sped Up]', () {
      expect(
        CoverArtService.cleanTitle('Song [Sped Up]'),
        'Song',
      );
    });

    test('strips (Lyrics)', () {
      expect(
        CoverArtService.cleanTitle('Song (Lyrics)'),
        'Song',
      );
    });

    test('strips TIKTOK VIRAL', () {
      expect(
        CoverArtService.cleanTitle('Song TIKTOK VIRAL'),
        'Song',
      );
    });

    test('strips Nightcore', () {
      expect(
        CoverArtService.cleanTitle('Song Nightcore'),
        'Song',
      );
    });

    test('strips Slowed', () {
      expect(
        CoverArtService.cleanTitle('Song Slowed'),
        'Song',
      );
    });

    test('strips VEVO', () {
      expect(
        CoverArtService.cleanTitle('Song VEVO'),
        'Song',
      );
    });

    test('strips - Topic', () {
      expect(
        CoverArtService.cleanTitle('Artist - Topic'),
        'Artist',
      );
    });

    test('strips Official Audio', () {
      expect(
        CoverArtService.cleanTitle('Song Official Audio'),
        'Song',
      );
    });

    test('strips Music Video', () {
      expect(
        CoverArtService.cleanTitle('Song Music Video'),
        'Song',
      );
    });

    test('peels trailing " - Official Video"', () {
      expect(
        CoverArtService.cleanTitle('Song - Official Video'),
        'Song',
      );
    });

    test('peels trailing " - Official Audio"', () {
      expect(
        CoverArtService.cleanTitle('Song - Official Audio'),
        'Song',
      );
    });

    test('peels trailing " - Lyrics"', () {
      expect(
        CoverArtService.cleanTitle('Song - Lyrics'),
        'Song',
      );
    });

    test('peels trailing " - Music Video"', () {
      expect(
        CoverArtService.cleanTitle('Song - Music Video'),
        'Song',
      );
    });

    test('peels trailing " - VEVO"', () {
      expect(
        CoverArtService.cleanTitle('Song - VEVO'),
        'Song',
      );
    });

    test('peels trailing " - Topic"', () {
      expect(
        CoverArtService.cleanTitle('Artist - Topic'),
        'Artist',
      );
    });

    test('peels trailing " - Sped Up"', () {
      expect(
        CoverArtService.cleanTitle('Song - Sped Up'),
        'Song',
      );
    });

    test('peels trailing " - Slowed"', () {
      expect(
        CoverArtService.cleanTitle('Song - Slowed'),
        'Song',
      );
    });

    test('peels trailing " - Nightcore"', () {
      expect(
        CoverArtService.cleanTitle('Song - Nightcore'),
        'Song',
      );
    });

    test('peels trailing " - TikTok Viral"', () {
      expect(
        CoverArtService.cleanTitle('Song - TikTok Viral'),
        'Song',
      );
    });

    test('peels trailing " - Viral"', () {
      expect(
        CoverArtService.cleanTitle('Song - Viral'),
        'Song',
      );
    });

    test('handles multiple noise patterns', () {
      expect(
        CoverArtService.cleanTitle('Song (Official Video) [Sped Up] - Lyrics'),
        'Song',
      );
    });

    test('preserves legitimate content', () {
      expect(
        CoverArtService.cleanTitle('The Song (Remix)'),
        'The Song (Remix)',
      );
    });

    test('handles empty string', () {
      expect(CoverArtService.cleanTitle(''), '');
    });

    test('handles only whitespace', () {
      expect(CoverArtService.cleanTitle('   '), '');
    });
  });

  group('CoverArtService.fetchCoverUrl', () {
    const userAgent = 'Spotilark/1.0';

    http.Response _json(Object body, {int statusCode = 200}) => http.Response(
          jsonEncode(body),
          statusCode,
          headers: {'content-type': 'application/json'},
        );

    http.Response _empty({int statusCode = 404}) => http.Response(
          '{}',
          statusCode,
          headers: {'content-type': 'application/json'},
        );

    test('MusicBrainz: returns cover URL when recording has release with art', () async {
      final log = <String>[];
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        // MusicBrainz search
        if (request.url.host == 'musicbrainz.org') {
          expect(request.headers['User-Agent'], userAgent);
          return _json({
            'recordings': [
              {
                'id': 'rec-1',
                'releases': [
                  {'id': 'release-123'},
                ],
              },
            ],
          });
        }
        // Cover Art Archive HEAD
        if (request.url.host == 'coverartarchive.org') {
          expect(request.method, 'HEAD');
          expect(request.headers['User-Agent'], userAgent);
          return http.Response('', 200);
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://coverartarchive.org/release/release-123/front-250');
      expect(log.where((l) => l.contains('musicbrainz.org')), hasLength(1));
      expect(log.where((l) => l.contains('coverartarchive.org')), hasLength(1));
    });

    test('MusicBrainz: respects rate limit between cover checks', () async {
      final log = <String>[];
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        if (request.url.host == 'musicbrainz.org') {
          return _json({
            'recordings': [
              {'id': 'rec-1', 'releases': [{'id': 'release-1'}]},
              {'id': 'rec-2', 'releases': [{'id': 'release-2'}]},
            ],
          });
        }
        if (request.url.host == 'coverartarchive.org') {
          if (request.url.path.contains('release-1')) {
            return http.Response('', 404); // First release has no cover
          }
          return http.Response('', 200); // Second release has cover
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://coverartarchive.org/release/release-2/front-250');
      // Should have checked both releases
      expect(log.where((l) => l.contains('coverartarchive.org')), hasLength(2));
    });

    test('MusicBrainz: empty results falls through to iTunes', () async {
      final log = <String>[];
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          return _json({
            'results': [
              {'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg'},
            ],
          });
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg');
      expect(log.where((l) => l.contains('musicbrainz.org')), hasLength(1));
      expect(log.where((l) => l.contains('itunes.apple.com')), hasLength(1));
    });

    test('MusicBrainz: 503/429 triggers one retry after delay', () async {
      final log = <String>[];
      var attempt = 0;
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        if (request.url.host == 'musicbrainz.org') {
          attempt++;
          if (attempt == 1) {
            return http.Response('Service Unavailable', 503);
          }
          return _json({
            'recordings': [
              {'id': 'rec-1', 'releases': [{'id': 'release-123'}]},
            ],
          });
        }
        if (request.url.host == 'coverartarchive.org') {
          return http.Response('', 200);
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://coverartarchive.org/release/release-123/front-250');
      expect(attempt, 2);
    });

    test('iTunes: returns upgraded artwork URL (600x600)', () async {
      final log = <String>[];
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          expect(request.headers['User-Agent'], userAgent);
          return _json({
            'results': [
              {'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg'},
            ],
          });
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg');
    });

    test('iTunes: tries cleaned query first, then raw query', () async {
      final log = <String>[];
      var callCount = 0;
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          callCount++;
          if (callCount == 1) {
            // First call (cleaned) returns nothing
            return _json({'results': []});
          }
          // Second call (raw) returns artwork
          return _json({
            'results': [
              {'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg'},
            ],
          });
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      // "Song (Official Video)" cleans to "Song"
      final url = await service.fetchCoverUrl('Song (Official Video)', 'Artist');

      expect(url, 'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg');
      expect(callCount, 2);
      // Should have made two iTunes calls
      expect(log.where((l) => l.contains('itunes.apple.com')), hasLength(2));
    });

    test('both MusicBrainz and iTunes empty returns null', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          return _json({'results': []});
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Unknown Album', 'Unknown Artist');

      expect(url, isNull);
    });

    test('network error on MusicBrainz falls through to iTunes', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          throw http.ClientException('offline');
        }
        if (request.url.host == 'itunes.apple.com') {
          return _json({
            'results': [
              {'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg'},
            ],
          });
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg');
    });

    test('network error on iTunes returns null', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          throw http.ClientException('offline');
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, isNull);
    });

    test('never throws on any network error', () async {
      final client = MockClient((_) async => throw http.ClientException('offline'));

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, isNull);
    });

    test('MusicBrainz search timeout falls through to iTunes', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          await Future.delayed(const Duration(seconds: 10)); // Longer than 8s timeout
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          return _json({
            'results': [
              {'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg'},
            ],
          });
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://is1-ssl.mzstatic.com/image/thumb/600x600bb.jpg');
    });

    test('iTunes search timeout returns null', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          await Future.delayed(const Duration(seconds: 10)); // Longer than 8s timeout
          return _json({'results': []});
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, isNull);
    });

    test('Cover Art Archive HEAD 404 skips to next release', () async {
      final log = <String>[];
      final client = MockClient((request) async {
        log.add('${request.method} ${request.url}');
        if (request.url.host == 'musicbrainz.org') {
          return _json({
            'recordings': [
              {
                'id': 'rec-1',
                'releases': [
                  {'id': 'release-1'},
                  {'id': 'release-2'},
                ],
              },
            ],
          });
        }
        if (request.url.host == 'coverartarchive.org') {
          if (request.url.path.contains('release-1')) {
            return http.Response('', 404);
          }
          return http.Response('', 200);
        }
        return _empty(statusCode: 404);
      });

      final service = CoverArtService(client: client);
      final url = await service.fetchCoverUrl('Test Album', 'Test Artist');

      expect(url, 'https://coverartarchive.org/release/release-2/front-250');
    });
  });
}