/// Persists server profiles and the selected profile id in the drift
/// `app_settings` key-value table (the same store used by settings).
///
/// Profiles are kept in memory by [ServerController] and written back here on
/// every change, so they survive restarts. Tokens are stored locally on the
/// device (this app is self-hosted; there is no remote account backend).
library;
import 'dart:convert';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/server/data/server_models.dart';

class ServerProfileStore {
  ServerProfileStore(this._db);
  final AppDatabase _db;

  static const _profilesKey = 'server.profiles';
  static const _selectedKey = 'server.selectedProfileId';

  /// All saved profiles, or an empty list when none are stored.
  Future<List<ServerProfile>> readProfiles() async {
    final raw = await AppSettingsStore(_db).get(_profilesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ServerProfile.fromJson)
          .where((p) => p.id.isNotEmpty && p.baseUrl.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Writes the full profile list (add / update / remove / reorder all go
  /// through here).
  Future<void> writeProfiles(List<ServerProfile> profiles) async {
    final json = jsonEncode(profiles.map((p) => p.toJson()).toList());
    await AppSettingsStore(_db).set(_profilesKey, json);
  }

  /// The id of the selected / preferred profile, or null.
  Future<String?> readSelectedId() async =>
      await AppSettingsStore(_db).get(_selectedKey);

  /// Persists (or clears) the selected profile id.
  Future<void> writeSelectedId(String? id) async {
    if (id == null || id.isEmpty) {
      await AppSettingsStore(_db).delete(_selectedKey);
    } else {
      await AppSettingsStore(_db).set(_selectedKey, id);
    }
  }
}
