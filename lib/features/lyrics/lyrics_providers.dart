import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/db/app_settings_store.dart';
import '../../core/db/database_provider.dart';
import 'lrc_parser.dart';
import 'lyrics_fetcher.dart';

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
final lyricsForTrackProvider = FutureProvider.autoDispose
    .family<LrcDocument?, String>((ref, itemId) async {
      final trackId = trackIdForItemId(itemId);
      if (trackId == null) return null;

      final db = ref.read(databaseProvider);
      final track = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(trackId))).getSingleOrNull();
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

// ── M8d: online fetch ──────────────────────────────────────────────────────

/// Shared HTTP client for the lyrics sources. Tests never build it (they
/// override [lyricsFetcherProvider] or [httpClientProvider] itself).
final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// The source chain. Genius is compiled in only with
/// `--dart-define GENIUS_ACCESS_TOKEN=…`; without it the chain is keyless.
final lyricsFetcherProvider = Provider<LyricsFetcher>((ref) {
  return LyricsFetcher(ref.watch(httpClientProvider));
});

/// Settings → Lyrics → "Search lyrics online" (Lark §11.1's lyrics subgroup,
/// trimmed to one switch — our sources are keyless). Defaults ON: Lark
/// fetches by default, and a local `.lrc` always wins, so the network is only
/// ever touched for songs that have no lyrics on disk.
final lyricsOnlineProvider = NotifierProvider<LyricsOnlineController, bool>(
  LyricsOnlineController.new,
);

class LyricsOnlineController extends Notifier<bool> {
  static const _key = 'settings.lyrics.online';

  @override
  bool build() {
    _restore();
    return true;
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      if (raw == null) return;
      final enabled = raw == '1';
      if (enabled != state) state = enabled;
    } catch (_) {
      // Default stands.
    }
  }

  void set(bool enabled) {
    if (enabled == state) return;
    state = enabled;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, enabled ? '1' : '0').catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

/// One online search for a MediaItem: resolves the track row, runs the
/// [LyricsFetcher] chain, writes a hit to the resolver's FIRST cache
/// candidate (`<trackId>.lrc`) and invalidates the resolver so every surface
/// (inline line, page reopened later) picks it up under its own weight.
class LyricsFetchController {
  LyricsFetchController(this._ref);

  final Ref _ref;

  Future<LyricsFetchResult> fetchFor(String itemId) async {
    final trackId = trackIdForItemId(itemId);
    if (trackId == null) return const LyricsFetchResult.notFound();

    final db = _ref.read(databaseProvider);
    final track = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    if (track == null) return const LyricsFetchResult.notFound();

    final result = await _ref.read(lyricsFetcherProvider).fetch(track);
    if (result.status == LyricsFetchStatus.found && result.lrcText != null) {
      await _writeCache(trackId, result.lrcText!);
      _ref.invalidate(lyricsForTrackProvider(itemId));
    }
    return result;
  }

  /// Writes the user's edits to the fetched-lyrics cache. Returns false when
  /// storage is unavailable, so the page says "session only" instead of
  /// claiming a durable save.
  Future<bool> saveFor(String itemId, String text) async {
    final trackId = trackIdForItemId(itemId);
    if (trackId == null) return false;
    final ok = await _writeCache(trackId, text);
    if (ok) _ref.invalidate(lyricsForTrackProvider(itemId));
    return ok;
  }

  Future<bool> _writeCache(int trackId, String text) async {
    try {
      final dir = await _ref.read(lyricsCacheDirProvider.future);
      if (dir == null) return false;
      final folder = Directory(dir);
      if (!await folder.exists()) await folder.create(recursive: true);
      await File(p.join(dir, '$trackId.lrc')).writeAsString(text);
      return true;
    } catch (_) {
      // Read-only storage or a denied path — the in-memory result still
      // renders this session; the next open simply searches again.
      return false;
    }
  }
}

final lyricsFetchControllerProvider = Provider<LyricsFetchController>(
  LyricsFetchController.new,
);
