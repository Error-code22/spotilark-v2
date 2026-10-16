import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// M0 database skeleton — proves the drift toolchain works end to end.
///
/// This is a PLACEHOLDER schema. The real media schema (tracks, playlists,
/// playlist_songs, play history, folders — mirroring Lark's media_table +
/// FTS and the old app's cloud shape) lands in M1/M2. Do not build features
/// against these two tables.
///
/// Local-first rule (PLAN.md §2.1): this on-device database is the source of
/// truth. Screens read from it; the network never blocks a screen.
class LibraryItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get artist => text().withDefault(const Constant(''))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  DateTimeColumn get addedAt =>
      dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(tables: [LibraryItems])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_open());

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  static QueryExecutor _open() => driftDatabase(name: 'spotilark');

  // ── Convenience queries used by the M0 smoke test ────────────────────────
  Future<int> countItems() async {
    final c = countAll();
    final q = selectOnly(libraryItems)..addColumns([c]);
    final row = await q.getSingle();
    return row.read(c) ?? 0;
  }

  Future<int> addItem(String title, {String artist = ''}) {
    return into(libraryItems).insert(
      LibraryItemsCompanion.insert(title: title, artist: Value(artist)),
    );
  }
}

/// Process-wide database instance. A Riverpod provider for it is defined in
/// `core/db/database_provider.dart`.
AppDatabase createDatabase() => AppDatabase();
