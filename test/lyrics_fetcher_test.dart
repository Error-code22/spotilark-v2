// M8d — the online lyrics chain, tested with MockClient (no live network):
// SyncLRC word-level first, LRCLIB synced/plain, search fallback, Lyrics.ovh
// plain, the optional Genius step, and the failed-vs-notFound distinction the
// page words differently.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/lyrics/lyrics_fetcher.dart';

const _synced =
    '[00:01.00]Is this the real life?\n[00:05.00]Is this just fantasy?';
const _geniusHtml =
    '<div data-lyrics-container="true" class="Lyrics__Container">'
    'Is this the real life?<br/>Is this just fantasy?</div>';

Track _track({
  String title = 'Bohemian Rhapsody',
  String artist = 'Queen',
  String album = 'A Night at the Opera',
  int durationMs = 354000,
}) => Track(
  id: 1,
  title: title,
  artist: artist,
  album: album,
  durationMs: durationMs,
  sizeBytes: 1024,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: 'audio/mpeg',
  isVideo: false,
  folderPath: '/music',
  fileName: 'track.mp3',
  isHidden: false,
  isUserHidden: false,
  isFavorite: false,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  isHiddenSuppressed: false,
  playCount: 0,
  isDeleted: false,
);

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'LRCLIB exact match: synced LRC wins and short-circuits the chain',
    () async {
      final log = <String>[];
      final client = MockClient((request) async {
        log.add(request.url.toString());
        if (request.url.host == 'lrclib.net' &&
            request.url.path == '/api/get') {
          expect(request.url.queryParameters['artist_name'], 'Queen');
          expect(
            request.url.queryParameters['album_name'],
            'A Night at the Opera',
          );
          expect(request.url.queryParameters['duration'], '354');
          expect(request.headers['User-Agent'], 'Spotilark/0.1');
          return _json({
            'instrumental': false,
            'syncedLyrics': _synced,
            'plainLyrics': 'Is this the real life?...',
          });
        }
        return http.Response('{}', 404);
      });

      final result = await LyricsFetcher(client).fetch(_track());

      expect(result.status, LyricsFetchStatus.found);
      expect(result.source, 'LRCLIB');
      expect(result.document!.isSynced, isTrue);
      expect(result.document!.lines, hasLength(2));
      expect(result.document!.lines.first.timeMs, 1000);
      expect(result.lrcText, contains('real life'));
      expect(
        log.where((url) => url.contains('lrclib.net')),
        hasLength(1),
        reason: 'a hit must not call later sources',
      );
    },
  );

  test('SyncLRC karaoke wins and exposes word timings', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'api.synclrc.dev') {
        expect(request.url.path, '/lyrics');
        expect(request.url.queryParameters['track'], 'Bohemian Rhapsody');
        expect(request.url.queryParameters['artist'], 'Queen');
        expect(request.url.queryParameters['duration'], '354');
        return _json({
          'instrumental': false,
          'karaoke':
              '[00:01.00]<00:01.00>Is <00:01.20>this\n'
              '[00:05.00]<00:05.00>Just <00:05.30>fantasy',
          'synced': '[00:01.00]Is this\n[00:05.00]Just fantasy',
          'plain': 'Is this\nJust fantasy',
        });
      }
      return _json({
        'instrumental': false,
        'syncedLyrics': _synced,
        'plainLyrics': null,
      });
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'SyncLRC');
    expect(result.isWordByWord, isTrue);
    expect(result.document!.lines, hasLength(2));
    expect(result.document!.lines.first.text, 'Is this');
    expect(result.document!.lines.first.words, hasLength(2));
    expect(result.document!.lines.first.words.first.timeMs, 1000);
    expect(result.document!.lines.first.words.last.timeMs, 1200);
  });

  test('SyncLRC rate-limited → LRCLIB is still the safety net', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'api.synclrc.dev') {
        return http.Response('Too Many Requests', 429);
      }
      if (request.url.host == 'lrclib.net' && request.url.path == '/api/get') {
        return _json({
          'instrumental': false,
          'syncedLyrics': _synced,
          'plainLyrics': null,
        });
      }
      return http.Response('{}', 404);
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'LRCLIB');
    expect(result.isWordByWord, isFalse);
  });

  test('exact 404 → search, preferring the first SYNCED result', () async {
    final client = MockClient((request) async {
      if (request.url.host != 'lrclib.net') {
        return http.Response('{}', 404);
      }
      if (request.url.path == '/api/get') return http.Response('{}', 404);
      if (request.url.path == '/api/search') {
        expect(request.url.queryParameters['q'], 'Bohemian Rhapsody Queen');
        return _json([
          {
            'instrumental': false,
            'syncedLyrics': null,
            'plainLyrics': 'plain only',
          },
          {'instrumental': false, 'syncedLyrics': _synced, 'plainLyrics': null},
        ]);
      }
      return http.Response('{}', 404);
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'LRCLIB');
    expect(result.document!.isSynced, isTrue);
    expect(result.document!.lines.first.text, 'Is this the real life?');
  });

  test('plain-only LRCLIB hit parses as a plain document', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'lrclib.net') {
        return _json({
          'instrumental': false,
          'syncedLyrics': null,
          'plainLyrics': 'some words\nmore words',
        });
      }
      return http.Response('{}', 404);
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'LRCLIB');
    expect(result.document!.isSynced, isFalse);
    expect(result.document!.plainLines, ['some words', 'more words']);
  });

  test('LRCLIB empty → Lyrics.ovh plain text is the last resort', () async {
    final log = <String>[];
    final client = MockClient((request) async {
      log.add(request.url.host);
      if (request.url.host == 'api.lyrics.ovh') {
        return _json({'lyrics': 'ovh line one\r\novh line two'});
      }
      return http.Response('{}', 404);
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'Lyrics.ovh');
    expect(result.document!.isSynced, isFalse);
    expect(result.document!.plainLines, ['ovh line one', 'ovh line two']);
    expect(
      log.where((h) => h == 'lrclib.net'),
      hasLength(2),
      reason: 'exact lookup then search before the fallback',
    );
  });

  test('everyone answers "no match" → notFound (not failed)', () async {
    final client = MockClient((_) async => http.Response('{}', 404));

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.notFound);
    expect(result.document, isNull);
    expect(result.lrcText, isNull);
  });

  test('every source throws → failed', () async {
    final client = MockClient(
      (_) async => throw http.ClientException('offline'),
    );

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.failed);
    expect(result.document, isNull);
  });

  test('instrumental is treated as no lyrics', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/get') {
        return _json({
          'instrumental': true,
          'syncedLyrics': null,
          'plainLyrics': null,
        });
      }
      if (request.url.path == '/api/search') return _json([]);
      return http.Response('{}', 404);
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.notFound);
  });

  test(
    'with a token, Genius scrapes plain lyrics and skips Lyrics.ovh',
    () async {
      final hosts = <String>[];
      final client = MockClient((request) async {
        hosts.add(request.url.host);
        if (request.url.host == 'api.genius.com') {
          expect(request.headers['Authorization'], 'Bearer TOK');
          return _json({
            'response': {
              'hits': [
                {
                  'result': {
                    'url': 'https://genius.com/Queen-bohemian-rhapsody-lyrics',
                  },
                },
              ],
            },
          });
        }
        if (request.url.host == 'genius.com') {
          return http.Response(_geniusHtml, 200);
        }
        if (request.url.host == 'api.lyrics.ovh') {
          return _json({'lyrics': 'should not be reached'});
        }
        return http.Response('{}', 404); // LRCLIB has nothing
      });

      final result = await LyricsFetcher(
        client,
        geniusToken: 'TOK',
      ).fetch(_track());

      expect(result.status, LyricsFetchStatus.found);
      expect(result.source, 'Genius');
      expect(result.document!.isSynced, isFalse);
      expect(result.document!.plainLines, [
        'Is this the real life?',
        'Is this just fantasy?',
      ]);
      expect(hosts, isNot(contains('api.lyrics.ovh')));
    },
  );

  test('without a token, Genius is never contacted', () async {
    final hosts = <String>[];
    final client = MockClient((request) async {
      hosts.add(request.url.host);
      if (request.url.host == 'api.lyrics.ovh') {
        return _json({'lyrics': 'fallback words'});
      }
      return http.Response('{}', 404);
    });

    final result = await LyricsFetcher(client).fetch(_track());

    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'Lyrics.ovh');
    expect(hosts, isNot(contains('api.genius.com')));
    expect(hosts, isNot(contains('genius.com')));
  });
}
