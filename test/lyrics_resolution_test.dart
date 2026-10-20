// M5 test — lyrics RESOLUTION: cache-dir lookup + sidecar discovery around
// the real parser. PLAIN tests on purpose: real dart:io completions (and
// their microtask hops) never drain inside a widget test's fake-async zone —
// Directory.systemTemp.createTemp alone hangs there — so file IO runs here,
// in the real zone, while the widget tests cover rendering with the
// resolver overridden.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';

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
}
