/// Desktop playlist import: `yt-dlp -J --flat-playlist --skip-download`.
///
/// Flat mode returns ids and display metadata without extracting media, so a
/// 500-video playlist costs one process launch instead of 500 extractions.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'online_playlist.dart';
import 'online_search.dart';
import 'stream_models.dart';

class YtDlpPlaylistImporter implements OnlinePlaylistImporter {
  YtDlpPlaylistImporter({
    String? binary,
    String? cookieFile,
    this.limit = maxImportedPlaylistEntries,
    this.timeout = const Duration(seconds: 120),
    ProcessRunner? runner,
  }) : _binary = binary ?? Platform.environment['SPOTILARK_YTDLP'] ?? 'yt-dlp',
       _cookieFile = cookieFile ?? _environmentCookieFile(),
       _runner = runner ?? Process.run;

  final String _binary;
  final String? _cookieFile;
  final int limit;
  final Duration timeout;
  final ProcessRunner _runner;

  static String? _environmentCookieFile() {
    final path = Platform.environment['SPOTILARK_COOKIES'];
    return path == null || path.isEmpty ? null : path;
  }

  @override
  Future<OnlinePlaylist> import(String url) async {
    final sourceUrl = normalizeYouTubePlaylistUrl(url);
    if (sourceUrl == null) {
      throw const OnlinePlaylistException(
        'That does not look like a YouTube playlist link.',
      );
    }

    final args = <String>[
      '-J',
      '--flat-playlist',
      '--no-warnings',
      '--skip-download',
      if (_cookieFile != null) ...['--cookies', _cookieFile],
      sourceUrl,
    ];

    final ProcessResult result;
    try {
      result = await _runner(_binary, args).timeout(timeout);
    } on ProcessException catch (error) {
      throw OnlinePlaylistException(
        'yt-dlp could not be started. Install it or set SPOTILARK_YTDLP.',
        error,
      );
    } on TimeoutException catch (error) {
      throw OnlinePlaylistException(
        'YouTube timed out while importing that playlist.',
        error,
      );
    }

    if (result.exitCode != 0) {
      final stderr = '${result.stderr}'.trim();
      throw OnlinePlaylistException(
        stderr.isEmpty
            ? 'yt-dlp exited with code ${result.exitCode}.'
            : stderr.split('\n').first,
      );
    }

    final stdout = '${result.stdout}'.trim();
    if (stdout.isEmpty) {
      throw const OnlinePlaylistException('yt-dlp returned no playlist data.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(stdout);
    } on FormatException catch (error) {
      throw OnlinePlaylistException('yt-dlp returned invalid JSON.', error);
    }
    if (decoded is! Map) {
      throw const OnlinePlaylistException('yt-dlp returned unexpected JSON.');
    }

    final playlist = parseYtDlpPlaylist(
      Map<String, dynamic>.from(decoded),
      sourceUrl: sourceUrl,
      limit: limit,
    );
    if (playlist.tracks.isEmpty) {
      throw const OnlinePlaylistException(
        'This playlist has no playable videos.',
      );
    }
    return playlist;
  }
}

/// Normalizes a flat-playlist `-J` payload. Public so the mapping is testable
/// without spawning a process or touching the network.
OnlinePlaylist parseYtDlpPlaylist(
  Map<String, dynamic> json, {
  required String sourceUrl,
  int limit = maxImportedPlaylistEntries,
}) {
  final title = _asString(json['title']) ?? 'YouTube playlist';
  final uploader =
      _asString(json['uploader']) ?? _asString(json['channel']) ?? '';

  // Playlist-level thumbnail: yt-dlp may return a `thumbnail` URL or a
  // `thumbnails` list at the top level.
  final String? playlistThumbnail;
  final direct = _asString(json['thumbnail']);
  if (direct != null) {
    playlistThumbnail = direct;
  } else {
    final thumbnails = json['thumbnails'];
    playlistThumbnail = thumbnails is List
        ? _bestThumbnailFromList(thumbnails)
        : null;
  }

  final tracks = <OnlineTrack>[];
  final rawEntries = json['entries'];
  if (rawEntries is List) {
    final seen = <String>{};
    for (final raw in rawEntries) {
      if (tracks.length >= limit) break;
      if (raw is! Map) continue;
      final entry = Map<String, dynamic>.from(raw);

      var videoId = _asString(entry['id']) ?? '';
      if (!isYouTubeVideoId(videoId)) {
        videoId = normalizeVideoId(_asString(entry['url']) ?? '');
      }
      if (!isYouTubeVideoId(videoId) || !seen.add(videoId)) continue;

      tracks.add(
        OnlineTrack(
          videoId: videoId,
          title: _asString(entry['title']) ?? videoId,
          uploader:
              _asString(entry['uploader']) ??
              _asString(entry['channel']) ??
              uploader,
          duration: Duration(seconds: _asInt(entry['duration'])),
          thumbnailUrl:
              _bestThumbnail(entry) ?? youtubeThumbnailUrl(videoId),
        ),
      );
    }
  }

  return OnlinePlaylist(
    title: title,
    uploader: uploader,
    sourceUrl: sourceUrl,
    thumbnailUrl: playlistThumbnail,
    tracks: tracks,
  );
}

String? _bestThumbnail(Map<String, dynamic> entry) {
  final direct = _asString(entry['thumbnail']);
  if (direct != null) return direct;

  final thumbnails = entry['thumbnails'];
  if (thumbnails is! List) return null;

  String? best;
  var bestWidth = -1;
  for (final raw in thumbnails) {
    if (raw is! Map) continue;
    final url = _asString(raw['url']);
    if (url == null) continue;
    final width = _asInt(raw['width']);
    if (width >= bestWidth) {
      best = url;
      bestWidth = width;
    }
  }
  return best;
}

/// Playlist-level thumbnail from a `thumbnails` list. Picks the widest entry.
String? _bestThumbnailFromList(List<dynamic> thumbnails) {
  String? best;
  var bestWidth = -1;
  for (final raw in thumbnails) {
    if (raw is! Map) continue;
    final url = _asString(raw['url']);
    if (url == null) continue;
    final width = _asInt(raw['width']);
    if (width >= bestWidth) {
      best = url;
      bestWidth = width;
    }
  }
  return best;
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

String? _asString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
