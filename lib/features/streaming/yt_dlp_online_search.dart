/// Desktop online search: `yt-dlp` in flat-playlist mode.
///
/// `ytsearchN:` returns metadata only; no media is downloaded. This mirrors
/// the M1 desktop backend so search and resolution share one dependency.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'online_search.dart';
import 'stream_models.dart';
import 'yt_dlp_media_extractor.dart' show ProcessRunner;

class YtDlpOnlineSearch implements OnlineSearch {
  YtDlpOnlineSearch({
    String? binary,
    String? cookieFile,
    this.limit = 25,
    this.timeout = const Duration(seconds: 45),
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
  Future<List<OnlineTrack>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <OnlineTrack>[];

    final args = <String>[
      '-J',
      '--flat-playlist',
      '--no-warnings',
      '--skip-download',
      if (_cookieFile != null) ...['--cookies', _cookieFile],
      'ytsearch$limit:$trimmed',
    ];

    final ProcessResult result;
    try {
      result = await _runner(_binary, args).timeout(timeout);
    } on ProcessException catch (error) {
      throw OnlineSearchException(
        'yt-dlp could not be started. Install it or set SPOTILARK_YTDLP.',
        error,
      );
    } on TimeoutException catch (error) {
      throw OnlineSearchException('YouTube search timed out.', error);
    }

    if (result.exitCode != 0) {
      final stderr = '${result.stderr}'.trim();
      throw OnlineSearchException(
        stderr.isEmpty
            ? 'yt-dlp exited with code ${result.exitCode}.'
            : stderr.split('\n').first,
      );
    }

    final stdout = '${result.stdout}'.trim();
    if (stdout.isEmpty) {
      throw const OnlineSearchException('yt-dlp returned no search results.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(stdout);
    } on FormatException catch (error) {
      throw OnlineSearchException('yt-dlp returned invalid JSON.', error);
    }
    if (decoded is! Map) {
      throw const OnlineSearchException('yt-dlp returned unexpected JSON.');
    }

    return parseYtDlpOnlineSearch(
      Map<String, dynamic>.from(decoded),
      limit: limit,
    );
  }
}

/// Normalizes a `ytsearch` `-J` payload. Public so the mapping is testable
/// without spawning a process or touching the network.
List<OnlineTrack> parseYtDlpOnlineSearch(
  Map<String, dynamic> json, {
  int limit = 25,
}) {
  final rawEntries = json['entries'];
  if (rawEntries is! List) return const <OnlineTrack>[];

  final tracks = <OnlineTrack>[];
  final seen = <String>{};

  for (final raw in rawEntries) {
    if (raw is! Map) continue;
    final entry = Map<String, dynamic>.from(raw);

    var videoId = _asString(entry['id']) ?? '';
    if (!isYouTubeVideoId(videoId)) {
      videoId = normalizeVideoId(_asString(entry['url']) ?? '');
    }
    if (!isYouTubeVideoId(videoId) || !seen.add(videoId)) continue;

    final title = _asString(entry['title']) ?? videoId;
    tracks.add(
      OnlineTrack(
        videoId: videoId,
        title: title,
        uploader:
            _asString(entry['uploader']) ?? _asString(entry['channel']) ?? '',
        duration: Duration(seconds: _asInt(entry['duration'])),
        thumbnailUrl: _bestThumbnail(entry) ?? youtubeThumbnailUrl(videoId),
      ),
    );
    if (tracks.length >= limit) break;
  }

  return tracks;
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
