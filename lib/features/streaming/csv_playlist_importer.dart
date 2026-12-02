/// CSV / JSON playlist importer for mobile (and desktop as fallback).
///
/// Users export their Spotify playlist as CSV or JSON from the Spotify app
/// (or any export tool), then pick the file here. The app parses track names
/// + artists and matches them to YouTube via [matchSpotifyTracksToYouTube].
///
/// No OAuth, no API keys, no network calls to Spotify — purely local file
/// parsing. This works on any platform that can open a file picker.
library;

import 'dart:convert';
import 'dart:io';

import 'spotify_playlist.dart';

/// Result of parsing a playlist file.
class ImportedPlaylist {
  const ImportedPlaylist({
    required this.title,
    required this.tracks,
  });

  final String title;
  final List<SpotifyTrack> tracks;
}

/// Parses a CSV file exported from Spotify (or similar).
///
/// Expected header row: `Track Name,Artist Name,Album Name,Duration (ms)`
/// or similar. Only the first two columns (track, artist) are required.
///
/// Other common column orders are tolerated: the parser looks for columns
/// whose names contain "track"/"song"/"name" and "artist".
Future<ImportedPlaylist> importCsvPlaylist(File file) async {
  final content = await file.readAsString();
  return _parseCsvContent(content, file.path.split('/').last);
}

/// Parses CSV content from a string (for asset bundles or testing).
Future<ImportedPlaylist> importCsvFromString(String content, String title) {
  return Future.value(_parseCsvContent(content, title));
}

/// Parses a JSON file exported from Spotify export tools.
///
/// Expected format: an array of objects with `track_name` / `name` and
/// `artist_name` / `artist` fields. Other key names containing "track"/"song"
/// and "artist" are tolerated.
Future<ImportedPlaylist> importJsonPlaylist(File file) async {
  final content = await file.readAsString();
  return _parseJsonContent(content, file.path.split('/').last);
}

/// Detects whether [path] looks like a CSV file.
bool isCsvFile(String path) => path.toLowerCase().endsWith('.csv');

/// Detects whether [path] looks like a JSON file.
bool isJsonFile(String path) => path.toLowerCase().endsWith('.json');

/// Detects whether [path] is a playlist file we can import.
bool isPlaylistFile(String path) => isCsvFile(path) || isJsonFile(path);

// ── Parsing ──────────────────────────────────────────────────────────────

ImportedPlaylist _parseCsvContent(String content, String defaultTitle) {
  final lines = content.split('\n');
  if (lines.isEmpty) {
    return ImportedPlaylist(title: 'Imported playlist', tracks: const []);
  }

  // Parse header to find track and artist column indices.
  final header = lines.first.split(',').map((c) => c.trim().toLowerCase()).toList();
  int trackCol = _findColumnIndex(header, ['track', 'song', 'name', 'title']);
  int artistCol = _findColumnIndex(header, ['artist']);

  // If no header row detected (all rows look like data), assume col 0 = track, col 1 = artist.
  if (trackCol == -1 || artistCol == -1) {
    trackCol = 0;
    artistCol = 1;
  }

  final tracks = <SpotifyTrack>[];
  final seen = <String>{};

  for (int i = (trackCol == -1 || artistCol == -1 ? 0 : 1); i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;

    final cols = line.split(',');
    if (cols.length <= trackCol || cols.length <= artistCol) continue;

    final title = cols[trackCol].trim().replaceAll('"', '');
    final artist = cols[artistCol].trim().replaceAll('"', '');

    if (title.isEmpty) continue;
    final key = '$artist - $title'.toLowerCase();
    if (seen.contains(key)) continue;
    seen.add(key);

    tracks.add(SpotifyTrack(title: title, artist: artist));
  }

  return ImportedPlaylist(
    title: defaultTitle.replaceAll('.csv', ''),
    tracks: tracks,
  );
}

ImportedPlaylist _parseJsonContent(String content, String defaultTitle) {
  final decoded = jsonDecode(content);
  if (decoded is! List) {
    return ImportedPlaylist(title: 'Imported playlist', tracks: const []);
  }

  final tracks = <SpotifyTrack>[];
  final seen = <String>{};

  for (final raw in decoded) {
    if (raw is! Map) continue;

    final title = _findStringField(raw, ['track_name', 'name', 'title', 'song']) ?? '';
    if (title.isEmpty) continue;

    final artist = _findStringField(raw, ['artist_name', 'artist', 'artists']) ?? '';
    final key = '$artist - $title'.toLowerCase();
    if (seen.contains(key)) continue;
    seen.add(key);

    tracks.add(SpotifyTrack(title: title, artist: artist));
  }

  return ImportedPlaylist(
    title: defaultTitle.replaceAll('.json', ''),
    tracks: tracks,
  );
}

int _findColumnIndex(List<String> header, List<String> keywords) {
  for (int i = 0; i < header.length; i++) {
    final col = header[i];
    if (keywords.any((k) => col.contains(k))) return i;
  }
  return -1;
}

String? _findStringField(Map map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is String && value.isNotEmpty) return value;
  }
  return null;
}
