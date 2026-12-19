/// Cover art lookup statuses, negative cache, backfill loop, and the DB query
/// that feeds it.
///
/// No test touches the network or the user's real app-data folder: catalog
/// responses come from MockClient, and caches live in temp directories.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/album_art_cache.dart';
import 'package:spotilark/features/library/data/album_art_source.dart';
import 'package:spotilark/features/library/data/art_cache.dart';
import 'package:spotilark/features/library/data/cover_art_miss_store.dart';
import 'package:spotilark/features/library/data/cover_art_providers.dart';
import 'package:spotilark/features/library/data/cover_art_service.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/data/library_scan_models.dart';

import 'support/fake_library_scanner.dart';

http.Response _json(Object body, {int statusCode = 200}) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> _musicBrainzRecording(String releaseId) => {
  'recordings': [
    {
      'id': 'rec-$releaseId',
      'releases': [
        {'id': releaseId},
      ],
    },
  ],
};

Map<String, Object?> _iTunesHit(String artworkUrl) => {
  'results': [
    {'artworkUrl100': artworkUrl},
  ],
};

Future<void> _waitUntil(
  bool Function() condition, {
  required String reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  group('CoverArtService.lookup', () {
    test(
      'finds an album cover through MusicBrainz and reports the source',
      () async {
        var musicBrainzCalls = 0;
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            musicBrainzCalls++;
            final query = request.url.queryParameters['query']!;
            expect(query, contains('recording:"Test Album"'));
            expect(query, contains('artist:"Test Artist"'));
            return _json(_musicBrainzRecording('release-1'));
          }
          if (request.url.host == 'coverartarchive.org') {
            expect(request.method, 'HEAD');
            return http.Response('', 200);
          }
          fail('unexpected request ${request.method} ${request.url}');
        });

        final result = await CoverArtService(
          client: client,
        ).lookup(album: 'Test Album', artist: 'Test Artist');

        expect(result.status, CoverArtLookupStatus.found);
        expect(
          result.url,
          'https://coverartarchive.org/release/release-1/front-250',
        );
        expect(result.source, 'MusicBrainz');
        expect(musicBrainzCalls, 1);
      },
    );

    test(
      'falls back to a song-title search when the album leg misses',
      () async {
        final log = <String>[];
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            log.add('mb:${request.url.queryParameters['query']}');
            return _json({'recordings': []});
          }
          if (request.url.host == 'itunes.apple.com') {
            final term = request.url.queryParameters['term']!;
            log.add('itunes:$term');
            if (term == 'Artist Hidden Track') {
              return _json(_iTunesHit('https://img.test/art/100x100bb.jpg'));
            }
            return _json({'results': []});
          }
          fail('unexpected request ${request.method} ${request.url}');
        });

        final result = await CoverArtService(
          client: client,
        ).lookup(album: 'Empty Album', artist: 'Artist', title: 'Hidden Track');

        expect(result.status, CoverArtLookupStatus.found);
        expect(result.source, 'iTunes');
        expect(result.url, 'https://img.test/art/600x600bb.jpg');
        expect(log, [
          'mb:recording:"Empty Album" AND artist:"Artist"',
          'itunes:Artist Empty Album',
          'mb:recording:"Hidden Track" AND artist:"Artist"',
          'itunes:Artist Hidden Track',
        ]);
      },
    );

    test('looks up a title directly when the album tag is blank', () async {
      final mbQueries = <String>[];
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          mbQueries.add(request.url.queryParameters['query']!);
          return _json(_musicBrainzRecording('release-2'));
        }
        if (request.url.host == 'coverartarchive.org') {
          return http.Response('', 200);
        }
        fail('unexpected request ${request.method} ${request.url}');
      });

      final result = await CoverArtService(
        client: client,
      ).lookup(album: '   ', artist: 'Artist', title: 'Hidden Track');

      expect(result.status, CoverArtLookupStatus.found);
      expect(result.source, 'MusicBrainz');
      expect(
        result.url,
        'https://coverartarchive.org/release/release-2/front-250',
      );
      expect(mbQueries, ['recording:"Hidden Track" AND artist:"Artist"']);
    });

    test('definitive empty catalog answers are notFound', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          return _json({'results': []});
        }
        fail('unexpected request ${request.method} ${request.url}');
      });

      final result = await CoverArtService(
        client: client,
      ).lookup(album: 'Nobody Has This', artist: 'Unknown Artist');

      expect(result.status, CoverArtLookupStatus.notFound);
      expect(result.url, isNull);
      expect(result.source, isNull);
    });

    test('a transport failure everywhere is failed, not notFound', () async {
      final client = MockClient(
        (_) async => throw http.ClientException('offline'),
      );

      final result = await CoverArtService(
        client: client,
      ).lookup(album: 'Nobody Has This', artist: 'Unknown Artist');

      expect(result.status, CoverArtLookupStatus.failed);
      expect(result.url, isNull);
      expect(result.source, isNull);
    });

    test(
      'one reachable catalog with no match makes the lookup notFound',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            throw http.ClientException('musicbrainz unreachable');
          }
          if (request.url.host == 'itunes.apple.com') {
            return _json({'results': []});
          }
          fail('unexpected request ${request.method} ${request.url}');
        });

        final result = await CoverArtService(
          client: client,
        ).lookup(album: 'Nobody Has This', artist: 'Unknown Artist');

        expect(result.status, CoverArtLookupStatus.notFound);
      },
    );

    test('server errors on every catalog make the lookup failed', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          return http.Response('server error', 500);
        }
        if (request.url.host == 'itunes.apple.com') {
          return http.Response('server error', 500);
        }
        fail('unexpected request ${request.method} ${request.url}');
      });

      final result = await CoverArtService(
        client: client,
      ).lookup(album: 'Some Album', artist: 'Some Artist');

      expect(result.status, CoverArtLookupStatus.failed);
    });

    test(
      'malformed MusicBrainz JSON does not throw and falls to iTunes',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            return http.Response(
              'this is not json',
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.host == 'itunes.apple.com') {
            return _json({'results': []});
          }
          fail('unexpected request ${request.method} ${request.url}');
        });

        final result = await CoverArtService(
          client: client,
        ).lookup(album: 'Some Album', artist: 'Some Artist');

        expect(result.status, CoverArtLookupStatus.notFound);
      },
    );
  });

  group('CoverArtMissStore', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('spotilark_miss_store_');
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test(
      'round-trips misses and writes the file in the support root',
      () async {
        final store = CoverArtMissStore(dir);
        final now = DateTime.now().millisecondsSinceEpoch;
        final checkedAt = now - 1000;
        final miss = CoverArtMiss(
          album: 'Album',
          artist: 'Artist',
          title: 'Title',
          checkedAtMs: checkedAt,
        );

        await store.write({7: miss}, nowMs: now, ttl: const Duration(days: 60));

        final file = File(p.join(dir.path, CoverArtMissStore.fileName));
        expect(file.existsSync(), isTrue);
        expect(
          File(
            p.join(dir.path, 'album_art', CoverArtMissStore.fileName),
          ).existsSync(),
          isFalse,
          reason: 'never inside album_art/, which prune treats as cover bytes',
        );

        final loaded = await CoverArtMissStore(dir).read();
        expect(loaded.keys, [7]);
        expect(loaded[7]!.album, 'Album');
        expect(loaded[7]!.artist, 'Artist');
        expect(loaded[7]!.title, 'Title');
        expect(loaded[7]!.checkedAtMs, checkedAt);
      },
    );

    test('lazy store resolves its directory on first use', () async {
      var resolved = 0;
      final store = CoverArtMissStore.lazy(() async {
        resolved++;
        return dir;
      });
      final now = DateTime.now().millisecondsSinceEpoch;

      expect(await store.read(), isEmpty);
      expect(resolved, 1);

      await store.write({
        3: CoverArtMiss(album: 'A', artist: '', checkedAtMs: now),
      }, nowMs: now);
      expect((await store.read())[3]!.album, 'A');
      expect(resolved, greaterThanOrEqualTo(1));
    });

    test('freshness requires the same metadata and an age under TTL', () {
      const miss = CoverArtMiss(
        album: 'Album',
        artist: 'Artist',
        title: 'Title',
        checkedAtMs: 1000,
      );
      const ttl = Duration(milliseconds: 100);

      expect(
        miss.isFresh(
          album: 'Album',
          artist: 'Artist',
          title: 'Title',
          nowMs: 1050,
          ttl: ttl,
        ),
        isTrue,
      );
      expect(
        miss.isFresh(
          album: 'Album',
          artist: 'Artist',
          title: 'Title',
          nowMs: 1100,
          ttl: ttl,
        ),
        isFalse,
        reason: 'at TTL the miss is stale',
      );
      expect(
        miss.isFresh(
          album: 'Album',
          artist: 'Artist',
          title: 'Title',
          nowMs: 999,
          ttl: ttl,
        ),
        isFalse,
        reason: 'a future timestamp is not fresh',
      );
      expect(
        miss.isFresh(
          album: 'Other Album',
          artist: 'Artist',
          title: 'Title',
          nowMs: 1050,
          ttl: ttl,
        ),
        isFalse,
      );
      expect(
        miss.isFresh(
          album: 'Album',
          artist: 'Other Artist',
          title: 'Title',
          nowMs: 1050,
          ttl: ttl,
        ),
        isFalse,
      );
      expect(
        miss.isFresh(
          album: 'Album',
          artist: 'Artist',
          title: 'Other Title',
          nowMs: 1050,
          ttl: ttl,
        ),
        isFalse,
      );

      const albumless = CoverArtMiss(
        album: 'Album',
        artist: '',
        title: '',
        checkedAtMs: 1000,
      );
      expect(
        albumless.isFresh(album: 'Album', nowMs: 1050, ttl: ttl),
        isTrue,
        reason: 'null artist/title match empty stored metadata',
      );
    });

    test('write prunes expired and future-dated misses', () async {
      final store = CoverArtMissStore(dir);
      const day = Duration(days: 1);
      final now = DateTime.now().millisecondsSinceEpoch;
      final dayMs = day.inMilliseconds;

      await store.write({
        1: CoverArtMiss(album: 'Fresh', artist: '', checkedAtMs: now - dayMs),
        2: CoverArtMiss(
          album: 'Old',
          artist: '',
          checkedAtMs: now - 20 * dayMs,
        ),
        3: CoverArtMiss(album: 'Future', artist: '', checkedAtMs: now + dayMs),
      }, nowMs: now);

      final loaded = await store.read();
      expect(loaded.keys.toSet(), {1});
    });

    test('corrupt files read as empty', () async {
      final store = CoverArtMissStore(dir);
      final file = File(p.join(dir.path, CoverArtMissStore.fileName));
      await file.writeAsString('{not json');

      expect(await store.read(), isEmpty);
    });
  });

  group('CoverArtBackfillController', () {
    late Directory cacheDir;
    late Directory supportDir;

    setUp(() {
      cacheDir = Directory.systemTemp.createTempSync(
        'spotilark_backfill_cache_',
      );
      supportDir = Directory.systemTemp.createTempSync(
        'spotilark_backfill_support_',
      );
    });

    tearDown(() {
      for (final dir in [cacheDir, supportDir]) {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    _BackfillHarness harness(http.Client client) {
      final cache = AlbumArtCache(cacheDir);
      final missStore = CoverArtMissStore(supportDir);
      final artCache = ArtCache(CachedAlbumArtSource(cache));
      final container = ProviderContainer(
        overrides: [
          albumArtCacheProvider.overrideWithValue(cache),
          artCacheProvider.overrideWithValue(artCache),
          coverArtMissStoreProvider.overrideWithValue(missStore),
          coverArtHttpClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      return _BackfillHarness(container, cache, missStore, artCache);
    }

    test(
      'downloads, caches, and refreshes UI-facing art for a found cover',
      () async {
        final coverBytes = Uint8List.fromList([11, 22, 33, 44]);
        var downloadCalls = 0;
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            return _json(_musicBrainzRecording('release-7'));
          }
          if (request.url.host == 'coverartarchive.org') {
            if (request.method == 'HEAD') return http.Response('', 200);
            downloadCalls++;
            return http.Response.bytes(
              coverBytes,
              200,
              headers: {'content-type': 'image/jpeg'},
            );
          }
          fail('unexpected request ${request.method} ${request.url}');
        });
        final h = harness(client);

        // Memoize a miss first, so the post-backfill read proves the memo was
        // seeded with the downloaded bytes.
        expect(await h.artCache.albumArt(7), isNull);

        final seen = <Uint8List?>[];
        final subscription = h.container.listen(albumArtProvider(7), (_, next) {
          if (next is AsyncData<Uint8List?>) seen.add(next.value);
        }, fireImmediately: true);
        addTearDown(subscription.close);
        await _waitUntil(
          () => seen.isNotEmpty,
          reason: 'initial albumArt miss to resolve',
        );
        expect(seen.last, isNull);

        final added = await h.controller.backfill(const [
          AlbumArtJob(albumId: 7, album: 'Test Album', artist: 'Test Artist'),
        ]);

        expect(added, 1);
        expect(downloadCalls, 1);
        final state = h.container.read(coverArtBackfillProvider);
        expect(state.status, CoverArtBackfillStatus.done);
        expect(state.total, 1);
        expect(state.processed, 1);
        expect(state.added, 1);
        expect(state.notFound, 0);
        expect(state.failed, 0);
        expect(state.offline, isFalse);
        expect(await h.cache.read(7), coverBytes);
        expect(await h.missStore.read(), isEmpty);
        expect(await h.artCache.albumArt(7), coverBytes);

        await _waitUntil(
          () => seen.isNotEmpty && seen.last != null,
          reason: 'albumArtProvider to refresh after invalidation',
        );
        expect(seen.last, coverBytes);
      },
    );

    test(
      'uses the song title for loose/obscure albums and records misses',
      () async {
        final coverBytes = Uint8List.fromList([5, 6, 7, 8]);
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            return _json({'recordings': []});
          }
          if (request.url.host == 'itunes.apple.com') {
            final term = request.url.queryParameters['term']!;
            if (term == 'Artist Hidden Track') {
              return _json(_iTunesHit('https://img.test/art/100x100bb.jpg'));
            }
            return _json({'results': []});
          }
          if (request.url.host == 'img.test') {
            expect(request.url.path, '/art/600x600bb.jpg');
            return http.Response.bytes(
              coverBytes,
              200,
              headers: {'content-type': 'image/png'},
            );
          }
          fail('unexpected request ${request.method} ${request.url}');
        });
        final h = harness(client);

        final added = await h.controller.backfill(const [
          AlbumArtJob(
            albumId: 7,
            album: 'Empty Album',
            artist: 'Artist',
            trackTitle: 'Hidden Track',
          ),
          AlbumArtJob(
            albumId: 8,
            album: 'No Cover',
            artist: 'Artist',
            trackTitle: 'Nothing',
          ),
        ]);

        expect(added, 1);
        final state = h.container.read(coverArtBackfillProvider);
        expect(state.status, CoverArtBackfillStatus.done);
        expect(state.total, 2);
        expect(state.processed, 2);
        expect(state.added, 1);
        expect(state.notFound, 1);
        expect(state.failed, 0);
        expect(state.offline, isFalse);

        expect(await h.cache.read(7), coverBytes);
        expect(await h.cache.read(8), isNull);

        final misses = await h.missStore.read();
        expect(misses.keys, [8]);
        expect(misses[8]!.album, 'No Cover');
        expect(misses[8]!.artist, 'Artist');
        expect(misses[8]!.title, 'Nothing');
      },
    );

    test(
      'skips cached art and fresh misses, but rechecks a stale miss',
      () async {
        final requests = <String>[];
        final client = MockClient((request) async {
          requests.add(
            request.url.queryParameters['query'] ??
                request.url.queryParameters['term'] ??
                request.url.path,
          );
          if (request.url.host == 'musicbrainz.org') {
            return _json({'recordings': []});
          }
          if (request.url.host == 'itunes.apple.com') {
            return _json({'results': []});
          }
          fail('unexpected request ${request.method} ${request.url}');
        });
        final h = harness(client);
        final now = DateTime.now().millisecondsSinceEpoch;
        final staleCheckedAt = now - const Duration(days: 20).inMilliseconds;

        await h.cache.write(
          1,
          Uint8List.fromList([9, 9, 9]),
          mimeType: 'image/jpeg',
        );
        await h.missStore.write(
          {
            2: CoverArtMiss(
              album: 'Fresh Miss',
              artist: 'A',
              title: '',
              checkedAtMs: now,
            ),
            3: CoverArtMiss(
              album: 'Stale Miss',
              artist: 'A',
              title: '',
              checkedAtMs: staleCheckedAt,
            ),
          },
          nowMs: now,
          ttl: const Duration(days: 60),
        );

        const jobs = [
          AlbumArtJob(albumId: 1, album: 'Cached', artist: 'A'),
          AlbumArtJob(albumId: 2, album: 'Fresh Miss', artist: 'A'),
          AlbumArtJob(albumId: 3, album: 'Stale Miss', artist: 'A'),
        ];

        final added = await h.controller.backfill(jobs);

        expect(added, 0);
        expect(requests, hasLength(2));
        expect(requests.every((q) => q.contains('Stale Miss')), isTrue);
        expect(requests.any((q) => q.contains('Cached')), isFalse);
        expect(requests.any((q) => q.contains('Fresh Miss')), isFalse);

        var state = h.container.read(coverArtBackfillProvider);
        expect(state.status, CoverArtBackfillStatus.done);
        expect(state.processed, 3);
        expect(state.added, 0);
        expect(state.notFound, 1);
        expect(state.failed, 0);
        expect(state.offline, isFalse);

        final stored = await h.missStore.read();
        expect(stored.keys.toSet(), {2, 3});
        expect(stored[3]!.checkedAtMs, greaterThan(staleCheckedAt));

        // The stale entry was refreshed, so an immediate rerun asks nobody.
        final again = await h.controller.backfill(jobs);
        expect(again, 0);
        expect(requests, hasLength(2));
        state = h.container.read(coverArtBackfillProvider);
        expect(state.status, CoverArtBackfillStatus.done);
        expect(state.processed, 3);
        expect(state.notFound, 0);
        expect(state.failed, 0);
      },
    );

    test(
      'stops the batch after three consecutive transport failures',
      () async {
        final queries = <String>[];
        final client = MockClient((request) async {
          queries.add(
            request.url.queryParameters['query'] ??
                request.url.queryParameters['term'] ??
                '',
          );
          throw http.ClientException('offline');
        });
        final h = harness(client);

        final added = await h.controller.backfill(const [
          AlbumArtJob(albumId: 1, album: 'Album One', artist: 'A'),
          AlbumArtJob(albumId: 2, album: 'Album Two', artist: 'A'),
          AlbumArtJob(albumId: 3, album: 'Album Three', artist: 'A'),
          AlbumArtJob(albumId: 4, album: 'Album Four', artist: 'A'),
        ]);

        expect(added, 0);
        expect(queries, hasLength(6), reason: 'two catalogs per failed job');
        expect(queries.any((q) => q.contains('Album Four')), isFalse);
        final state = h.container.read(coverArtBackfillProvider);
        expect(state.status, CoverArtBackfillStatus.done);
        expect(state.total, 4);
        expect(state.processed, 3);
        expect(state.added, 0);
        expect(state.notFound, 0);
        expect(state.failed, 3);
        expect(state.offline, isTrue);
        expect(await h.missStore.read(), isEmpty);
      },
    );

    test(
      'rejects a non-image download instead of caching an error page',
      () async {
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            return _json(_musicBrainzRecording('release-9'));
          }
          if (request.url.host == 'coverartarchive.org') {
            if (request.method == 'HEAD') return http.Response('', 200);
            return http.Response(
              '<html>gateway notice</html>',
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
          fail('unexpected request ${request.method} ${request.url}');
        });
        final h = harness(client);

        final added = await h.controller.backfill(const [
          AlbumArtJob(albumId: 9, album: 'Blocked Album', artist: 'A'),
        ]);

        expect(added, 0);
        final state = h.container.read(coverArtBackfillProvider);
        expect(state.status, CoverArtBackfillStatus.done);
        expect(state.processed, 1);
        expect(state.added, 0);
        expect(state.failed, 1);
        expect(state.offline, isFalse);
        expect(await h.cache.read(9), isNull);
        expect(await h.missStore.read(), isEmpty);
      },
    );

    test('ignores a second run while a batch is in progress', () async {
      final requested = Completer<void>();
      final release = Completer<void>();
      var catalogCalls = 0;
      final client = MockClient((request) async {
        catalogCalls++;
        if (request.url.host == 'musicbrainz.org') {
          if (!requested.isCompleted) requested.complete();
          await release.future;
          return _json({'recordings': []});
        }
        return _json({'results': []});
      });
      final h = harness(client);
      final controller = h.controller;
      const job = AlbumArtJob(albumId: 1, album: 'Slow Album', artist: 'A');

      final first = controller.backfill(const [job]);
      await requested.future.timeout(const Duration(seconds: 5));
      expect(controller.state.isRunning, isTrue);

      expect(await controller.backfill(const [job]), 0);
      expect(controller.state.status, CoverArtBackfillStatus.running);

      release.complete();
      expect(await first, 0);
      expect(controller.state.status, CoverArtBackfillStatus.done);
      expect(controller.state.notFound, 1);
      expect(
        catalogCalls,
        2,
        reason: 'the overlapping call issued no requests',
      );
    });
  });

  group('LibraryController.fetchMissingCovers', () {
    late Directory cacheDir;
    late Directory supportDir;
    late AppDatabase db;

    setUp(() {
      cacheDir = Directory.systemTemp.createTempSync('spotilark_lib_cache_');
      supportDir = Directory.systemTemp.createTempSync(
        'spotilark_lib_support_',
      );
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
      for (final dir in [cacheDir, supportDir]) {
        try {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    ProviderContainer makeContainer(
      http.Client client, {
      List<ScannedTrack> scanned = const [],
    }) {
      final cache = AlbumArtCache(cacheDir);
      final missStore = CoverArtMissStore(supportDir);
      final artCache = ArtCache(CachedAlbumArtSource(cache));
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          libraryScannerProvider.overrideWithValue(
            FakeLibraryScanner(audio: scanned),
          ),
          albumArtCacheProvider.overrideWithValue(cache),
          artCacheProvider.overrideWithValue(artCache),
          coverArtMissStoreProvider.overrideWithValue(missStore),
          coverArtHttpClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('uses the album sample title for the song-level lookup', () async {
      final coverBytes = Uint8List.fromList([1, 3, 5, 7]);
      final hits = <String>[];
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              id: const Value(1),
              title: 'Bohemian Rhapsody',
              artist: const Value('Queen'),
              album: const Value('Jazz'),
              albumId: const Value(11),
            ),
          );
      final client = MockClient((request) async {
        if (request.url.host == 'musicbrainz.org') {
          hits.add('mb:${request.url.queryParameters['query']}');
          return _json({'recordings': []});
        }
        if (request.url.host == 'itunes.apple.com') {
          final term = request.url.queryParameters['term']!;
          hits.add('itunes:$term');
          if (term == 'Queen Bohemian Rhapsody') {
            return _json(_iTunesHit('https://img.test/art/100x100bb.jpg'));
          }
          return _json({'results': []});
        }
        if (request.url.host == 'img.test') {
          return http.Response.bytes(
            coverBytes,
            200,
            headers: {'content-type': 'image/jpeg'},
          );
        }
        fail('unexpected request ${request.method} ${request.url}');
      });
      final container = makeContainer(client);
      final controller = container.read(libraryControllerProvider.notifier);
      final cache = container.read(albumArtCacheProvider);

      expect(await controller.fetchMissingCovers(), 1);

      expect(hits, hasLength(4));
      expect(hits.last, 'itunes:Queen Bohemian Rhapsody');
      expect(await cache.read(11), coverBytes);
      expect(await container.read(artCacheProvider).albumArt(11), coverBytes);
      final state = container.read(coverArtBackfillProvider);
      expect(state.status, CoverArtBackfillStatus.done);
      expect(state.added, 1);
      expect(state.total, 1);

      // A second run sees the cached cover and does not hit the network.
      expect(await controller.fetchMissingCovers(), 0);
      expect(hits, hasLength(4));
    });

    test(
      'a successful rescan starts cover backfill in the background',
      () async {
        final coverBytes = Uint8List.fromList([2, 4, 6, 8]);
        final client = MockClient((request) async {
          if (request.url.host == 'musicbrainz.org') {
            return _json(_musicBrainzRecording('release-22'));
          }
          if (request.url.host == 'coverartarchive.org') {
            if (request.method == 'HEAD') return http.Response('', 200);
            return http.Response.bytes(
              coverBytes,
              200,
              headers: {'content-type': 'image/jpeg'},
            );
          }
          fail('unexpected request ${request.method} ${request.url}');
        });
        final container = makeContainer(
          client,
          scanned: const [
            ScannedTrack(
              id: 5,
              title: 'New Song',
              artist: 'New Artist',
              album: 'New Album',
              albumId: 22,
              durationMs: 180000,
              folderPath: '/music',
              fileName: 'New Song.mp3',
            ),
          ],
        );
        final subscription = container.listen(
          libraryControllerProvider,
          (_, _) {},
        );
        addTearDown(subscription.close);

        await container.read(libraryControllerProvider.notifier).rescan();

        expect(container.read(libraryControllerProvider), LibraryStatus.idle);
        await _waitUntil(() {
          final state = container.read(coverArtBackfillProvider);
          return state.status == CoverArtBackfillStatus.done &&
              state.added == 1;
        }, reason: 'background cover backfill after rescan');

        expect(
          await container.read(albumArtCacheProvider).read(22),
          coverBytes,
        );
        final state = container.read(coverArtBackfillProvider);
        expect(state.total, 1);
        expect(state.processed, 1);
        expect(state.failed, 0);
      },
    );
  });

  group('AppDatabase.fetchAlbumsWithArtId', () {
    test(
      'groups by album_id and skips hidden, removed, video, and id-less rows',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await db.batch((batch) {
          batch.insertAll(db.tracks, [
            TracksCompanion.insert(
              id: const Value(1),
              title: 'Alpha',
              artist: const Value('Artist One'),
              album: const Value('Shared Name'),
              albumId: const Value(10),
            ),
            TracksCompanion.insert(
              id: const Value(2),
              title: 'Zeta',
              artist: const Value('Artist Two'),
              album: const Value('Shared Name'),
              albumId: const Value(10),
            ),
            TracksCompanion.insert(
              id: const Value(3),
              title: 'Gamma',
              artist: const Value('Artist Three'),
              album: const Value('Shared Name'),
              albumId: const Value(20),
            ),
            TracksCompanion.insert(
              id: const Value(4),
              title: 'Scanner Hidden',
              album: const Value('Scanner Hidden Album'),
              albumId: const Value(30),
              isHidden: const Value(true),
            ),
            TracksCompanion.insert(
              id: const Value(5),
              title: 'Suppressed Hidden',
              album: const Value('Suppressed Album'),
              albumId: const Value(40),
              isHidden: const Value(true),
              isHiddenSuppressed: const Value(true),
            ),
            TracksCompanion.insert(
              id: const Value(6),
              title: 'User Hidden',
              album: const Value('User Hidden Album'),
              albumId: const Value(50),
              isUserHidden: const Value(true),
            ),
            TracksCompanion.insert(
              id: const Value(7),
              title: 'Soft Deleted',
              album: const Value('Deleted Album'),
              albumId: const Value(60),
              isDeleted: const Value(true),
            ),
            TracksCompanion.insert(
              id: const Value(8),
              title: 'Video Row',
              album: const Value('Video Album'),
              albumId: const Value(70),
              isVideo: const Value(true),
            ),
            TracksCompanion.insert(
              id: const Value(9),
              title: 'No Album Id',
              album: const Value('No Id Album'),
            ),
          ]);
        });

        final albums = await db.fetchAlbumsWithArtId();
        final byId = {for (final album in albums) album.albumId: album};

        expect(byId.keys.toSet(), {10, 20, 40});
        expect(byId[10]!.album, 'Shared Name');
        expect(byId[10]!.artist, 'Artist Two');
        expect(byId[10]!.sampleTitle, 'Zeta');
        expect(byId[20]!.album, 'Shared Name');
        expect(byId[20]!.artist, 'Artist Three');
        expect(byId[20]!.sampleTitle, 'Gamma');
        expect(byId[40]!.album, 'Suppressed Album');
        expect(byId[40]!.artist, '');
        expect(byId[40]!.sampleTitle, 'Suppressed Hidden');
      },
    );
  });
}

/// Everything a backfill test needs, wired to a fake HTTP client.
class _BackfillHarness {
  _BackfillHarness(this.container, this.cache, this.missStore, this.artCache);

  final ProviderContainer container;
  final AlbumArtCache cache;
  final CoverArtMissStore missStore;
  final ArtCache artCache;

  CoverArtBackfillController get controller =>
      container.read(coverArtBackfillProvider.notifier);
}
