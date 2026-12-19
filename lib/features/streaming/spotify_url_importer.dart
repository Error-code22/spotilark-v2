/// Spotify playlist import via direct URL scraping (all platforms).
///
/// Fetches the public Spotify embed playlist page HTML and parses the
/// `__NEXT_DATA__` JSON to extract the playlist title, cover, and track names,
/// artists, and durations. No OAuth, no API keys — purely public page scraping.
/// Each track is then matched to YouTube via
/// [matchSpotifyTracksToYouTubeWithSearch].
///
/// Spotify's DRM-protected streams are not extracted: this module only reads
/// playlist metadata so playback can happen on YouTube.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'online_playlist.dart';
import 'spotify_playlist.dart';

/// Platform-agnostic backend for Spotify playlist metadata import.
abstract interface class SpotifyPlaylistImporter {
  Future<ImportedPlaylist> importPlaylist(String url);
}

/// Fetches a Spotify playlist's public embed page and extracts its metadata.
class EmbedSpotifyPlaylistImporter implements SpotifyPlaylistImporter {
  EmbedSpotifyPlaylistImporter({
    Future<String> Function(Uri uri)? fetchHtml,
    this.timeout = const Duration(seconds: 15),
  }) : _fetchHtml = fetchHtml ?? _defaultFetchHtml;

  final Future<String> Function(Uri uri) _fetchHtml;
  final Duration timeout;

  static Future<String> _defaultFetchHtml(Uri uri) async {
    final response = await http
        .get(
          uri,
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
                'AppleWebKit/537.36 (KHTML, like Gecko) '
                'Chrome/120.0.0.0 Safari/537.36',
            'Accept': 'text/html,application/xhtml+xml',
            'Accept-Language': 'en-US,en;q=0.9',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw OnlinePlaylistException(
        'Spotify returned status ${response.statusCode}. Try again later.',
      );
    }
    return response.body;
  }

  @override
  Future<ImportedPlaylist> importPlaylist(String url) async {
    final playlistId = spotifyPlaylistIdFromUrl(url);
    if (playlistId == null) {
      throw const OnlinePlaylistException(
        'That does not look like a Spotify playlist link.',
      );
    }

    final pageUrl = Uri.parse(
      'https://open.spotify.com/embed/playlist/$playlistId',
    );
    final String html;
    try {
      html = await _fetchHtml(pageUrl).timeout(timeout);
    } on TimeoutException catch (error) {
      throw OnlinePlaylistException(
        'Spotify timed out while importing that playlist.',
        error,
      );
    } on OnlinePlaylistException {
      rethrow;
    } catch (error) {
      throw OnlinePlaylistException(
        'Could not reach Spotify. Check your connection and try again.',
        error,
      );
    }

    return parseSpotifyPlaylistEmbedHtml(html);
  }
}

/// Extracts the `__NEXT_DATA__` JSON from a Spotify embed page HTML.
String? _extractNextDataJson(String html) {
  final match = RegExp(
    r'<script[^>]*\bid="__NEXT_DATA__"[^>]*>([\s\S]*?)</script>',
    caseSensitive: false,
  ).firstMatch(html);
  return match?.group(1)?.trim();
}

/// Parses the embed page HTML into playlist metadata.
///
/// Throws [OnlinePlaylistException] when the page has no usable playlist data.
ImportedPlaylist parseSpotifyPlaylistEmbedHtml(String html) {
  final jsonText = _extractNextDataJson(html);
  if (jsonText == null || jsonText.isEmpty) {
    throw const OnlinePlaylistException(
      'Could not find playlist data on that Spotify page.',
    );
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(jsonText);
  } on FormatException catch (error) {
    throw OnlinePlaylistException('Failed to parse playlist data.', error);
  }
  if (decoded is! Map) {
    throw const OnlinePlaylistException('Failed to parse playlist data.');
  }

  final data = Map<String, dynamic>.from(decoded);
  // props.pageProps.state.data.entity holds the embed playlist payload.
  final pageProps = _asMap(_asMap(data['props'])?['pageProps']);
  final state = _asMap(pageProps?['state']);
  final stateData = _asMap(state?['data']);
  final entity = _asMap(stateData?['entity']);
  final rawTrackList = entity?['trackList'];

  if (entity == null || rawTrackList is! List || rawTrackList.isEmpty) {
    throw const OnlinePlaylistException(
      'No tracks found on that Spotify playlist. It may be private or empty.',
    );
  }

  final title =
      _cleanText(entity['title']) ??
      _cleanText(entity['name']) ??
      'Spotify playlist';
  final thumbnail = _playlistThumbnail(entity);

  final tracks = <SpotifyTrack>[];
  final seen = <String>{};

  for (final raw in rawTrackList) {
    if (raw is! Map) continue;
    final trackData = Map<String, dynamic>.from(raw);

    final trackTitle = _cleanText(trackData['title']) ?? '';
    if (trackTitle.isEmpty) continue;

    // subtitle holds comma-separated artist names (sometimes separated by
    // non-breaking spaces), e.g. "Artist,\u00a0Featured Artist".
    final subtitle = _cleanText(trackData['subtitle']) ?? '';
    final artist = subtitle.isNotEmpty ? subtitle : 'Unknown Artist';
    final durationMs = _asInt(trackData['duration']);

    final key = '$artist - $trackTitle'.toLowerCase();
    if (!seen.add(key)) continue;

    tracks.add(
      SpotifyTrack(
        title: trackTitle,
        artist: artist,
        durationMs: durationMs > 0 ? durationMs : null,
      ),
    );
  }

  if (tracks.isEmpty) {
    throw const OnlinePlaylistException(
      'No tracks found on that Spotify playlist. It may be private or empty.',
    );
  }

  return ImportedPlaylist(
    title: title,
    tracks: tracks,
    thumbnailUrl: thumbnail,
  );
}

/// Fetches a Spotify embed playlist page and extracts its metadata.
///
/// Throws [OnlinePlaylistException] on any failure.
Future<ImportedPlaylist> importSpotifyPlaylistFromUrl(String url) {
  return EmbedSpotifyPlaylistImporter().importPlaylist(url);
}

/// Extracts the Spotify playlist ID from a URL or bare ID.
///
/// Kept for callers that used the older helper name; behavior matches
/// [spotifyPlaylistIdFromUrl].
String? spotifyPlaylistIdFromUrlV2(String input) =>
    spotifyPlaylistIdFromUrl(input);

String? _playlistThumbnail(Map<String, dynamic> entity) {
  for (final key in const ['imageUrl', 'coverUrl', 'thumbnail']) {
    final value = entity[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  final coverArt = _asMap(entity['coverArt']);
  final sources = coverArt?['sources'];
  if (sources is List) {
    for (final raw in sources) {
      if (raw is! Map) continue;
      final url = raw['url'];
      if (url is String && url.trim().isNotEmpty) return url.trim();
    }
  }
  return null;
}

Map<String, dynamic>? _asMap(Object? value) {
  if (value is! Map) return null;
  return Map<String, dynamic>.from(value);
}

String? _cleanText(Object? value) {
  if (value == null) return null;
  final normalized = value
      .toString()
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return normalized.isEmpty ? null : normalized;
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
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
