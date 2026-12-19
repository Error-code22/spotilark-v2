import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/db/app_database.dart';
import '../../core/db/app_settings_store.dart';
import '../../core/db/database_provider.dart';
import '../../../core/audio/media_item_track_id.dart';
import '../../../features/playback/data/playback_providers.dart';
import 'lrc_parser.dart';
import 'lyrics_fetcher.dart';
import 'lyrics_store.dart';

/// Legacy fetched-lyrics directory (`<appDocuments>/lyrics`), or null when
/// path_provider is unavailable. Schema v8 stores new lyrics in SQLite; this
/// seam remains so existing `<trackId>.lrc` files are imported on first read.
///
/// Its own provider so tests can override the VALUE: path_provider is a
/// platform channel, and platform-channel futures never resolve inside a
/// widget test's fake-async zone (M4 trap; file IO hangs the same way, which is
/// why resolution runs in plain tests — see lyrics_resolution_test.dart).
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
/// First hit wins:
/// 1. The local SQLite `lyrics` row — online-fetch hits, user edits, and
///    legacy cache files imported on an earlier read.
/// 2. `<cacheDir>/<trackId>.lrc` — the pre-v8 cache file. It is parsed and
///    copied into SQLite once, then the SQL row wins.
/// 3. `<track folder>/<audio basename>.lrc` — the sidecar, resolved on
///    demand (no scan coupling: a file copied next to a song later is found
///    on next open; the external file is never copied into SQLite).
///
/// All storage/filesystem failures (missing file, Android 13+ scoped-storage
/// denial for non-media files) resolve to null — lyrics are an enhancement,
/// never a crash surface.
final lyricsForTrackProvider = FutureProvider.autoDispose
    .family<LrcDocument?, String>((ref, itemId) async {
      final trackId = trackIdForPlaybackItem(ref, itemId);
      if (trackId != null) {
        final db = ref.read(databaseProvider);
        final track = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(trackId))).getSingleOrNull();
        if (track == null) return null;

        final store = ref.read(lyricsStoreProvider);
        final stored = await store.read(trackId);
        if (stored != null) {
          final doc = LrcParser.parse(stored);
          if (!doc.isEmpty) return doc;
        }

        final cacheDir = await ref.read(lyricsCacheDirProvider.future);
        if (cacheDir != null) {
          final legacy = await _readLyricsFile(
            p.join(cacheDir, '$trackId.lrc'),
          );
          if (legacy != null) {
            await store.write(
              trackId: trackId,
              content: legacy.text,
              source: 'legacy',
            );
            return legacy.document;
          }
        }

        if (track.folderPath.isNotEmpty && track.fileName.isNotEmpty) {
          final base = p.basenameWithoutExtension(track.fileName);
          final sidecar = await _readLyricsFile(
            p.join(track.folderPath, '$base.lrc'),
          );
          if (sidecar != null) return sidecar.document;
        }
        return null;
      }

      /// YouTube items have id `youtube:<videoId>` — no local track row, so
      /// resolve lyrics from the online chain using the MediaItem's title +
      /// uploader (artist). Respects the "Search lyrics online" setting.
      if (itemId.startsWith('youtube:')) {
        final onlineEnabled = ref.watch(lyricsOnlineProvider);
        if (!onlineEnabled) return null;

        final mediaItem = ref.watch(mediaItemProvider).asData?.value;
        if (mediaItem == null || mediaItem.id != itemId) return null;

        final result = await ref
            .read(lyricsFetcherProvider)
            .fetch(_trackForOnlineItem(mediaItem));
        if (result.status == LyricsFetchStatus.found &&
            result.lrcText != null) {
          return result.document;
        }
        return null;
      }

      return null;
    });

/// Builds the lyrics-lookup [Track] for an online (`youtube:`) item. There is
/// no library row, so title/artist come from the item itself: playlist
/// metadata carried in extras (e.g. clean Spotify names) wins over the
/// YouTube video title and channel name.
Track _trackForOnlineItem(MediaItem mediaItem) {
  final extras = mediaItem.extras;
  final hintTitle = extras?['lyricsTitle'];
  final hintArtist = extras?['lyricsArtist'];
  final title = hintTitle is String && hintTitle.trim().isNotEmpty
      ? hintTitle.trim()
      : mediaItem.title;
  final artist = hintArtist is String && hintArtist.trim().isNotEmpty
      ? hintArtist.trim()
      : mediaItem.artist ?? '';
  return Track(
    id: 0,
    title: title,
    artist: artist,
    album: '',
    durationMs: mediaItem.duration?.inMilliseconds ?? 0,
    sizeBytes: 0,
    dateAddedSec: 0,
    dateModifiedSec: 0,
    mimeType: 'audio/mpeg',
    isVideo: false,
    folderPath: '',
    fileName: '',
    isHidden: false,
    isUserHidden: false,
    playCount: 0,
    isFavorite: false,
    favoritedAtMs: 0,
    lastPlayedAtMs: 0,
    listenedMs: 0,
    isHiddenSuppressed: false,
    isDeleted: false,
  );
}

/// The trailing integer of a `content://media/.../<id>` MediaItem.id, or null
/// when the id isn't a MediaStore URI (tests use arbitrary ids).
int? trackIdForItemId(String itemId) => trackIdFromPlaybackId(itemId);

/// The library row behind [itemId]: prefers the `trackId` extra on the live
/// [MediaItem] (desktop source ids are `file://` URIs ending in the file
/// name, so parsing them cannot work), then falls back to the content-URI
/// parse for items without extras.
int? trackIdForPlaybackItem(Ref ref, String itemId) {
  try {
    final item = ref.read(mediaItemProvider).asData?.value;
    if (item != null && item.id == itemId) {
      final id = trackIdFromMediaItem(item);
      if (id != null) return id;
    }
  } catch (_) {
    // No audio handler in a plain harness — fall back to the URI parse.
  }
  return trackIdForItemId(itemId);
}

Future<({String text, LrcDocument document})?> _readLyricsFile(
  String path,
) async {
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    final text = await file.readAsString();
    final document = LrcParser.parse(text);
    return document.isEmpty ? null : (text: text, document: document);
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
/// [LyricsFetcher] chain, writes a hit to the local `lyrics` table and
/// invalidates the resolver so every surface (inline line, page reopened later)
/// picks it up under its own weight.
class LyricsFetchController {
  LyricsFetchController(this._ref);

  final Ref _ref;

  Future<LyricsFetchResult> fetchFor(String itemId) async {
    final trackId = trackIdForPlaybackItem(_ref, itemId);
    if (trackId == null) {
      // Online (`youtube:`) items have no library row to cache against, but
      // the lyrics page still runs its auto/explicit online search on them.
      if (itemId.startsWith('youtube:')) {
        final mediaItem = _ref.read(mediaItemProvider).asData?.value;
        if (mediaItem != null && mediaItem.id == itemId) {
          return _ref
              .read(lyricsFetcherProvider)
              .fetch(_trackForOnlineItem(mediaItem));
        }
      }
      return const LyricsFetchResult.notFound();
    }

    final db = _ref.read(databaseProvider);
    final track = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    if (track == null) return const LyricsFetchResult.notFound();

    final result = await _ref.read(lyricsFetcherProvider).fetch(track);
    if (result.status == LyricsFetchStatus.found && result.lrcText != null) {
      await _ref
          .read(lyricsStoreProvider)
          .write(
            trackId: trackId,
            content: result.lrcText!,
            source: result.source ?? 'online',
          );
      _ref.invalidate(lyricsForTrackProvider(itemId));
    }
    return result;
  }

  /// Writes the user's edits to the local `lyrics` table. Returns false when
  /// SQLite rejects the write, so the page says "session only" instead of
  /// claiming a durable save.
  Future<bool> saveFor(String itemId, String text) async {
    final trackId = trackIdForPlaybackItem(_ref, itemId);
    if (trackId == null) return false;
    final ok = await _ref
        .read(lyricsStoreProvider)
        .write(trackId: trackId, content: text, source: 'user');
    if (ok) _ref.invalidate(lyricsForTrackProvider(itemId));
    return ok;
  }
}

final lyricsFetchControllerProvider = Provider<LyricsFetchController>(
  LyricsFetchController.new,
);
