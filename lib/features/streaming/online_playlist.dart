/// M10 — importing a YouTube playlist as a metadata snapshot.
///
/// Import is deliberately a one-shot fetch: the app stores video ids and the
/// display metadata, never signed stream URLs. Browsing works offline; each
/// play goes through `StreamResolver`, which re-mints the URL after the
/// 6-hour cache window. Automatic re-sync is a later feature.
library;

import 'online_search.dart';

/// Upper bound for one import. Long playlists are truncated rather than
/// turning a tap into a multi-minute extraction.
const int maxImportedPlaylistEntries = 500;

/// A fetched YouTube playlist, ready to save.
class OnlinePlaylist {
  const OnlinePlaylist({
    required this.title,
    required this.sourceUrl,
    this.uploader = '',
    this.tracks = const <OnlineTrack>[],
    this.thumbnailUrl,
  });

  final String title;
  final String uploader;

  /// Canonical `https://www.youtube.com/playlist?list=...` URL.
  final String sourceUrl;

  /// Playlist-level thumbnail (best-effort; may be null). Captured during
  /// import and persisted as the playlist cover.
  final String? thumbnailUrl;

  final List<OnlineTrack> tracks;
}

/// Platform backend for playlist import: NewPipe on Android, yt-dlp on
/// desktop. Mirrors the search split.
abstract interface class OnlinePlaylistImporter {
  Future<OnlinePlaylist> import(String url);
}

class OnlinePlaylistException implements Exception {
  const OnlinePlaylistException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() {
    final suffix = cause == null ? '' : ' ($cause)';
    return 'OnlinePlaylistException: $message$suffix';
  }
}

/// YouTube playlist ids are URL-safe and comfortably longer than a video id.
/// Radio/mix lists (`RD…`) and personal lists (`LL…`) are accepted too — the
/// extractor decides whether they are playable.
final RegExp _playlistIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,100}$');

bool isYouTubePlaylistId(String value) =>
    _playlistIdPattern.hasMatch(value.trim());

/// Extracts the `list=` id from a YouTube/YouTube Music playlist link. Returns
/// null for video-only links, other hosts, and malformed ids.
String? youTubePlaylistIdFromUrl(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  // Accept a bare id for power users, but never a random sentence.
  if (!trimmed.contains('/') &&
      !trimmed.contains('?') &&
      isYouTubePlaylistId(trimmed)) {
    return trimmed;
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return null;
  final host = uri.host.toLowerCase();
  if (host != 'youtu.be' && !host.endsWith('youtube.com')) return null;

  final list = uri.queryParameters['list'];
  if (list == null || !isYouTubePlaylistId(list)) return null;
  return list;
}

/// Canonical link stored in `playlists.source_url`.
String youTubePlaylistUrl(String playlistId) =>
    'https://www.youtube.com/playlist?list=$playlistId';

/// Validates [input] and returns the canonical URL, or null when it is not a
/// YouTube playlist link.
String? normalizeYouTubePlaylistUrl(String input) {
  final id = youTubePlaylistIdFromUrl(input);
  return id == null ? null : youTubePlaylistUrl(id);
}

/// Adds [tracks] to [target], dropping malformed and duplicate ids and
/// respecting [limit]. Both platform mappings share this rule so the saved
/// snapshot is identical no matter where it was fetched.
void appendOnlinePlaylistTracks(
  List<OnlineTrack> target,
  Iterable<OnlineTrack> tracks, {
  int limit = maxImportedPlaylistEntries,
}) {
  if (target.length >= limit) return;
  final seen = target.map((track) => track.videoId).toSet();
  for (final track in tracks) {
    if (target.length >= limit) break;
    if (!isYouTubeVideoId(track.videoId) || !seen.add(track.videoId)) continue;
    target.add(track);
  }
}
