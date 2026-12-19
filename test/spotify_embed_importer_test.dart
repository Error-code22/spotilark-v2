import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/streaming/online_playlist.dart';
import 'package:spotilark/features/streaming/spotify_playlist.dart';
import 'package:spotilark/features/streaming/spotify_url_importer.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

String _embedHtml({
  String title = 'Today\u2019s Top Hits',
  String? coverUrl =
      'https://i.scdn.co/image/ab67706f0000000221a4937872f1dc81e2f37cd1',
  List<Map<String, Object?>>? tracks,
}) {
  final data = {
    'props': {
      'pageProps': {
        'state': {
          'data': {
            'entity': {
              'title': title,
              'name': title,
              'coverArt': {
                'sources': [
                  if (coverUrl != null) {'url': coverUrl},
                ],
              },
              'trackList':
                  tracks ??
                  [
                    {
                      'title': 'VOGUE (feat. Tame Impala & FKA Twigs)',
                      'subtitle':
                          'Don Toliver,\u00a0Tame Impala,\u00a0FKA twigs',
                      'duration': 187906,
                    },
                    {
                      'title': 'Track Two',
                      'subtitle': 'Artist Two',
                      'duration': 120000,
                    },
                  ],
            },
          },
        },
      },
    },
  };
  return '<html><head><script id="__NEXT_DATA__" '
      'type="application/json">${jsonEncode(data)}</script></head>'
      '<body></body></html>';
}

void main() {
  group('parseSpotifyPlaylistEmbedHtml', () {
    test('extracts title, cover, artist text, and duration', () {
      final playlist = parseSpotifyPlaylistEmbedHtml(_embedHtml());

      expect(playlist.title, 'Today\u2019s Top Hits');
      expect(
        playlist.thumbnailUrl,
        'https://i.scdn.co/image/ab67706f0000000221a4937872f1dc81e2f37cd1',
      );
      expect(playlist.tracks, hasLength(2));
      expect(
        playlist.tracks.first.title,
        'VOGUE (feat. Tame Impala & FKA Twigs)',
      );
      expect(
        playlist.tracks.first.artist,
        'Don Toliver, Tame Impala, FKA twigs',
      );
      expect(playlist.tracks.first.durationMs, 187906);
      expect(playlist.tracks[1].durationMs, 120000);
    });

    test('normalizes whitespace and skips duplicate entries', () {
      final html = _embedHtml(
        title: '  Chill   Mix  ',
        coverUrl: null,
        tracks: [
          {
            'title': '  Song\u00a0One ',
            'subtitle': 'Artist\u00a0One',
            'duration': 1000,
          },
          {'title': 'Song One', 'subtitle': 'Artist One', 'duration': 1000},
        ],
      );
      final playlist = parseSpotifyPlaylistEmbedHtml(html);

      expect(playlist.title, 'Chill Mix');
      expect(playlist.thumbnailUrl, isNull);
      expect(playlist.tracks, hasLength(1));
      expect(playlist.tracks.single.title, 'Song One');
      expect(playlist.tracks.single.artist, 'Artist One');
    });

    test('rejects a page without __NEXT_DATA__', () {
      expect(
        () => parseSpotifyPlaylistEmbedHtml('<html><body>Login</body></html>'),
        throwsA(
          isA<OnlinePlaylistException>().having(
            (e) => e.message,
            'message',
            contains('Could not find playlist data'),
          ),
        ),
      );
    });

    test('rejects malformed JSON', () {
      const html =
          '<script id="__NEXT_DATA__" type="application/json">{oops</script>';
      expect(
        () => parseSpotifyPlaylistEmbedHtml(html),
        throwsA(
          isA<OnlinePlaylistException>().having(
            (e) => e.message,
            'message',
            'Failed to parse playlist data.',
          ),
        ),
      );
    });

    test('rejects an empty or missing track list', () {
      expect(
        () => parseSpotifyPlaylistEmbedHtml(_embedHtml(tracks: [])),
        throwsA(
          isA<OnlinePlaylistException>().having(
            (e) => e.message,
            'message',
            contains('No tracks found'),
          ),
        ),
      );
    });
  });

  group('EmbedSpotifyPlaylistImporter', () {
    test('fetches the embed URL and maps failures', () async {
      final requested = <Uri>[];
      final importer = EmbedSpotifyPlaylistImporter(
        fetchHtml: (uri) async {
          requested.add(uri);
          return _embedHtml();
        },
      );

      final playlist = await importer.importPlaylist(
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc',
      );

      expect(
        requested.single.toString(),
        'https://open.spotify.com/embed/playlist/37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(playlist.title, 'Today\u2019s Top Hits');
      expect(playlist.tracks, hasLength(2));
    });

    test('rejects a non-Spotify link before any network call', () async {
      var called = false;
      final importer = EmbedSpotifyPlaylistImporter(
        fetchHtml: (_) async {
          called = true;
          return '';
        },
      );

      await expectLater(
        importer.importPlaylist('https://example.com/playlist/abc'),
        throwsA(isA<OnlinePlaylistException>()),
      );
      expect(called, isFalse);
    });

    test('maps a timeout to a readable OnlinePlaylistException', () async {
      final importer = EmbedSpotifyPlaylistImporter(
        fetchHtml: (_) => Completer<String>().future,
        timeout: const Duration(milliseconds: 10),
      );

      await expectLater(
        importer.importPlaylist(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
        ),
        throwsA(
          isA<OnlinePlaylistException>().having(
            (e) => e.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
    });

    test('maps a network error to a readable message', () async {
      final importer = EmbedSpotifyPlaylistImporter(
        fetchHtml: (_) async => throw Exception('offline'),
      );

      await expectLater(
        importer.importPlaylist(
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
        ),
        throwsA(
          isA<OnlinePlaylistException>().having(
            (e) => e.message,
            'message',
            contains('Could not reach Spotify'),
          ),
        ),
      );
    });
  });

  test('provider serves the embed importer on every platform', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(spotifyPlaylistImporterProvider),
      isA<EmbedSpotifyPlaylistImporter>(),
    );
  });

  group('spotifyPlaylistIdFromUrl', () {
    const id = '37i9dQZF1DXcBWIGoYBM5M';

    test('parses canonical, share-query, and bare-id forms', () {
      expect(
        spotifyPlaylistIdFromUrl('https://open.spotify.com/playlist/$id'),
        id,
      );
      expect(
        spotifyPlaylistIdFromUrl('https://open.spotify.com/playlist/$id?si=ab'),
        id,
      );
      expect(spotifyPlaylistIdFromUrl(' $id '), id);
    });

    test('parses locale-prefixed, embed, legacy user, and app URIs', () {
      expect(
        spotifyPlaylistIdFromUrl(
          'https://open.spotify.com/intl-pt/playlist/$id?si=xyz',
        ),
        id,
      );
      expect(
        spotifyPlaylistIdFromUrl('https://open.spotify.com/embed/playlist/$id'),
        id,
      );
      expect(
        spotifyPlaylistIdFromUrl(
          'https://open.spotify.com/user/someone/playlist/$id',
        ),
        id,
      );
      expect(spotifyPlaylistIdFromUrl('spotify:playlist:$id'), id);
    });

    test('rejects non-Spotify hosts, non-playlist paths, and bad ids', () {
      expect(spotifyPlaylistIdFromUrl('https://example.com/playlist/$id'), isNull);
      expect(
        spotifyPlaylistIdFromUrl('https://open.spotify.com/album/$id'),
        isNull,
      );
      expect(
        spotifyPlaylistIdFromUrl('https://open.spotify.com/playlist/short'),
        isNull,
      );
      expect(spotifyPlaylistIdFromUrl('spotify:album:$id'), isNull);
      expect(spotifyPlaylistIdFromUrl('not a link'), isNull);
    });

    test('normalizes to the canonical playlist URL', () {
      expect(
        normalizeSpotifyPlaylistUrl(
          'https://open.spotify.com/intl-en/playlist/$id?si=1',
        ),
        'https://open.spotify.com/playlist/$id',
      );
    });
  });
}
