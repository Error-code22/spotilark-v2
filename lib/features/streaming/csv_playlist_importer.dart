/// CSV / JSON playlist importer for desktop and mobile.
///
/// The intended source is an Exportify export (Spotify → Exportify.app →
/// "Export" as CSV or JSON), including the Liked Songs playlist. Users pick a
/// file, the app parses track names + artists, and matches each one to YouTube
/// via [matchSpotifyTracksToYouTubeWithSearch].
///
/// No OAuth, no API keys, no network calls to Spotify — purely local file
/// parsing. Exportify column names (`Track Name`, `Artist Name(s)`,
/// `Duration (ms)`, `Track URI`) and Spotify's own JSON export keys
/// (`track_name`, `artist_name`, `duration_ms`) are both supported.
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

/// Parses a CSV file exported from Spotify/Exportify (or similar).
Future<ImportedPlaylist> importCsvPlaylist(File file) async {
  final content = file.readAsStringSync();
  return _parseCsvContent(content, titleFromPath(file.path));
}

/// Parses CSV content from a string (for asset bundles or testing).
Future<ImportedPlaylist> importCsvFromString(String content, String title) {
  return Future.value(_parseCsvContent(content, title));
}

/// Parses a JSON file exported from Spotify/Exportify.
Future<ImportedPlaylist> importJsonPlaylist(File file) async {
  final content = file.readAsStringSync();
  return _parseJsonContent(content, titleFromPath(file.path));
}

/// Parses JSON content from a string (for testing).
ImportedPlaylist importJsonFromString(String content, String title) {
  return _parseJsonContent(content, title);
}

/// Detects whether [path] looks like a CSV file.
bool isCsvFile(String path) => path.toLowerCase().endsWith('.csv');

/// Detects whether [path] looks like a JSON file.
bool isJsonFile(String path) => path.toLowerCase().endsWith('.json');

/// Detects whether [path] is a playlist file we can import.
bool isPlaylistFile(String path) => isCsvFile(path) || isJsonFile(path);

/// Playlist title from a file path: `Daily Mix Funk.csv` → `Daily Mix Funk`.
String titleFromPath(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final stem = name.replaceFirst(RegExp(r'\.(csv|json)$', caseSensitive: false), '');
  final title = stem.trim();
  return title.isEmpty ? 'Imported playlist' : title;
}

// ── CSV ──────────────────────────────────────────────────────────────────

const _trackHeaders = <String>[
  'track name',
  'song name',
  'track_name',
  'song_name',
  'title',
  'name',
  'track',
  'song',
];

const _artistHeaders = <String>[
  'artist name(s)',
  'artist name',
  'artist(s)',
  'artist_names',
  'artist_name',
  'artists',
  'artist',
];

const _uriHeaders = <String>['track uri', 'track_uri', 'uri', 'track url'];

ImportedPlaylist _parseCsvContent(String content, String defaultTitle) {
  final rows = _parseCsvRows(content);
  final title = _cleanTitle(defaultTitle);
  if (rows.isEmpty) {
    return ImportedPlaylist(title: title, tracks: const []);
  }

  final header = [for (final cell in rows.first) _normalizeHeader(cell)];
  var trackCol = _findColumn(header, _trackHeaders);
  var artistCol = _findColumn(header, _artistHeaders);
  final durationCol = _findColumn(header, const [
    'duration (ms)',
    'duration_ms',
    'duration ms',
    'duration',
  ]);
  final uriCol = _findColumn(header, _uriHeaders);

  // No recognizable header row: assume the common "track, artist" layout.
  final hasHeader = trackCol != -1;
  if (!hasHeader) {
    trackCol = 0;
    artistCol = 1;
  } else if (artistCol == -1) {
    // Exportify always has an artist column; tolerate exports without one.
    artistCol = -1;
  }

  final tracks = <SpotifyTrack>[];
  final seen = <String>{};
  for (var i = hasHeader ? 1 : 0; i < rows.length; i++) {
    final row = rows[i];
    if (row.isEmpty) continue;

    if (uriCol != -1 && uriCol < row.length) {
      final uri = row[uriCol].trim();
      // Local files and podcast episodes cannot be matched to YouTube music.
      if (uri.startsWith('spotify:local:') || uri.startsWith('spotify:episode:')) {
        continue;
      }
    }

    if (trackCol >= row.length) continue;
    final trackTitle = _cleanCell(row[trackCol]);
    if (trackTitle.isEmpty) continue;
    final artist = artistCol >= 0 && artistCol < row.length
        ? _cleanCell(row[artistCol])
        : '';

    // A repeated header row in a concatenated export.
    if (_normalizeHeader(trackTitle) == 'track name') continue;

    final key = '$artist\u0000$trackTitle'.toLowerCase();
    if (!seen.add(key)) continue;

    int? durationMs;
    if (durationCol != -1 && durationCol < row.length) {
      durationMs = _parseDurationMs(row[durationCol]);
    }

    tracks.add(
      SpotifyTrack(title: trackTitle, artist: artist, durationMs: durationMs),
    );
  }

  return ImportedPlaylist(title: title, tracks: tracks);
}

/// Splits CSV text into rows, honouring quoted fields (including commas,
/// escaped `""`, and embedded newlines). Accepts LF, CRLF and CR line ends.
List<List<String>> _parseCsvRows(String content) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var i = 0;

  void endField() {
    row.add(field.toString());
    field.clear();
  }

  void endRow() {
    endField();
    // Drop a trailing blank line; keep rows that have real content.
    if (row.length == 1 && row.first.trim().isEmpty) {
      row = <String>[];
      return;
    }
    rows.add(row);
    row = <String>[];
  }

  while (i < content.length) {
    final ch = content[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < content.length && content[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        quoted = false;
        i++;
        continue;
      }
      field.write(ch);
      i++;
      continue;
    }

    switch (ch) {
      case '"':
        quoted = true;
        i++;
      case ',':
        endField();
        i++;
      case '\r':
        endRow();
        i += (i + 1 < content.length && content[i + 1] == '\n') ? 2 : 1;
      case '\n':
        endRow();
        i++;
      default:
        field.write(ch);
        i++;
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

String _normalizeHeader(String value) =>
    value.replaceFirst('\uFEFF', '').trim().toLowerCase();

String _cleanCell(String value) =>
    value.replaceFirst('\uFEFF', '').trim();

int _findColumn(List<String> header, List<String> preferred) {
  for (final name in preferred) {
    final index = header.indexOf(name);
    if (index != -1) return index;
  }
  return -1;
}

int? _parseDurationMs(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  final parsed = int.tryParse(value);
  if (parsed == null || parsed <= 0) return null;
  return parsed;
}

// ── JSON ─────────────────────────────────────────────────────────────────

ImportedPlaylist _parseJsonContent(String content, String defaultTitle) {
  final title = _cleanTitle(defaultTitle);
  dynamic decoded;
  try {
    decoded = jsonDecode(content);
  } catch (_) {
    return ImportedPlaylist(title: title, tracks: const []);
  }

  List<dynamic> rows;
  if (decoded is List) {
    rows = decoded;
  } else if (decoded is Map) {
    final candidate = decoded['tracks'] ?? decoded['items'] ?? decoded['songs'];
    rows = candidate is List ? candidate : const [];
  } else {
    rows = const [];
  }

  final tracks = <SpotifyTrack>[];
  final seen = <String>{};
  for (final raw in rows) {
    if (raw is! Map) continue;

    final uri = _findStringField(raw, const ['track_uri', 'uri', 'trackUri']);
    if (uri != null &&
        (uri.startsWith('spotify:local:') || uri.startsWith('spotify:episode:'))) {
      continue;
    }

    final trackTitle = _findStringField(raw, const [
      'track_name',
      'trackName',
      'name',
      'title',
      'song',
      'track',
    ]);
    if (trackTitle == null || trackTitle.trim().isEmpty) continue;
    final artist = _artistFromJson(raw);

    final key = '$artist\u0000$trackTitle'.toLowerCase();
    if (!seen.add(key)) continue;

    tracks.add(
      SpotifyTrack(
        title: trackTitle.trim(),
        artist: artist,
        durationMs: _jsonDurationMs(raw),
      ),
    );
  }

  return ImportedPlaylist(title: title, tracks: tracks);
}

String _artistFromJson(Map raw) {
  final direct = _findStringField(raw, const [
    'artist_name',
    'artistName',
    'artist',
    'artists',
  ]);
  if (direct != null && direct.trim().isNotEmpty) return direct.trim();

  // Spotify's own JSON nests artists as [{name: ...}, ...].
  final artists = raw['artists'];
  if (artists is List) {
    final names = [
      for (final artist in artists)
        if (artist is Map && artist['name'] is String) artist['name'] as String,
    ]..removeWhere((name) => name.trim().isEmpty);
    if (names.isNotEmpty) return names.join(', ');
  }
  return '';
}

int? _jsonDurationMs(Map raw) {
  final value = raw['duration_ms'] ?? raw['durationMs'] ?? raw['duration'];
  if (value is num) {
    final ms = value.toInt();
    return ms > 0 ? ms : null;
  }
  if (value is String) return _parseDurationMs(value);
  return null;
}

String? _findStringField(Map map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) return value;
  }
  return null;
}

String _cleanTitle(String title) {
  final value = title.trim();
  return value.isEmpty ? 'Imported playlist' : value;
}
