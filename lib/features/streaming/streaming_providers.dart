/// Riverpod wiring for the streaming feature.
///
/// The resolver is a long-lived provider on purpose: its in-memory cache is
/// the 6-hour URL cache. Screens watch the same instance.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'media_extractor.dart';
import 'online_playlist.dart';
import 'online_search.dart';
import 'spotify_playlist.dart';
import 'stream_resolver.dart';
import 'yt_dlp_media_extractor.dart';
import 'yt_dlp_online_playlist.dart';
import 'yt_dlp_online_search.dart';
import 'yt_extractor_media_extractor.dart';
import 'yt_extractor_online_playlist.dart';
import 'yt_extractor_online_search.dart';

/// Android -> NewPipe on-device. Desktop -> system yt-dlp.
final mediaExtractorProvider = Provider<MediaExtractor>((ref) {
  if (Platform.isAndroid) return YtExtractorMediaExtractor();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return YtDlpMediaExtractor();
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
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return YtDlpOnlineSearch();
  }
  throw UnsupportedError(
    'Online search is not supported on ${Platform.operatingSystem}.',
  );
});

/// Playlist import follows the same platform split. The result is a metadata
/// snapshot; resolution still goes through [streamResolverProvider].
final onlinePlaylistImporterProvider = Provider<OnlinePlaylistImporter>((ref) {
  if (Platform.isAndroid) return YtExtractorPlaylistImporter();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return YtDlpPlaylistImporter();
  }
  throw UnsupportedError(
    'Online playlist import is not supported on ${Platform.operatingSystem}.',
  );
});

/// Desktop-only Spotify playlist import via `yt-dlp` + YouTube matching.
///
/// Android throws: NewPipe has no Spotify extractor.
final spotifyPlaylistImporterProvider =
    Provider<YtDlpSpotifyPlaylistImporter>((ref) {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return YtDlpSpotifyPlaylistImporter();
  }
  throw UnsupportedError(
    'Spotify playlist import is not supported on ${Platform.operatingSystem}.',
  );
});
