import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// The local source of truth (PLAN.md §2.1).
///
/// Schema v2 — replaces the M0 `LibraryItems` placeholder with the real
/// `tracks` table designed in `docs/M1-library-design.md`. Columns are chosen
/// to power exactly what the Lark-derived UI needs: the song row
/// (cover + title + artist), the group rows (album/artist/folder + count),
/// the six tabs, and sorting.
///
/// Screens never touch this directly — they go through providers
/// (PLAN.md §3.1).
class Tracks extends Table {
  /// MediaStore `_ID`. Not autoIncrement — this is the platform's own id and
  /// doubles as our primary key. Playback builds `content://media/external/
  /// audio/media/{id}` from it, so we never store content URIs.
  IntColumn get id => integer()();

  TextColumn get title => text()();
  TextColumn get artist => text().withDefault(const Constant(''))();
  TextColumn get album => text().withDefault(const Constant(''))();

  /// Join key for album art (`content://media/external/audio/albumart/{id}`).
  IntColumn get albumId => integer().nullable()();
  TextColumn get albumArtist => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get year => integer().nullable()();

  /// Filled in a later milestone — MediaStore exposes genres only through a
  /// relation join, so the scanner leaves it null for now (M4).
  TextColumn get genre => text().nullable()();

  IntColumn get sizeBytes => integer().withDefault(const Constant(0))();
  IntColumn get dateAddedSec => integer().withDefault(const Constant(0))();
  IntColumn get dateModifiedSec => integer().withDefault(const Constant(0))();
  TextColumn get mimeType => text().withDefault(const Constant('audio/mpeg'))();
  IntColumn get bitrate => integer().nullable()();

  /// Splits the Videos tab from Songs (Lark's six-tab split).
  BoolColumn get isVideo => boolean().withDefault(const Constant(false))();

  /// Derived from the file path — powers the Folders tab.
  TextColumn get folderPath => text().withDefault(const Constant(''))();
  TextColumn get fileName => text().withDefault(const Constant(''))();

  /// Lark's hidden-files vault (`HiddenMediaFetcher`). Hidden files are
  /// scanned but not shown unless the user opts in.
  BoolColumn get isHidden => boolean().withDefault(const Constant(false))();

  /// Soft-delete: a file that vanished from the device keeps its row (and its
  /// playlist membership) but disappears from the library. A rescan flips it
  /// back if the file returns.
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(tables: [Tracks])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_open());

  AppDatabase.forTesting(super.executor);

  /// v1 shipped only the M0 placeholder on the developer's own phone.
  /// v2 is the real schema.
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // Drop the placeholder, create the real tables + indexes.
            await m.deleteTable('library_items');
            await m.createAll();
          }
        },
      );

  static QueryExecutor _open() => driftDatabase(name: 'spotilark');

  // ── Reads ────────────────────────────────────────────────────────────────

  /// Live library feed. Re-emits whenever any visible row changes, so the UI
  /// updates itself after a rescan without manual refresh calls.
  Stream<List<Track>> watchTracks({bool includeHidden = false}) {
    final query = select(tracks)
      ..where((t) => t.isDeleted.equals(false));

    if (!includeHidden) {
      query.where((t) => t.isHidden.equals(false));
    }

    query.orderBy([
      (t) => OrderingTerm(expression: t.title.collate(Collate.noCase)),
    ]);

    return query.watch();
  }

  Future<int> countVisible() async {
    final c = countAll();
    final q = selectOnly(tracks)
      ..addColumns([c])
      ..where(tracks.isDeleted.equals(false) & tracks.isHidden.equals(false));
    final row = await q.getSingle();
    return row.read(c) ?? 0;
  }

  // ── Writes ───────────────────────────────────────────────────────────────

  /// Upserts a full scan result in one pass, then soft-deletes anything the
  /// device no longer reports. Incremental in effect: rows the user hasn't
  /// touched keep their identity, so play counts added in M2 survive rescans.
  Future<void> applyScan(List<TracksCompanion> rows) async {
    for (final row in rows) {
      await into(tracks).insertOnConflictUpdate(row);
    }

    final keep = rows.map((r) => r.id.value).toSet();

    // Anything still marked deleted that reappeared becomes visible again.
    if (keep.isNotEmpty) {
      await (update(tracks)..where((t) => t.id.isIn(keep)))
          .write(const TracksCompanion(isDeleted: Value(false)));
    }

    // Anything not in this scan is gone from the device.
    if (keep.isEmpty) {
      await (update(tracks)..where((t) => t.isDeleted.equals(false)))
          .write(const TracksCompanion(isDeleted: Value(true)));
    } else {
      await (update(tracks)
            ..where((t) => t.id.isNotIn(keep) & t.isDeleted.equals(false)))
          .write(const TracksCompanion(isDeleted: Value(true)));
    }
  }
}

AppDatabase createDatabase() => AppDatabase();
