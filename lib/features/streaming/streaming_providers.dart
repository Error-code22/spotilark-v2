/// Riverpod wiring for the streaming feature.
///
/// The resolver is a long-lived provider on purpose: its in-memory cache is
/// the 6-hour URL cache. Screens watch the same instance.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/db/app_settings_store.dart';
import '../../core/db/database_provider.dart';
import 'media_extractor.dart';
import 'online_playlist.dart';
import 'online_search.dart';
import 'spotify_playlist.dart';
import 'stream_cache_store.dart';
import 'stream_resolver.dart';
import 'stream_url_cache.dart';
import 'yt_dlp_binary.dart';
import 'yt_dlp_media_extractor.dart';
import 'yt_dlp_online_playlist.dart';
import 'yt_dlp_online_search.dart';
import 'yt_extractor_media_extractor.dart';
import 'yt_extractor_online_playlist.dart';
import 'yt_extractor_online_search.dart';

bool get _isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Where the desktop build runs `yt-dlp` from, or null when none is installed.
///
/// Resolution is asynchronous only because the app-data folder comes from
/// `path_provider`; the lookup itself touches no process and no network. Until
/// it lands, consumers pass `binary: null` and the yt-dlp classes fall back to
/// `SPOTILARK_YTDLP` / `PATH`, which is exactly the pre-existing behaviour.
final ytDlpBinaryProvider =
    NotifierProvider<YtDlpBinaryController, YtDlpLocation?>(
      YtDlpBinaryController.new,
    );

class YtDlpBinaryController extends Notifier<YtDlpLocation?> {
  /// `app_settings` key for a hand-picked binary path.
  static const overrideKey = 'settings.tools.ytDlpPath';

  String? _override;

  @override
  YtDlpLocation? build() {
    if (!_isDesktop) return null;
    _restore();
    return null;
  }

  /// Re-runs the lookup, e.g. after a download or when the user asks.
  Future<void> refresh() async {
    if (!_isDesktop) return;
    await _locate();
  }

  /// Pins a specific binary (or clears the pin with null).
  Future<void> setOverride(String? path) async {
    _override = path;
    try {
      final store = AppSettingsStore(ref.read(databaseProvider));
      if (path == null || path.isEmpty) {
        await store.delete(overrideKey);
      } else {
        await store.set(overrideKey, path);
      }
    } catch (_) {
      // A convenience setting: failing to persist must not break Tools.
    }
    await _locate();
  }

  Future<void> _restore() async {
    try {
      final stored = await AppSettingsStore(
        ref.read(databaseProvider),
      ).get(overrideKey);
      _override = stored;
    } catch (_) {
      _override = null;
    }
    await _locate();
  }

  Future<void> _locate() async {
    try {
      final appData = await getApplicationSupportDirectory();
      final locator = YtDlpBinaryLocator(
        appDataDirectory: appData.path,
        applicationDirectory: File(Platform.resolvedExecutable).parent.path,
      );
      final found = locator.locate(overridePath: _override);
      if (!ref.mounted) return;
      state = found;
    } catch (_) {
      if (!ref.mounted) return;
      state = null;
    }
  }
}

/// Android -> NewPipe on-device. Desktop -> yt-dlp (managed copy first).
final mediaExtractorProvider = Provider<MediaExtractor>((ref) {
  if (Platform.isAndroid) return YtExtractorMediaExtractor();
  if (_isDesktop) {
    // Do not touch the deferred QuickJS library here: constructing the
    // extractor must not force the deferred load. `ensureJsRuntime` loads the
    // library and builds its downloader lazily, on the first real extraction.
    return YtDlpMediaExtractor(binary: ref.watch(ytDlpBinaryProvider)?.path);
  }
  throw UnsupportedError(
    'Online streaming is not supported on ${Platform.operatingSystem}.',
  );
});

/// Persistent disk cache for stream extractions.
///
/// Loaded once at startup (fire-and-forget); the in-memory [StreamUrlCache]
/// hydrates from it when [StreamCacheStore.isLoaded] becomes true.
final streamCacheStoreProvider = Provider<StreamCacheStore>((ref) {
  final store = StreamCacheStore();
  // Fire-and-forget load; audio must never await disk.
  unawaited(store.load());
  ref.onDispose(() => store.dispose());
  return store;
});

final streamResolverProvider = Provider<StreamResolver>((ref) {
  final extractor = ref.watch(mediaExtractorProvider);
  final cache = StreamUrlCache(store: ref.watch(streamCacheStoreProvider));
  return StreamResolver(extractor, cache: cache);
});

/// Same platform split for online search: NewPipe on Android, `yt-dlp` on
/// desktop. Search is separate from extraction so M2 can debounce queries
/// without warming the stream cache.
final onlineSearchProvider = Provider<OnlineSearch>((ref) {
  if (Platform.isAndroid) return YtExtractorOnlineSearch();
  if (_isDesktop) {
    return YtDlpOnlineSearch(binary: ref.watch(ytDlpBinaryProvider)?.path);
  }
  throw UnsupportedError(
    'Online search is not supported on ${Platform.operatingSystem}.',
  );
});

/// Playlist import follows the same platform split. The result is a metadata
/// snapshot; resolution still goes through [streamResolverProvider].
final onlinePlaylistImporterProvider = Provider<OnlinePlaylistImporter>((ref) {
  if (Platform.isAndroid) return YtExtractorPlaylistImporter();
  if (_isDesktop) {
    return YtDlpPlaylistImporter(binary: ref.watch(ytDlpBinaryProvider)?.path);
  }
  throw UnsupportedError(
    'Online playlist import is not supported on ${Platform.operatingSystem}.',
  );
});

/// Desktop-only Spotify playlist import via `yt-dlp` + YouTube matching.
///
/// Android throws: NewPipe has no Spotify extractor.
final spotifyPlaylistImporterProvider = Provider<YtDlpSpotifyPlaylistImporter>((
  ref,
) {
  if (_isDesktop) {
    return YtDlpSpotifyPlaylistImporter(
      binary: ref.watch(ytDlpBinaryProvider)?.path,
    );
  }
  throw UnsupportedError(
    'Spotify playlist import is not supported on ${Platform.operatingSystem}.',
  );
});
