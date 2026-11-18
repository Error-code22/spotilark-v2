import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/library/data/library_repository.dart';
import 'package:spotilark/features/library/data/media_store_channel.dart';

class _FakeMediaStore extends MediaStoreChannel {
  _FakeMediaStore(this.rows);

  final List<ScannedTrack> rows;

  @override
  Future<bool> hasAudioPermission() async => true;

  @override
  Future<bool> hasVideoPermission() async => false;

  @override
  Future<List<ScannedTrack>> scanAudio() async => rows;
}

/// Scan filters omit short audio at write time (soft-delete), keep unknown
/// durations, and restore the files when the filter is lowered again.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  const rows = [
    ScannedTrack(id: 1, title: 'Short', durationMs: 9000),
    ScannedTrack(id: 2, title: 'Song', durationMs: 30000),
    ScannedTrack(id: 3, title: 'Unknown', durationMs: null),
  ];

  test('minimum duration excludes short audio until it is lowered', () async {
    final repo = LibraryRepository(
      db,
      MediaStoreLibraryScanner(_FakeMediaStore(rows)),
    );

    expect(await repo.rescan(), ScanOutcome.success);
    expect((await db.watchTracks().first).map((t) => t.id), [1, 2, 3]);

    expect(await repo.rescan(minAudioDurationMs: 30000), ScanOutcome.success);
    expect((await db.watchTracks().first).map((t) => t.id), [
      2,
      3,
    ], reason: 'unknown durations are kept, short audio is excluded');

    expect(await repo.rescan(), ScanOutcome.success);
    expect((await db.watchTracks().first).map((t) => t.id), [
      1,
      2,
      3,
    ], reason: 'files stay on the device and return after a rescan');
  });
}
