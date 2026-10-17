import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/db/database_provider.dart';
import 'lrc_parser.dart';

/// The fetched-lyrics cache directory (`<appDocuments>/lyrics`), or null when
/// path_provider is unavailable.
///
/// Its own provider so tests can override the VALUE: path_provider is a
/// platform channel, and platform-channel futures never resolve inside a
/// widget test's fake-async zone (M4 trap; file IO hangs the same way, which
/// is why resolution runs in plain tests — see lyrics_resolution_test.dart).
final lyricsCacheDirProvider = FutureProvider<String?>((ref) async {
  try {
    final docs = await getApplicationDocumentsDirectory();
    return p.join(docs.path, 'lyrics');
  } catch (_) {
    return null;
  }
});

/// Lyrics resolution (Screen-Spec §6.1 wiring: `LYRICS_SOURCE_META` /
/// `OPEN_LYRICS_FILE` / `LOCAL_MATCH` — v1 ships the local-match sources).
///
/// Candidate paths per track, first hit wins:
/// 1. `<cacheDir>/<trackId>.lrc` — fetched-lyrics cache, reserved for the
///    M5b remote fetch.
/// 2. `<track folder>/<audio basename>.lrc` — the sidecar, resolved on
///    demand (no scan coupling: a file copied next to a song later is found
///    on next open; no schema change needed).
///
/// All filesystem failures (missing file, Android 13+ scoped-storage denial
/// for non-media files) resolve to null — lyrics are an enhancement, never a
/// crash surface.
final lyricsForTrackProvider =
    FutureProvider.autoDispose.family<LrcDocument?, String>((ref, itemId) async {
  final trackId = trackIdForItemId(itemId);
  if (trackId == null) return null;

  final db = ref.read(databaseProvider);
  final track = await (db.select(db.tracks)
        ..where((t) => t.id.equals(trackId)))
      .getSingleOrNull();
  if (track == null) return null;

  final cacheDir = await ref.read(lyricsCacheDirProvider.future);
  final candidates = <String>[];
  if (cacheDir != null) candidates.add(p.join(cacheDir, '$trackId.lrc'));
  if (track.folderPath.isNotEmpty && track.fileName.isNotEmpty) {
    final base = p.basenameWithoutExtension(track.fileName);
    candidates.add(p.join(track.folderPath, '$base.lrc'));
  }

  for (final path in candidates) {
    final doc = await _readAndParse(path);
    if (doc != null && !doc.isEmpty) return doc;
  }
  return null;
});

/// The trailing integer of a `content://media/.../<id>` MediaItem.id, or null
/// when the id isn't a MediaStore URI (tests use arbitrary ids).
int? trackIdForItemId(String itemId) {
  final uri = Uri.tryParse(itemId);
  if (uri == null || uri.pathSegments.isEmpty) return null;
  return int.tryParse(uri.pathSegments.last);
}

Future<LrcDocument?> _readAndParse(String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    return LrcParser.parse(await file.readAsString());
  } catch (_) {
    // Unreadable (permission) or invalid encoding — treat as no lyrics.
    return null;
  }
}
