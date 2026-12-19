// M5 test — lyrics RESOLUTION: cache-dir lookup + sidecar discovery around
// the real parser. PLAIN tests on purpose: real dart:io completions (and
// their microtask hops) never drain inside a widget test's fake-async zone —
// Directory.systemTemp.createTemp alone hangs there — so file IO runs here,
// in the real zone, while the widget tests cover rendering with the
// resolver overridden.
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/audio/media_item_track_id.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/data/library_repository.dart';
import 'package:spotilark/features/lyrics/lyrics_fetcher.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

/// Only the track stream is used by [currentTrackProvider].
class _TrackRepo implements LibraryRepository {
  _TrackRepo(this.db);

  final AppDatabase db;

  @override
  Stream<Track?> watchTrack(int id) => db.watchTrack(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fresh in-memory db + a cache dir override, wired into a container.
/// No audio/session providers are needed: resolution touches only the db and
/// the filesystem.
Future<({ProviderContainer container, AppDatabase db})> _setup({
  required String cacheDir,
}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      lyricsCacheDirProvider.overrideWith((ref) async => cacheDir),
    ],
  );
  return (container: container, db: db);
}

Future<({Directory dir, String cacheDir})> _tempDirs(String tag) async {
  final root = await Directory.systemTemp.createTemp('spotilark_$tag');
  final cache = Directory(p.join(root.path, 'cache'))
    ..createSync(recursive: true);
  return (dir: root, cacheDir: cache.path);
}

Future<void> _deleteQuietly(Directory dir) async {
  try {
    await dir.delete(recursive: true);
  } catch (_) {
    // Best-effort temp cleanup.
  }
}

const _itemId = 'content://media/external/audio/media/7';

void main() {
  test('trackIdForItemId extracts the trailing integer of a content URI', () {
    expect(trackIdForItemId('content://media/external/audio/media/42'), 42);
    expect(trackIdForItemId('42'), 42);
    expect(trackIdForItemId(''), isNull);
    expect(trackIdForItemId('not-a-number'), isNull);
  });

  test(
    'sidecar .lrc next to the audio resolves to a synced document',
    () async {
      final t = await _tempDirs('lrc');
      addTearDown(() => _deleteQuietly(t.dir));
      File(
        p.join(t.dir.path, 'song.lrc'),
      ).writeAsStringSync('[00:10.00]first line\n[00:20.00]second line\n');

      final s = await _setup(cacheDir: t.cacheDir);
      addTearDown(s.container.dispose);
      await s.db.applyScan([
        TracksCompanion.insert(
          id: const Value(7),
          title: 'Song',
          folderPath: Value(t.dir.path),
          fileName: const Value('song.mp3'),
        ),
      ]);

      final doc = await s.container.read(
        lyricsForTrackProvider(_itemId).future,
      );
      expect(doc, isNotNull);
      expect(doc!.isSynced, isTrue);
      expect(doc.lines.map((l) => l.text), ['first line', 'second line']);
      expect(doc.lines.first.timeMs, 10000);
      expect(doc.lines.last.timeMs, 20000);

      await s.db.close();
    },
  );

  test(
    'cache-dir file resolves, wins over the sidecar, and is imported to SQL',
    () async {
      final t = await _tempDirs('cache');
      addTearDown(() => _deleteQuietly(t.dir));
      // Both exist with different text: the fetched cache must win (M5b wrote
      // here, so a stale sidecar must not shadow a curated fetch).
      File(
        p.join(t.cacheDir, '7.lrc'),
      ).writeAsStringSync('[00:05.00]cached line');
      File(
        p.join(t.dir.path, 'song.lrc'),
      ).writeAsStringSync('[00:05.00]sidecar');

      final s = await _setup(cacheDir: t.cacheDir);
      addTearDown(s.container.dispose);
      await s.db.applyScan([
        TracksCompanion.insert(
          id: const Value(7),
          title: 'Song',
          folderPath: Value(t.dir.path),
          fileName: const Value('song.mp3'),
        ),
      ]);

      final doc = await s.container.read(
        lyricsForTrackProvider(_itemId).future,
      );
      expect(doc?.lines.single.text, 'cached line');

      final row = await (s.db.select(
        s.db.trackLyrics,
      )..where((t) => t.trackId.equals(7))).getSingleOrNull();
      expect(row?.content, '[00:05.00]cached line');
      expect(row?.source, 'legacy');

      // Once imported, the SQL row is authoritative: rewriting the old file
      // cannot shadow it on the next open.
      File(p.join(t.cacheDir, '7.lrc')).writeAsStringSync('[00:05.00]new file');
      s.container.invalidate(lyricsForTrackProvider(_itemId));
      final again = await s.container.read(
        lyricsForTrackProvider(_itemId).future,
      );
      expect(again?.lines.single.text, 'cached line');

      await s.db.close();
    },
  );

  test('SQLite lyrics row wins over legacy cache and sidecar', () async {
    final t = await _tempDirs('sql');
    addTearDown(() => _deleteQuietly(t.dir));
    File(
      p.join(t.cacheDir, '7.lrc'),
    ).writeAsStringSync('[00:05.00]cached line');
    File(p.join(t.dir.path, 'song.lrc')).writeAsStringSync('[00:05.00]sidecar');

    final s = await _setup(cacheDir: t.cacheDir);
    addTearDown(s.container.dispose);
    await s.db.applyScan([
      TracksCompanion.insert(
        id: const Value(7),
        title: 'Song',
        folderPath: Value(t.dir.path),
        fileName: const Value('song.mp3'),
      ),
    ]);
    await s.db
        .into(s.db.trackLyrics)
        .insert(
          TrackLyricsCompanion.insert(
            trackId: const Value(7),
            content: '[00:09.00]sql line',
            source: const Value('user'),
          ),
        );

    final doc = await s.container.read(lyricsForTrackProvider(_itemId).future);
    expect(doc?.lines.single.text, 'sql line');
    expect(doc?.lines.single.timeMs, 9000);

    await s.db.close();
  });

  test('no cache file, no sidecar → null (empty state, not a crash)', () async {
    final t = await _tempDirs('none');
    addTearDown(() => _deleteQuietly(t.dir));

    final s = await _setup(cacheDir: t.cacheDir);
    addTearDown(s.container.dispose);
    await s.db.applyScan([
      TracksCompanion.insert(
        id: const Value(7),
        title: 'Instrumental',
        folderPath: Value(t.dir.path),
        fileName: const Value('song.mp3'),
      ),
    ]);

    final doc = await s.container.read(lyricsForTrackProvider(_itemId).future);
    expect(doc, isNull);

    await s.db.close();
  });

  test(
    'unparseable id and unknown track → null without touching the fs',
    () async {
      final t = await _tempDirs('edge');
      addTearDown(() => _deleteQuietly(t.dir));
      final s = await _setup(cacheDir: t.cacheDir);
      addTearDown(s.container.dispose);

      expect(
        await s.container.read(lyricsForTrackProvider('not-a-uri').future),
        isNull,
      );
      expect(
        await s.container.read(
          lyricsForTrackProvider('content://media/x/999').future,
        ),
        isNull,
      );

      await s.db.close();
    },
  );

  test('desktop file:// items carry the track id in extras', () {
    const desktopId = 'file:///C:/Music/Desktop%20Song.mp3';
    expect(
      trackIdFromMediaItem(
        const MediaItem(id: desktopId, title: 'Song', extras: {'trackId': 42}),
      ),
      42,
    );
    expect(
      trackIdFromMediaItem(
        const MediaItem(
          id: desktopId,
          title: 'Song',
          extras: {'trackId': '42'},
        ),
      ),
      42,
    );
    // A desktop file URI without extras cannot be parsed back to an id.
    expect(
      trackIdFromMediaItem(const MediaItem(id: desktopId, title: 'Song')),
      isNull,
    );
    // Android MediaStore URIs still parse without the extra.
    expect(
      trackIdFromMediaItem(
        const MediaItem(
          id: 'content://media/external/audio/media/42',
          title: 'Song',
        ),
      ),
      42,
    );
  });

  test(
    'desktop currentTrackProvider resolves the row through extras',
    () async {
      final t = await _tempDirs('desktop_current');
      addTearDown(() => _deleteQuietly(t.dir));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.applyScan([
        TracksCompanion.insert(
          id: const Value(7),
          title: 'Desktop Song',
          artist: const Value('Artist'),
        ),
      ]);
      final desktopId = Uri.file(
        p.join(t.dir.path, 'Desktop Song.mp3'),
      ).toString();
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          libraryRepositoryProvider.overrideWithValue(_TrackRepo(db)),
          mediaItemProvider.overrideWith(
            (ref) => Stream.value(
              MediaItem(
                id: desktopId,
                title: 'Desktop Song',
                artist: 'Artist',
                extras: const {'trackId': 7},
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      // Warm the stream like the player shell does before lyrics open.
      final mediaSub = container.listen(mediaItemProvider, (_, _) {});
      addTearDown(mediaSub.close);
      await container.read(mediaItemProvider.future);
      final trackSub = container.listen(currentTrackProvider, (_, _) {});
      addTearDown(trackSub.close);
      final track = await container
          .read(currentTrackProvider.future)
          .timeout(const Duration(seconds: 5));
      expect(track?.id, 7);
      expect(track?.title, 'Desktop Song');
    },
  );

  test(
    'desktop file:// item resolves, fetches and saves lyrics via extras',
    () async {
      final t = await _tempDirs('desktop_lyrics');
      addTearDown(() => _deleteQuietly(t.dir));
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.applyScan([
        TracksCompanion.insert(
          id: const Value(7),
          title: 'Desktop Song',
          artist: const Value('Artist'),
          folderPath: Value(t.dir.path),
          fileName: const Value('Desktop Song.mp3'),
        ),
      ]);
      // The desktop MediaItem.id is a file URI ending in the file NAME.
      final desktopId = Uri.file(
        p.join(t.dir.path, 'Desktop Song.mp3'),
      ).toString();
      final item = MediaItem(
        id: desktopId,
        title: 'Desktop Song',
        artist: 'Artist',
        extras: const {'trackId': 7},
      );
      final client = MockClient((request) async {
        if (request.url.host == 'api.synclrc.dev') {
          return http.Response(
            '{"synced":"[00:01.00]online line"}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 404);
      });
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          lyricsCacheDirProvider.overrideWith((ref) async => t.cacheDir),
          mediaItemProvider.overrideWith((ref) => Stream.value(item)),
          httpClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(mediaItemProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(mediaItemProvider.future);

      // Local sidecar resolution uses the extra's row id.
      File(
        p.join(t.dir.path, 'Desktop Song.lrc'),
      ).writeAsStringSync('[00:05.00]local line\n');
      final local = await container.read(
        lyricsForTrackProvider(desktopId).future,
      );
      expect(local?.lines.single.text, 'local line');

      // Online fetch resolves the track row and persists to SQLite.
      final controller = container.read(lyricsFetchControllerProvider);
      final result = await controller.fetchFor(desktopId);
      expect(result.status, LyricsFetchStatus.found);
      final fetched = await container.read(
        lyricsForTrackProvider(desktopId).future,
      );
      expect(fetched?.lines.single.text, 'online line');

      // User edits save against the same row despite the file:// id.
      expect(
        await controller.saveFor(desktopId, '[00:05.00]user line'),
        isTrue,
      );
      final saved = await container.read(
        lyricsForTrackProvider(desktopId).future,
      );
      expect(saved?.lines.single.text, 'user line');
    },
  );
}
