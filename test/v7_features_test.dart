import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/library_sort.dart';

/// Schema v7 user-state: likes, recents, hidden-file overrides, playlist
/// arranging/covers, listening totals and MediaStore tag mirrors.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  TracksCompanion row(int id, String title, {bool hidden = false}) =>
      TracksCompanion.insert(
        id: Value(id),
        title: title,
        durationMs: const Value(10000),
        folderPath: const Value('/music'),
        fileName: Value('$title.mp3'),
        isHidden: Value(hidden),
      );

  test(
    'liking a song adds it to the smart list and unliking removes it',
    () async {
      await db.applyScan([row(1, 'One'), row(2, 'Two')]);

      await db.setTrackFavorite(1, favorite: true);
      expect((await db.watchFavoriteTracks().first).map((t) => t.id), [1]);

      await db.setTrackFavorite(1, favorite: false);
      expect(await db.watchFavoriteTracks().first, isEmpty);
    },
  );

  test(
    'rescans preserve likes, play counts, recents and listening time',
    () async {
      await db.applyScan([row(1, 'One')]);
      await db.setTrackFavorite(1, favorite: true);
      await db.recordPlay(1);
      await db.recordListened(1, 4000);

      await db.applyScan([row(1, 'One')]);

      final saved = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(1))).getSingle();
      expect(saved.isFavorite, isTrue);
      expect(saved.playCount, 1);
      expect(saved.lastPlayedAtMs, greaterThan(0));
      expect(saved.listenedMs, 4000);
    },
  );

  test('recordPlay feeds Recently played newest first', () async {
    await db.applyScan([row(1, 'One'), row(2, 'Two')]);

    await db.recordPlay(1);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await db.recordPlay(2);

    expect((await db.watchRecentlyPlayed().first).map((t) => t.id), [2, 1]);
  });

  test('hidden-file override moves a dot-file into the normal feed', () async {
    await db.applyScan([row(1, 'Normal'), row(2, '.hidden', hidden: true)]);

    expect(
      (await db.watchSortedTracks(LibrarySort.aToZ).first).map((t) => t.id),
      [1],
    );
    expect((await db.watchHiddenTracks().first).map((t) => t.id), [2]);

    await db.setHiddenSuppressed(2, suppressed: true);

    expect(
      (await db.watchSortedTracks(LibrarySort.aToZ).first).map((t) => t.id),
      containsAll([1, 2]),
    );
    expect(await db.watchHiddenTracks().first, isEmpty);
  });

  test('playlist arrange persists positions and cover path', () async {
    await db.applyScan([row(1, 'One'), row(2, 'Two'), row(3, 'Three')]);
    final id = await db.createPlaylist('Mix');
    await db.addPlaylistTracks(id, [1, 2, 3]);

    await db.reorderPlaylistTracks(id, [3, 1, 2]);

    expect((await db.watchPlaylistTracks(id).first).map((t) => t.id), [
      3,
      1,
      2,
    ]);

    await db.setPlaylistCover(id, '/tmp/cover.jpg');
    final saved = await (db.select(
      db.playlists,
    )..where((p) => p.id.equals(id))).getSingle();
    expect(saved.coverPath, '/tmp/cover.jpg');
  });

  test(
    'listening stats sum plays, listened time and library duration',
    () async {
      await db.applyScan([row(1, 'One'), row(2, 'Two')]);
      await db.recordPlay(1);
      await db.recordListened(1, 4000);
      await db.recordListened(2, 1500);
      await db.recordListened(2, -100); // ignored

      final stats = await db.readListeningStats();
      expect(stats.trackCount, 2);
      expect(stats.totalPlays, 1);
      expect(stats.listenedMs, 5500);
      expect(stats.libraryMs, 20000);
    },
  );

  test(
    'tag edit mirrors the MediaStore fields without touching the path',
    () async {
      await db.applyScan([row(1, 'Old')]);

      await db.updateTrackTags(
        1,
        title: 'New title',
        artist: 'New artist',
        album: 'New album',
        year: 2024,
        trackNumber: 3,
      );

      final saved = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(1))).getSingle();
      expect(saved.title, 'New title');
      expect(saved.artist, 'New artist');
      expect(saved.album, 'New album');
      expect(saved.year, 2024);
      expect(saved.trackNumber, 3);
      expect(saved.fileName, isNotEmpty);
    },
  );
}
