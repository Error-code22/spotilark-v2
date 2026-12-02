/// Spotify playlist import via direct URL scraping (mobile + desktop).
///
/// Fetches the Spotify playlist page HTML and parses the embedded JSON data
/// to extract track names and artists. No OAuth, no API keys — purely public
/// page scraping. Each track is then matched to YouTube via
/// [matchSpotifyTracksToYouTube].
///
/// This works on any platform with internet access, replacing the
/// desktop-only yt-dlp Spotify import for mobile users.
library;

import 'package:http/http.dart' as http;

import 'online_playlist.dart';
import 'spotify_playlist.dart';

/// Spotify playlist page HTML patterns for embedded track data.
///
/// Spotify embeds playlist data in `__NEXT_DATA__` and other script tags.
/// We look for the most common patterns and fall back gracefully.
final RegExp _spotifyTrackPattern = RegExp(
  r'"name"\s*:\s*"([^"]+)"\s*,\s*"artists"\s*:\s*\[[^\]]*"name"\s*:\s*"([^"]+)"',
  multiLine: true,
  caseSensitive: false,
);

/// Extracts the Spotify playlist ID from a URL or bare ID.
String? spotifyPlaylistIdFromUrlV2(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;

  // Bare ID (22 alphanumeric chars).
  if (!trimmed.contains('/') && !trimmed.contains('?')) {
    return isSpotifyPlaylistId(trimmed) ? trimmed : null;
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return null;
  final host = uri.host.toLowerCase();
  if (!host.endsWith('spotify.com')) return null;

  final segments = uri.pathSegments;
  if (segments.length >= 2 && segments[0] == 'playlist') {
    final id = segments[1];
    if (isSpotifyPlaylistId(id)) return id;
  }
  return null;
}

/// Fetches a Spotify playlist page and extracts track names and artists.
///
/// Returns the playlist title and a list of [SpotifyTrack] objects.
/// Throws [OnlinePlaylistException] on any failure.
Future<ImportedPlaylist> importSpotifyPlaylistFromUrl(String url) async {
  final playlistId = spotifyPlaylistIdFromUrlV2(url);
  if (playlistId == null) {
    throw const OnlinePlaylistException(
      'That does not look like a Spotify playlist link.',
    );
  }

  final pageUrl = 'https://open.spotify.com/playlist/$playlistId';
  final response = await http.get(
    Uri.parse(pageUrl),
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      'Accept': 'text/html,application/xhtml+xml',
      'Accept-Language': 'en-US,en;q=0.9',
    },
  ).timeout(const Duration(seconds: 15));

  if (response.statusCode != 200) {
    throw OnlinePlaylistException(
      'Spotify returned status ${response.statusCode}. Try again later.',
    );
  }

  final html = response.body;

  // Try to extract the playlist title.
  final titleMatch = RegExp(
    r'"name"\s*:\s*"([^"]+)"\s*,\s*"type"\s*:\s*"playlist"',
    multiLine: true,
    caseSensitive: false,
  ).firstMatch(html);
  final playlistTitle = titleMatch?.group(1) ?? 'Spotify playlist';

  // Extract track names and artists from embedded JSON.
  final tracks = <SpotifyTrack>[];
  final seen = <String>{};

  final matches = _spotifyTrackPattern.allMatches(html);
  for (final match in matches) {
    final trackName = match.group(1) ?? '';
    final artistName = match.group(2) ?? '';

    if (trackName.isEmpty || artistName.isEmpty) continue;

    final key = '$artistName - $trackName'.toLowerCase();
    if (seen.contains(key)) continue;
    seen.add(key);

    tracks.add(SpotifyTrack(title: trackName, artist: artistName));
  }

  if (tracks.isEmpty) {
    throw const OnlinePlaylistException(
      'No tracks found on that Spotify playlist. It may be private or empty.',
    );
  }

  return ImportedPlaylist(title: playlistTitle, tracks: tracks);
}

/// A parsed playlist import result.
class ImportedPlaylist {
  const ImportedPlaylist({
    required this.title,
    required this.tracks,
  });

  final String title;
  final List<SpotifyTrack> tracks;
}
