/// Spotify playlist import via direct URL scraping (mobile + desktop).
///
/// Fetches the Spotify embed playlist page HTML and parses the `__NEXT_DATA__`
/// JSON to extract track names, artists, and durations. No OAuth, no API keys —
/// purely public page scraping. Each track is then matched to YouTube via
/// [matchSpotifyTracksToYouTube].
///
/// This works on any platform with internet access, replacing the
/// desktop-only yt-dlp Spotify import for mobile users.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'online_playlist.dart';
import 'spotify_playlist.dart';

/// Extracts the `__NEXT_DATA__` JSON from a Spotify embed page HTML.
String? _extractNextDataJson(String html) {
  final match = RegExp(
    r'<script id="__NEXT_DATA__" type="application/json">([\s\S]*?)</script>',
    caseSensitive: false,
  ).firstMatch(html);
  return match?.group(1)?.trim();
}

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

/// Fetches a Spotify embed playlist page and extracts track names, artists,
/// and durations from the `__NEXT_DATA__` JSON.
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

  // Use the embed page which contains track data in __NEXT_DATA__ JSON.
  final pageUrl = 'https://open.spotify.com/embed/playlist/$playlistId';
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

  // Extract and parse the __NEXT_DATA__ JSON.
  final jsonText = _extractNextDataJson(html);
  if (jsonText == null || jsonText.isEmpty) {
    throw const OnlinePlaylistException(
      'Could not find playlist data on that Spotify page.',
    );
  }

  final Map<String, dynamic> data;
  try {
    data = jsonDecode(jsonText) as Map<String, dynamic>;
  } on FormatException catch (e) {
    throw OnlinePlaylistException('Failed to parse playlist data.', e);
  }

  // Navigate to the track list: props.pageProps.state.data.entity.trackList
  final props = data['props'] as Map<String, dynamic>?;
  final pageProps = props?['pageProps'] as Map<String, dynamic>?;
  final state = pageProps?['state'] as Map<String, dynamic>?;
  final stateData = state?['data'] as Map<String, dynamic>?;
  final entity = stateData?['entity'] as Map<String, dynamic>?;
  final trackList = entity?['trackList'] as List<dynamic>?;

  if (trackList == null || trackList.isEmpty) {
    throw const OnlinePlaylistException(
      'No tracks found on that Spotify playlist. It may be private or empty.',
    );
  }

  final playlistTitle = (entity?['title'] as String?)
      ?? (entity?['name'] as String?)
      ?? 'Spotify playlist';

  // Spotify embed __NEXT_DATA__ may carry a cover image URL.
  final String? playlistThumbnail =
      (entity?['imageUrl'] as String?) ??
      (entity?['coverUrl'] as String?) ??
      (entity?['thumbnail'] as String?);

  final tracks = <SpotifyTrack>[];
  final seen = <String>{};

  for (final trackData in trackList) {
    if (trackData is! Map<String, dynamic>) continue;

    final title = (trackData['title'] as String?)?.trim() ?? '';
    final subtitle = (trackData['subtitle'] as String?)?.trim() ?? '';
    final durationMs = trackData['duration'] as int?;

    if (title.isEmpty) continue;

    // subtitle contains comma-separated artist names
    final artist = subtitle.isNotEmpty ? subtitle : 'Unknown Artist';

    final key = '$artist - $title'.toLowerCase();
    if (seen.contains(key)) continue;
    seen.add(key);

    tracks.add(SpotifyTrack(
      title: title,
      artist: artist,
      durationMs: durationMs,
    ));
  }

  if (tracks.isEmpty) {
    throw const OnlinePlaylistException(
      'No tracks found on that Spotify playlist. It may be private or empty.',
    );
  }

  return ImportedPlaylist(
    title: playlistTitle,
    tracks: tracks,
    thumbnailUrl: playlistThumbnail,
  );
}

/// A parsed playlist import result.
class ImportedPlaylist {
  const ImportedPlaylist({
    required this.title,
    required this.tracks,
    this.thumbnailUrl,
  });

  final String title;
  final List<SpotifyTrack> tracks;

  /// Playlist cover image URL from Spotify's `__NEXT_DATA__` (best effort).
  final String? thumbnailUrl;
}
