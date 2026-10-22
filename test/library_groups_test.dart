// M4 test — the group queries behind the Artists / Albums / Folders / Videos
// tabs are hand-written SQL over drift's customSelect, so they get their own
// guard: every GROUP BY, WHERE filter and ORDER BY alias is exercised against
// a real in-memory database.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/library_sort.dart';

AppDatabase _seededDb() {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  return db;
}

Future<void> _seed(AppDatabase db) async {
  await db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'A Song',
      artist: const Value('Queen'),
      album: const Value('Jazz'),
      albumId: const Value(11),
      durationMs: const Value(100000),
      dateAddedSec: const Value(100),
      trackNumber: const Value(1),
      folderPath: const Value('/music/queen'),
    ),
    TracksCompanion.insert(
      id: const Value(2),
      title: 'B Song',
      artist: const Value('Queen'),
      album: const Value('Jazz'),
      albumId: const Value(11),
      durationMs: const Value(200000),
      dateAddedSec: const Value(200),
      trackNumber: const Value(2),
      folderPath: const Value('/music/queen'),
    ),
    TracksCompanion.insert(
      id: const Value(3),
      title: 'C Song',
      artist: const Value('ABBA'),
      album: const Value('Gold'),
      albumId: const Value(22),
      durationMs: const Value(300000),
      dateAddedSec: const Value(300),
      trackNumber: const Value(1),
      folderPath: const Value('/music/abba'),
    ),
    // A video: same table, must never leak into the audio groups.
    TracksCompanion.insert(
      id: const Value(4),
      title: 'Clip',
      isVideo: const Value(true),
      dateAddedSec: const Value(400),
      folderPath: const Value('/videos'),
      mimeType: const Value('video/mp4'),
    ),
    // Hidden: filtered everywhere.
    TracksCompanion.insert(
      id: const Value(5),
      title: 'Secret',
      artist: const Value('Ghost'),
      isHidden: const Value(true),
      folderPath: const Value('/music/ghost'),
    ),
  ]);

  // Soft-deleted: filtered everywhere. Inserted OUTSIDE applyScan because the
  // scan's "reappeared rows" pass un-deletes everything in its own keep-set —
  // a deleted row can only exist between scans.
  await db
      .into(db.tracks)
      .insert(
        TracksCompanion.insert(
          id: const Value(6),
          title: 'Gone',
          artist: const Value('Nobody'),
          isDeleted: const Value(true),
          folderPath: const Value('/music/gone'),
        ),
      );
}

void main() {
  test(
    'watchArtists groups, counts and excludes video/hidden/deleted',
    () async {
      final db = _seededDb();
      await _seed(db);

      final artists = await db.watchArtists(sort: LibrarySort.aToZ).first;
      expect(artists, hasLength(2));

      final abba = artists.first;
      expect(abba.artist, 'ABBA');
      expect(abba.count, 1);
      expect(abba.albumId, 22);
      expect(abba.totalMs, 300000);
      expect(abba.newestSec, 300);

      final queen = artists.last;
      expect(queen.artist, 'Queen');
      expect(queen.count, 2);
      expect(queen.albumId, 11);
      expect(queen.totalMs, 300000);

      await db.close();
    },
  );

  test('watchArtists mostCount puts the bigger artist first', () async {
    final db = _seededDb();
    await _seed(db);

    final artists = await db.watchArtists(sort: LibrarySort.mostCount).first;
    expect(artists.first.artist, 'Queen');
    expect(artists.first.count, 2);

    await db.close();
  });

  test('watchArtists newest orders by MAX(date_added_sec)', () async {
    final db = _seededDb();
    await _seed(db);

    final artists = await db.watchArtists(sort: LibrarySort.newest).first;
    expect(artists.first.artist, 'ABBA'); // 300 > Queen's 200

    await db.close();
  });

  test('watchAlbums groups by album with a sample albumId', () async {
    final db = _seededDb();
    await _seed(db);

    final albums = await db.watchAlbums(sort: LibrarySort.aToZ).first;
    expect(albums, hasLength(2));
    expect(albums.first.album, 'Gold');
    expect(albums.first.albumId, 22);
    expect(albums.last.album, 'Jazz');
    expect(albums.last.count, 2);

    await db.close();
  });

  test(
    'watchFolders groups by path, audio only; FolderGroup.name is the basename',
    () async {
      final db = _seededDb();
      await _seed(db);

      final folders = await db.watchFolders(sort: LibrarySort.mostCount).first;
      // /music/queen (2), /music/abba (1) — /videos, /music/ghost, /music/gone
      // must not appear.
      expect(folders, hasLength(2));
      expect(folders.first.path, '/music/queen');
      expect(folders.first.name, 'queen');
      expect(folders.first.count, 2);

      await db.close();
    },
  );

  test('watchVideos returns only visible video rows', () async {
    final db = _seededDb();
    await _seed(db);

    final videos = await db.watchVideos(sort: LibrarySort.newest).first;
    expect(videos, hasLength(1));
    expect(videos.single.title, 'Clip');
    expect(videos.single.isVideo, isTrue);

    await db.close();
  });

  test(
    'watchVideoFolders groups videos and samples the newest two per folder',
    () async {
      final db = _seededDb();
      const dcim = '/storage/emulated/0/DCIM';
      const movies = '/storage/emulated/0/Movies';

      Future<void> video(
        int id,
        String title,
        String folder,
        int date,
        int duration, {
        int plays = 0,
        bool hidden = false,
      }) {
        return db
            .into(db.tracks)
            .insert(
              TracksCompanion.insert(
                id: Value(id),
                title: title,
                isVideo: const Value(true),
                folderPath: Value(folder),
                dateAddedSec: Value(date),
                durationMs: Value(duration),
                playCount: Value(plays),
                isHidden: Value(hidden),
              ),
            );
      }

      await video(10, 'Camera old', dcim, 100, 10000);
      await video(11, 'Camera newest', dcim, 300, 30000);
      await video(12, 'Camera middle', dcim, 200, 20000);
      await video(13, 'Movie', movies, 400, 50000, plays: 5);
      await video(14, 'Hidden clip', dcim, 500, 90000, hidden: true);
      // Audio must never appear in the video folder list.
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              id: const Value(15),
              title: 'Song',
              folderPath: const Value(dcim),
            ),
          );

      final folders = await db.watchVideoFolders(sort: LibrarySort.aToZ).first;
      expect(folders.map((f) => f.name), ['DCIM', 'Movies']);

      final camera = folders.first;
      expect(camera.count, 3);
      expect(camera.newestSec, 300);
      expect(camera.totalMs, 60000);
      expect(camera.plays, 0);
      expect(camera.sampleVideoIds, [11, 12]); // newest, then second newest

      final movie = folders.last;
      expect(movie.count, 1);
      expect(movie.sampleVideoIds, [13]);
      expect(movie.plays, 5);

      expect(
        (await db.watchVideoFolders(sort: LibrarySort.newest).first).first.name,
        'Movies',
      );
      expect(
        (await db.watchVideoFolders(sort: LibrarySort.mostCount).first)
            .first
            .name,
        'DCIM',
      );
      expect(
        (await db.watchVideoFolders(sort: LibrarySort.mostPlayed).first)
            .first
            .name,
        'Movies',
      );

      final inFolder = await db.watchVideoFolderTracks(dcim).first;
      expect(inFolder.map((t) => t.title), [
        'Camera newest',
        'Camera middle',
        'Camera old',
      ]);

      await db.close();
    },
  );

  test('watchSortedTracks longestDuration orders desc, audio only', () async {
    final db = _seededDb();
    await _seed(db);

    final tracks = await db
        .watchSortedTracks(LibrarySort.longestDuration)
        .first;
    expect(tracks.map((t) => t.title), ['C Song', 'B Song', 'A Song']);

    await db.close();
  });

  test('watchSortedTracks artist sorts by artist then title', () async {
    final db = _seededDb();
    await _seed(db);

    final tracks = await db.watchSortedTracks(LibrarySort.artist).first;
    expect(tracks.first.artist, 'ABBA');

    await db.close();
  });

  test(
    'watchGroupTracks serves artist / album / folder detail queries',
    () async {
      final db = _seededDb();
      await _seed(db);

      final byArtist = await db
          .watchGroupTracks(const ArtistTracks('Queen'))
          .first;
      expect(byArtist, hasLength(2));

      // Album detail is track-number ordered.
      final byAlbum = await db
          .watchGroupTracks(const AlbumTracks('Jazz'))
          .first;
      expect(byAlbum.map((t) => t.title), ['A Song', 'B Song']);

      final byFolder = await db
          .watchGroupTracks(const FolderTracks('/music/abba'))
          .first;
      expect(byFolder.single.title, 'C Song');

      await db.close();
    },
  );

  test('recordPlay increments playCount (Most played sort key)', () async {
    final db = _seededDb();
    await _seed(db);

    await db.recordPlay(3);
    await db.recordPlay(3);
    await db.recordPlay(1);

    final byPlays = await db.watchSortedTracks(LibrarySort.mostPlayed).first;
    expect(byPlays.map((t) => t.title), ['C Song', 'A Song', 'B Song']);
    expect(byPlays.first.playCount, 2);
    expect(byPlays.first.title, 'C Song'); // 2 plays beat A's 1

    await db.close();
  });
}
