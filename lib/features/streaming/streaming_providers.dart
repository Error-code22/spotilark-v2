/// Riverpod wiring for the streaming feature.
///
/// The resolver is a long-lived provider on purpose: its in-memory cache is
/// the 6-hour URL cache. Screens watch the same instance.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/db/app_settings_store.dart';
import '../../core/db/database_provider.dart';
import 'media_extractor.dart';
import 'online_playlist.dart';
import 'online_search.dart';
import 'spotify_playlist.dart';
import 'stream_resolver.dart';
import 'yt_dlp_binary.dart';
import 'yt_dlp_media_extractor.dart';
import 'yt_dlp_online_playlist.dart';
import 'yt_dlp_online_search.dart';
import 'yt_extractor_media_extractor.dart';
import 'yt_extractor_online_playlist.dart';
import 'yt_extractor_online_search.dart';

// Deferred import — only loaded on desktop where QuickJS is actually used.
// This keeps QuickJS-related code out of the Android compile path so R8
// doesn't see references to jdk.dynalink/java.beans from transitive deps.
import 'quickjs_downloader.dart' deferred as quickjs_downloader;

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
    // Load deferred QuickJS library before instantiating (desktop-only code path).
    quickjs_downloader.loadLibrary();
    return YtDlpMediaExtractor(
      binary: ref.watch(ytDlpBinaryProvider)?.path,
      quickJsDownloader: quickjs_downloader.QuickJsDownloader(client: http.Client()),
    );
  }
  throw UnsupportedError(
    'Online streaming is not supported on ${Platform.operatingSystem}.',
  );
});

final streamResolverProvider = Provider<StreamResolver>((ref) {
  return StreamResolver(ref.watch(mediaExtractorProvider));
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
