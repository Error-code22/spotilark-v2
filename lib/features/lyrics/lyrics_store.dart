import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/db/database_provider.dart';

/// SQLite-backed lyrics storage (schema v8).
///
/// One row per track. This is the durable home for app-managed lyrics:
/// online-fetch hits and user edits. A sibling `<song>.lrc` remains an
/// external source and is not copied here, so editing that file still works.
class LyricsStore {
  LyricsStore(this._db);

  final AppDatabase _db;

  Future<String?> read(int trackId) async {
    try {
      final row = await (_db.select(
        _db.trackLyrics,
      )..where((t) => t.trackId.equals(trackId))).getSingleOrNull();
      final text = row?.content;
      return text == null || text.trim().isEmpty ? null : text;
    } catch (_) {
      // Lyrics are an enhancement; a storage failure degrades to "no lyrics".
      return null;
    }
  }

  /// Upserts [content]. Empty text clears the row. Returns false when SQLite
  /// rejects the write, so the editor can say "session only" honestly.
  Future<bool> write({
    required int trackId,
    required String content,
    String source = 'local',
  }) async {
    try {
      if (content.trim().isEmpty) {
        await (_db.delete(
          _db.trackLyrics,
        )..where((t) => t.trackId.equals(trackId))).go();
        return true;
      }
      await _db
          .into(_db.trackLyrics)
          .insertOnConflictUpdate(
            TrackLyricsCompanion.insert(
              trackId: Value(trackId),
              content: content,
              source: Value(source),
              updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
            ),
          );
      return true;
    } catch (_) {
      return false;
    }
  }
}

final lyricsStoreProvider = Provider<LyricsStore>((ref) {
  return LyricsStore(ref.watch(databaseProvider));
});
