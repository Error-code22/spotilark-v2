// M8a — thin wrapper over the v4 `app_settings` key-value table.
//
// Every persisted preference (theme, per-tab sort, density, sleep timer…)
// goes through here instead of re-typing the drift boilerplate. Persistence
// is always a CONVENIENCE: reads return null and writes silently drop on
// failure — no preference may ever crash a screen (M6 EQ precedent).

import 'app_database.dart';

class AppSettingsStore {
  const AppSettingsStore(this._db);

  final AppDatabase _db;

  Future<String?> get(String key) async {
    try {
      final row = await (_db.select(
        _db.appSettings,
      )..where((s) => s.key.equals(key))).getSingleOrNull();
      return row?.value;
    } catch (_) {
      return null;
    }
  }

  Future<void> set(String key, String value) async {
    try {
      await _db
          .into(_db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(key: key, value: value),
          );
    } catch (_) {
      // Convenience only — see the file header.
    }
  }

  Future<void> delete(String key) async {
    try {
      await (_db.delete(_db.appSettings)..where((s) => s.key.equals(key))).go();
    } catch (_) {
      // Convenience only — see the file header.
    }
  }
}
