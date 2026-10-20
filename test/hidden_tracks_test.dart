import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/library_sort.dart';

/// M8c — multi-select "delete" is a USER flag (`isUserHidden`), deliberately
/// separate from the scanner's `isHidden` (filesystem dot-files). These tests
/// pin the properties that make it safe: rescans never resurrect deleted
/// songs, restore works, and groups/playlists stay consistent.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  TracksCompanion row(int id, String title, {bool hidden = false}) =>
      TracksCompanion.insert(
        id: Value(id),
        title: title,
        isHidden: Value(hidden),
      );

  test('delete hides from every feed and the count follows', () async {
    await db.applyScan([row(1, 'A'), row(2, 'B')]);

    await db.setTracksUserHidden([1], hidden: true);

    expect(
      (await db.watchSortedTracks(LibrarySort.aToZ).first).map((t) => t.id),
      [2],
    );
    expect(await db.countVisible(), 1);
    expect(await db.watchUserHiddenCount().first, 1);

    await db.setTracksUserHidden([1], hidden: false);
    expect((await db.watchSortedTracks(LibrarySort.aToZ).first).length, 2);
    expect(await db.watchUserHiddenCount().first, 0);
  });

  test('a rescan does NOT resurrect a user-deleted track', () async {
    await db.applyScan([row(1, 'A'), row(2, 'B')]);
    await db.setTracksUserHidden([1], hidden: true);

    // Exactly what a pull-to-refresh sends: the scanner's own view of both
    // files. The old shared column would have flipped 1 back to visible here.
    await db.applyScan([row(1, 'A'), row(2, 'B')]);

    expect(
      (await db.watchSortedTracks(LibrarySort.aToZ).first).map((t) => t.id),
      [2],
    );
    expect(await db.watchUserHiddenCount().first, 1);

    final all = await db.select(db.tracks).get();
    final one = all.firstWhere((t) => t.id == 1);
    expect(one.isUserHidden, isTrue, reason: 'user flag survives the scan');
    expect(one.isHidden, isFalse, reason: 'scanner flag stays independent');
  });

  test('scanner-hidden rows never show, and are not "removed"', () async {
    await db.applyScan([row(1, 'A', hidden: true), row(2, 'B')]);

    expect(
      (await db.watchSortedTracks(LibrarySort.aToZ).first).map((t) => t.id),
      [2],
    );
    expect(await db.watchUserHiddenCount().first, 0);
  });

  test(
    'restore returns user-hidden rows and leaves scanner-hidden alone',
    () async {
      await db.applyScan([row(1, 'A'), row(2, 'B', hidden: true), row(3, 'C')]);
      await db.setTracksUserHidden([1, 3], hidden: true);
      expect(await db.watchUserHiddenCount().first, 2);

      await db.restoreUserHiddenTracks();

      expect(await db.watchUserHiddenCount().first, 0);
      expect(
        (await db.watchSortedTracks(LibrarySort.aToZ).first).map((t) => t.id),
        [1, 3],
        reason: 'the dot-file (2) stays out of the library',
      );
    },
  );

  test(
    'a removed song leaves playlist detail, membership survives restore',
    () async {
      await db.applyScan([row(1, 'A'), row(2, 'B')]);
      final playlistId = await db.createPlaylist('Mix');
      await db.addPlaylistTracks(playlistId, [1, 2]);

      await db.setTracksUserHidden([1], hidden: true);
      expect(
        (await db.watchPlaylistTracks(playlistId).first).map((t) => t.id),
        [2],
      );

      await db.setTracksUserHidden([1], hidden: false);
      expect(
        (await db.watchPlaylistTracks(playlistId).first).map((t) => t.id),
        [1, 2],
        reason: 'hiding never touched playlist_tracks',
      );
    },
  );

  test('artist and album groups drop removed songs', () async {
    await db.applyScan([
      TracksCompanion.insert(
        id: const Value(1),
        title: 'A',
        artist: const Value('Queen'),
        album: const Value('Jazz'),
      ),
      TracksCompanion.insert(
        id: const Value(2),
        title: 'B',
        artist: const Value('Queen'),
        album: const Value('Jazz'),
      ),
    ]);

    await db.setTracksUserHidden([1], hidden: true);

    final artists = await db.watchArtists(sort: LibrarySort.aToZ).first;
    expect(artists.single.count, 1);
    final albums = await db.watchAlbums(sort: LibrarySort.aToZ).first;
    expect(albums.single.count, 1);
  });
}
