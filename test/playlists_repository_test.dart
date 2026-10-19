// M8b — playlist persistence (drift schema v5): create/rename/delete,
// append+dedupe with continuing positions, member order, soft-delete
// filtering, cascade on playlist delete, and the three tab sorts.
//
// Plain `test()` on purpose — no widgets, so no fakeAsync: the in-memory
// NativeDatabase runs on the real event loop.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/library_sort.dart';

late AppDatabase db;

/// Three library tracks as `applyScan` would have written them.
Future<void> _seedTracks() {
  return db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Alpha',
      durationMs: const Value(1000),
    ),
    TracksCompanion.insert(
      id: const Value(2),
      title: 'Beta',
      durationMs: const Value(2000),
    ),
    TracksCompanion.insert(
      id: const Value(3),
      title: 'Gamma',
      durationMs: const Value(3000),
    ),
  ]);
}

Future<List<PlaylistWithCount>> _tabList(LibrarySort sort) =>
    db.watchPlaylists(sort: sort).first;

Future<List<Track>> _members(int playlistId) =>
    db.watchPlaylistTracks(playlistId).first;

/// Direct insert with an explicit timestamp — createPlaylist stamps
/// DateTime.now(), and two rapid creates can share a millisecond.
Future<int> _insertPlaylist(String name, int createdAtMs) {
  return db.into(db.playlists).insert(
        PlaylistsCompanion.insert(name: name, createdAtMs: Value(createdAtMs)),
      );
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('create → shows in the tab list with count 0', () async {
    final id = await db.createPlaylist('Road trip');
    expect(id, 1);

    final list = await _tabList(LibrarySort.aToZ);
    expect(list, hasLength(1));
    expect(list.single.name, 'Road trip');
    expect(list.single.count, 0);
  });

  test('addPlaylistTracks appends positions and dedupes members', () async {
    await _seedTracks();
    final id = await db.createPlaylist('Mix');

    await db.addPlaylistTracks(id, [1, 2]);
    // Re-adding 2 must not duplicate; 3 continues after the current max.
    await db.addPlaylistTracks(id, [2, 3]);

    final members = await _members(id);
    expect(members.map((t) => t.id), [1, 2, 3]);

    final count = (await _tabList(LibrarySort.aToZ)).single.count;
    expect(count, 3, reason: 'count = unique members, not insert rows');
  });

  test('watchPlaylistTracks keeps add order, skips soft-deleted', () async {
    await _seedTracks();
    final id = await db.createPlaylist('Order');

    await db.addPlaylistTracks(id, [2, 1]);
    await db.addPlaylistTracks(id, [3]);
    // Track 1 vanishes from the device (rescan soft-delete).
    await db.applyScan([
      TracksCompanion.insert(id: const Value(2), title: 'Beta'),
      TracksCompanion.insert(id: const Value(3), title: 'Gamma'),
    ]);

    final members = await _members(id);
    expect(members.map((t) => t.id), [2, 3],
        reason: 'add order kept, soft-deleted 1 drops out');
  });

  test('removePlaylistTrack removes exactly that member', () async {
    await _seedTracks();
    final id = await db.createPlaylist('Trim');
    await db.addPlaylistTracks(id, [1, 2, 3]);

    await db.removePlaylistTrack(id, 2);
    expect((await _members(id)).map((t) => t.id), [1, 3]);
  });

  test('renamePlaylist updates the name everywhere', () async {
    final id = await db.createPlaylist('Old name');
    await db.renamePlaylist(id, 'New name');

    final list = await _tabList(LibrarySort.aToZ);
    expect(list.single.name, 'New name');
  });

  test('deletePlaylist cascades its memberships', () async {
    await _seedTracks();
    final id = await db.createPlaylist('Temp');
    await db.addPlaylistTracks(id, [1, 2]);
    expect((await _tabList(LibrarySort.aToZ)).single.count, 2);

    await db.deletePlaylist(id);

    expect(await _tabList(LibrarySort.aToZ), isEmpty);
    expect(await _members(id), isEmpty,
        reason: 'join rows must not orphan');
  });

  test('tab sorts: newest by created, mostCount by members, aToZ by name',
      () async {
    final road = await _insertPlaylist('Road trip', 300);
    await _insertPlaylist('Gym', 100);
    final chill = await _insertPlaylist('Chill', 200);
    await _seedTracks();
    await db.addPlaylistTracks(road, [1, 2]);
    await db.addPlaylistTracks(chill, [3]);

    final newest = await _tabList(LibrarySort.newest);
    expect(newest.map((p) => p.name), ['Road trip', 'Chill', 'Gym']);

    final byCount = await _tabList(LibrarySort.mostCount);
    expect(byCount.map((p) => p.name), ['Road trip', 'Chill', 'Gym'],
        reason: '2 members > 1 > 0');
    expect(byCount.last.name, 'Gym');
    expect(byCount.last.count, 0);

    final aToZ = await _tabList(LibrarySort.aToZ);
    expect(aToZ.map((p) => p.name), ['Chill', 'Gym', 'Road trip']);
  });
}
