/// Spotify playlist import support.
///
/// Playback is YouTube-based (NewPipe / yt-dlp), so a Spotify playlist import
/// means: extract track names + artists from Spotify, then search YouTube for
/// each `{artist} - {title}` to get a playable videoId. The saved snapshot is
/// an `OnlinePlaylist` with YouTube videoIds — exactly like a YouTube import.
///
/// Spotify Web API requires OAuth (client ID/secret + user auth), which is
/// out of scope for v1. Metadata comes from the public embed page on every
/// platform ([EmbedSpotifyPlaylistImporter]); each track is then matched to
/// YouTube through [matchSpotifyTracksToYouTubeWithSearch].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'online_playback.dart';
import 'online_playlist.dart';
import 'online_search.dart';
import 'stream_models.dart';

/// Spotify playlist id pattern: 22 alphanumeric chars.
final RegExp _spotifyPlaylistIdPattern = RegExp(r'^[A-Za-z0-9]{22}$');

bool isSpotifyPlaylistId(String value) =>
    _spotifyPlaylistIdPattern.hasMatch(value.trim());

/// Extracts a Spotify playlist id from a URL. Returns null for non-Spotify
/// links or malformed ids.
String? spotifyPlaylistIdFromUrl(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  // App URI: `spotify:playlist:<id>`.
  if (trimmed.toLowerCase().startsWith('spotify:')) {
    final parts = trimmed.split(':');
    if (parts.length >= 3 && parts[1].toLowerCase() == 'playlist') {
      final id = parts[2].split('?').first.trim();
      return isSpotifyPlaylistId(id) ? id : null;
    }
    return null;
  }

  // Bare id.
  if (!trimmed.contains('/') && !trimmed.contains('?')) {
    return isSpotifyPlaylistId(trimmed) ? trimmed : null;
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return null;
  final host = uri.host.toLowerCase();
  if (!host.endsWith('spotify.com')) return null;

  // Share links can be `/playlist/<id>`, `/embed/playlist/<id>`, a locale
  // prefix (`/intl-pt/playlist/<id>`), or the legacy `/user/<name>/playlist/`.
  // Find the `playlist` segment wherever it sits instead of assuming index 0.
  final segments = uri.pathSegments;
  for (var i = 0; i + 1 < segments.length; i++) {
    if (segments[i].toLowerCase() != 'playlist') continue;
    final id = segments[i + 1];
    if (isSpotifyPlaylistId(id)) return id;
  }
  return null;
}

/// Canonical Spotify playlist URL.
String spotifyPlaylistUrl(String playlistId) =>
    'https://open.spotify.com/playlist/$playlistId';

/// Canonicalizes [input] to a Spotify playlist URL, or null when it isn't one.
String? normalizeSpotifyPlaylistUrl(String input) {
  final id = spotifyPlaylistIdFromUrl(input);
  return id == null ? null : spotifyPlaylistUrl(id);
}

/// One Spotify track extracted from a playlist.
class SpotifyTrack {
  const SpotifyTrack({
    required this.title,
    required this.artist,
    this.durationMs,
  });

  final String title;
  final String artist;
  final int? durationMs;

  /// Best-effort YouTube search query: "Artist - Title".
  String get searchQuery => '$artist - $title'.trim();
}

/// Legacy yt-dlp based Spotify playlist importer.
///
/// yt-dlp dropped Spotify support (its DRM extractor refuses playlists), so
/// the app now uses [EmbedSpotifyPlaylistImporter] from
/// `spotify_url_importer.dart` on every platform. This class is kept only for
/// backwards compatibility with existing callers/tests.
///
/// `yt-dlp` extracts Spotify playlist metadata (track names, artists,
/// durations) without authentication. Each track is then matched to YouTube
/// via [matchSpotifyTracksToYouTubeWithSearch] to obtain a playable videoId.
class YtDlpSpotifyPlaylistImporter {
  YtDlpSpotifyPlaylistImporter({
    String? binary,
    String? cookieFile,
    this.limit = maxImportedPlaylistEntries,
    this.timeout = const Duration(seconds: 120),
    ProcessRunner? runner,
  }) : _binary = binary ?? Platform.environment['SPOTILARK_YTDLP'] ?? 'yt-dlp',
       _cookieFile = cookieFile ?? Platform.environment['SPOTILARK_COOKIES'],
       _runner = runner ?? Process.run;

  final String _binary;
  final String? _cookieFile;
  final int limit;
  final Duration timeout;
  final ProcessRunner _runner;

  Future<List<SpotifyTrack>> importTracks(String url) async {
    final playlistId = spotifyPlaylistIdFromUrl(url);
    if (playlistId == null) {
      throw const OnlinePlaylistException(
        'That does not look like a Spotify playlist link.',
      );
    }
    final sourceUrl = spotifyPlaylistUrl(playlistId);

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
        'Spotify timed out while importing that playlist.',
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

    return _parseTracks(
      Map<String, dynamic>.from(decoded),
      sourceUrl: sourceUrl,
    );
  }

  List<SpotifyTrack> _parseTracks(
    Map<String, dynamic> json, {
    required String sourceUrl,
  }) {
    final tracks = <SpotifyTrack>[];
    final rawEntries = json['entries'];
    if (rawEntries is! List) return tracks;

    final seen = <String>{};
    for (final raw in rawEntries) {
      if (tracks.length >= limit) break;
      if (raw is! Map) continue;
      final entry = Map<String, dynamic>.from(raw);

      final title = _asString(entry['title']) ?? '';
      if (title.isEmpty) continue;

      final artist =
          _asString(entry['artist']) ??
          _asString(entry['uploader']) ??
          _asString(entry['channel']) ??
          '';
      final key = '$artist - $title';
      if (seen.contains(key)) continue;
      seen.add(key);

      tracks.add(
        SpotifyTrack(
          title: title,
          artist: artist,
          durationMs: _asInt(entry['duration']),
        ),
      );
    }
    return tracks;
  }
}

/// Resolves [spotifyTracks] to real YouTube videoIds by searching YouTube for
/// each track's `{artist} - {title}` query.
///
/// Up to [concurrency] searches run in parallel while [onProgress] reports
/// completed lookups; results keep the original track order. A track that
/// doesn't match on YouTube is skipped — the playlist keeps what it can find.
/// When *every* lookup failed with an error (missing search backend, no
/// network, rate limit…), the first error is surfaced instead of an empty
/// list so the UI can say why nothing was matched.
///
/// The returned [OnlineTrack] keeps the clean Spotify title and artist; only
/// the video id, duration and artwork come from the YouTube hit. The first
/// hit is often a lyric/slowed re-upload whose title and channel name make
/// lyrics matching fail, while the Spotify pair is exactly what sources key on.
Future<List<OnlineTrack>> matchSpotifyTracksToYouTubeWithSearch(
  OnlineSearch search,
  List<SpotifyTrack> spotifyTracks, {
  int limit = maxImportedPlaylistEntries,
  int concurrency = 4,
  void Function(int done, int total)? onProgress,
}) async {
  final total = spotifyTracks.length;
  if (total == 0) {
    onProgress?.call(0, 0);
    return const <OnlineTrack>[];
  }

  final workers = concurrency < 1
      ? 1
      : (concurrency > total ? total : concurrency);
  final slots = List<OnlineTrack?>.filled(total, null);
  var next = 0;
  var done = 0;
  var matchedCount = 0;
  Object? firstError;

  Future<void> worker() async {
    while (matchedCount < limit && next < total) {
      final index = next++;
      final track = spotifyTracks[index];
      try {
        final results = await search.search(track.searchQuery);
        final best = results.firstWhere(
          (r) => isYouTubeVideoId(r.videoId),
          orElse: () => const OnlineTrack(videoId: '', title: ''),
        );
        if (best.videoId.isNotEmpty) {
          final spotifyTitle = track.title.trim();
          final spotifyArtist = track.artist.trim();
          final hasArtist =
              spotifyArtist.isNotEmpty && spotifyArtist != 'Unknown Artist';
          slots[index] = OnlineTrack(
            videoId: best.videoId,
            title: spotifyTitle.isNotEmpty ? spotifyTitle : best.title,
            uploader: hasArtist ? spotifyArtist : best.uploader,
            duration: best.duration > Duration.zero
                ? best.duration
                : (track.durationMs != null
                      ? Duration(milliseconds: track.durationMs!)
                      : Duration.zero),
            thumbnailUrl: bestYouTubeArtwork(best.videoId, best.thumbnailUrl),
          );
          matchedCount++;
        }
      } catch (error) {
        // One unmatched track must not stop the import.
        firstError ??= error;
      } finally {
        done++;
        onProgress?.call(done, total);
      }
    }
  }

  await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  if (done < total) onProgress?.call(total, total);

  final matched = <OnlineTrack>[
    for (final slot in slots) ?slot,
  ];
  final error = firstError;
  if (matched.isEmpty && error != null) {
    if (error is OnlineSearchException) {
      throw OnlinePlaylistException(error.message, error);
    }
    throw OnlinePlaylistException('Could not search YouTube.', error);
  }
  return matched.length > limit ? matched.sublist(0, limit) : matched;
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
