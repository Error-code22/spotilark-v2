/// Importing playlists written by other players (`.m3u` / `.m3u8`).
///
/// Two jobs, both pure where it matters:
///  1. parse the file format (no I/O beyond reading the text),
///  2. map its entries onto tracks the library already knows.
///
/// Nothing here downloads or searches: a path that is not in the library is
/// counted as missing and left out. That is the honest result — the playlist
/// file names files, it does not carry audio.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/db/app_database.dart' show PlaylistEntryDraft, Track;

/// One path listed in a playlist file.
class M3uEntry {
  const M3uEntry({required this.location, this.title, this.duration});

  /// The raw location: an absolute/relative file path or a URL.
  final String location;

  /// `#EXTINF` title, when the file carries one. Advisory only.
  final String? title;

  /// `#EXTINF` duration, when the file carries one.
  final Duration? duration;
}

/// A parsed playlist file.
class M3uPlaylist {
  const M3uPlaylist({this.name, required this.entries});

  /// From `#PLAYLIST:`, else null; the caller falls back to the file name.
  final String? name;
  final List<M3uEntry> entries;
}

/// What a playlist file turned into once matched against the library.
class M3uImportResult {
  const M3uImportResult({
    required this.name,
    required this.entries,
    required this.missing,
    required this.total,
  });

  final String name;

  /// Ready-to-save entries, in file order, deduplicated by source.
  final List<PlaylistEntryDraft> entries;

  /// Entries that named something the library does not have.
  final int missing;

  /// Entries in the file (including duplicates and missing paths).
  final int total;
}

const _playlistExtensions = ['.m3u', '.m3u8'];

final _extInf = RegExp(r'^#EXTINF:\s*(-?\d+(?:\.\d+)?)\s*,(.*)$');
final _playlistName = RegExp(r'^#PLAYLIST:\s*(.+)$', caseSensitive: false);

/// Parses playlist text.
///
/// Tolerates everything real players emit: a BOM, CRLF, blank lines, comments,
/// quoted paths, `file://` URLs, and `#EXTINF` blocks without a following
/// path. A bare list of paths (no `#EXTM3U` header) parses too.
M3uPlaylist parseM3u(String text, {String? fallbackName}) {
  var body = text;
  if (body.startsWith('\uFEFF')) body = body.substring(1);

  String? name;
  String? pendingTitle;
  Duration? pendingDuration;
  final entries = <M3uEntry>[];

  for (final rawLine in body.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#')) {
      final info = _extInf.firstMatch(line);
      if (info != null) {
        pendingDuration = _seconds(info.group(1)!);
        final title = info.group(2)!.trim();
        pendingTitle = title.isEmpty ? null : title;
        continue;
      }
      final named = _playlistName.firstMatch(line);
      if (named != null) name = named.group(1)!.trim();
      continue;
    }

    final location = _location(line);
    if (location == null) continue;
    entries.add(
      M3uEntry(
        location: location,
        title: pendingTitle,
        duration: pendingDuration,
      ),
    );
    pendingTitle = null;
    pendingDuration = null;
  }

  return M3uPlaylist(
    name: (name == null || name.isEmpty) ? fallbackName : name,
    entries: entries,
  );
}

/// Reads a playlist file as text, falling back to Latin-1 for legacy `.m3u`
/// files that are not valid UTF-8.
Future<String> readPlaylistText(File file) async {
  final bytes = await file.readAsBytes();
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Matches the file's entries against [tracks].
///
/// Local paths are resolved against [playlistDirectory] (M3U locations are
/// often relative), then compared as full paths. When that fails — a playlist
/// copied from another machine, or a moved folder — a file name that
/// identifies exactly one library track counts as a match. YouTube links
/// become online entries, so a mixed playlist survives a round trip.
M3uImportResult resolveM3u({
  required M3uPlaylist playlist,
  required String playlistDirectory,
  required List<Track> tracks,
}) {
  final byPath = <String, int>{};
  final byFileName = <String, List<int>>{};
  for (final track in tracks) {
    if (track.isVideo) continue;
    final full = p.normalize(p.join(track.folderPath, track.fileName));
    byPath.putIfAbsent(_pathKey(full), () => track.id);
    final fileName = track.fileName.toLowerCase();
    if (fileName.isNotEmpty) {
      byFileName.putIfAbsent(fileName, () => []).add(track.id);
    }
  }

  final seen = <String>{};
  final drafts = <PlaylistEntryDraft>[];
  var missing = 0;

  for (final entry in playlist.entries) {
    final videoId = _youTubeId(entry.location);
    if (videoId != null) {
      final draft = PlaylistEntryDraft.online(
        videoId: videoId,
        title: entry.title ?? '',
        durationMs: entry.duration?.inMilliseconds ?? 0,
      );
      if (seen.add(draft.sourceKey)) drafts.add(draft);
      continue;
    }

    final id = _matchTrack(
      entry.location,
      byPath: byPath,
      byFileName: byFileName,
      playlistDirectory: playlistDirectory,
    );
    if (id == null) {
      missing++;
      continue;
    }
    final draft = PlaylistEntryDraft.local(id);
    if (seen.add(draft.sourceKey)) drafts.add(draft);
  }

  return M3uImportResult(
    name: _playlistNameFor(playlist),
    entries: drafts,
    missing: missing,
    total: playlist.entries.length,
  );
}

/// A playlist file found on disk, already parsed.
///
/// Public so the UI seam can be replaced in tests: widget tests must not touch
/// the real filesystem (real I/O never completes under fakeAsync).
class DiscoveredPlaylist {
  const DiscoveredPlaylist({required this.file, required this.playlist});

  final File file;
  final M3uPlaylist playlist;
}

/// Finds and parses playlist files under [roots].
Future<List<DiscoveredPlaylist>> discoverPlaylists(List<String> roots) async {
  final files = await findPlaylistFiles(roots);
  final found = <DiscoveredPlaylist>[];
  for (final file in files) {
    try {
      final text = await readPlaylistText(file);
      found.add(
        DiscoveredPlaylist(
          file: file,
          playlist: parseM3u(
            text,
            fallbackName: p.basenameWithoutExtension(file.path),
          ),
        ),
      );
    } catch (_) {
      // A file that cannot be read is not a playlist; keep scanning.
    }
  }
  return found;
}

/// Finds `.m3u` / `.m3u8` files under [roots].
///
/// Bounded on purpose: four folder levels, hidden folders skipped, at most
/// [limit] files. A playlist folder is normally shallow, and a scan must not
/// turn into a disk crawl.
Future<List<File>> findPlaylistFiles(
  Iterable<String> roots, {
  int maxDepth = 4,
  int limit = 100,
}) async {
  final found = <File>[];
  final visited = <String>{};

  for (final root in roots) {
    final directory = Directory(root);
    if (!await directory.exists()) continue;
    final pending = <MapEntry<Directory, int>>[MapEntry(directory, 0)];

    while (pending.isNotEmpty && found.length < limit) {
      final current = pending.removeLast();
      if (current.value > maxDepth) continue;

      List<FileSystemEntity> entities;
      try {
        entities = await current.key.list(followLinks: false).toList();
      } catch (_) {
        // Unreadable folder: skip it, keep the rest of the scan.
        continue;
      }

      for (final entity in entities) {
        final name = p.basename(entity.path);
        if (entity is Directory) {
          if (name.startsWith('.') || name.toLowerCase() == 'node_modules') {
            continue;
          }
          if (visited.add(_pathKey(entity.path))) {
            pending.add(MapEntry(entity, current.value + 1));
          }
        } else if (entity is File && _isPlaylistName(name)) {
          found.add(entity);
          if (found.length >= limit) break;
        }
      }
    }
    if (found.length >= limit) break;
  }

  found.sort(
    (a, b) => p
        .basename(a.path)
        .toLowerCase()
        .compareTo(p.basename(b.path).toLowerCase()),
  );
  return found;
}

String? _location(String line) {
  var value = line;
  if (value.length >= 2 &&
      ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.isEmpty) return null;

  final uri = Uri.tryParse(value);
  if (uri != null && uri.scheme.toLowerCase() == 'file') {
    try {
      return uri.toFilePath();
    } on UnsupportedError {
      return null;
    }
  }
  return value;
}

Duration? _seconds(String raw) {
  final seconds = double.tryParse(raw);
  if (seconds == null || seconds < 0) return null;
  return Duration(milliseconds: (seconds * 1000).round());
}

int? _matchTrack(
  String location, {
  required Map<String, int> byPath,
  required Map<String, List<int>> byFileName,
  required String playlistDirectory,
}) {
  final absolute = p.isAbsolute(location)
      ? location
      : p.join(playlistDirectory, location);
  final normalized = p.normalize(absolute);

  final direct = byPath[_pathKey(normalized)];
  if (direct != null) return direct;

  final candidates = byFileName[p.basename(normalized).toLowerCase()];
  if (candidates != null && candidates.length == 1) return candidates.single;
  return null;
}

String? _youTubeId(String location) {
  if (!location.startsWith('http://') && !location.startsWith('https://')) {
    return null;
  }
  final uri = Uri.tryParse(location);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  if (host != 'youtu.be' && !host.endsWith('youtube.com')) return null;

  final segments = uri.pathSegments;
  String? candidate = uri.queryParameters['v'];
  if (candidate == null && host == 'youtu.be' && segments.isNotEmpty) {
    candidate = segments.first;
  }
  if (candidate == null &&
      segments.length >= 2 &&
      (segments.first == 'shorts' || segments.first == 'embed')) {
    candidate = segments[1];
  }
  if (candidate == null || !_isVideoId(candidate)) return null;
  return candidate;
}

bool _isVideoId(String value) => RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(value);

String _playlistNameFor(M3uPlaylist playlist) {
  final declared = playlist.name?.trim();
  if (declared != null && declared.isNotEmpty) return declared;
  return 'Imported playlist';
}

bool _isPlaylistName(String name) {
  final lower = name.toLowerCase();
  return _playlistExtensions.any(lower.endsWith);
}

/// Windows paths are compared case-insensitively, like the filesystem.
String _pathKey(String path) {
  final normalized = p.normalize(path);
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}
