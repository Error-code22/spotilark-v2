/// Exporting playlists to `.m3u8` so other players can read them.
///
/// Mirrors [m3u_import]: one path per line, forward slashes, no escaping.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/db/app_database.dart' show Track;

/// Builds M3U8 text from [tracks].
///
/// Each track emits `#EXTINF:<seconds>,<artist> - <title>` followed by its
/// path. Empty artist ⇒ just the title. Newlines/`\r` in artist or title are
/// collapsed to spaces (M3U has no escaping) so one entry stays one line.
/// Paths use forward slashes so a list written on Windows still opens on
/// Android and other players. A track whose [pathOf] returns empty is skipped.
String buildM3u8(List<Track> tracks, {required String Function(Track) pathOf}) {
  final buffer = StringBuffer('#EXTM3U\n');
  for (final track in tracks) {
    final path = pathOf(track);
    if (path.isEmpty) continue;

    final seconds = track.durationMs ~/ 1000;
    final artist = _oneLine(track.artist);
    final title = _oneLine(track.title);
    final label = artist.isEmpty ? title : '$artist - $title';

    buffer.writeln('#EXTINF:$seconds,$label');
    buffer.writeln(path.replaceAll('\\', '/'));
  }
  return buffer.toString();
}

String _oneLine(String value) => value.replaceAll(RegExp(r'[\r\n]+'), ' ');

/// Writes [tracks] as M3U8 to [directoryPath]/[fileName], creating the folder
/// if missing. Suffixes `.m3u8` when [fileName] lacks it. Returns the written
/// path. Desktop-only UI feature, but compiles everywhere.
///
/// [pathOf] resolves each track to a file path; defaults to joining
/// `folderPath` and `fileName` (the same convention the importer uses).
Future<String> exportM3u8ToFolder({
  required List<Track> tracks,
  required String directoryPath,
  required String fileName,
  String Function(Track)? pathOf,
}) async {
  final resolve =
      pathOf ??
      (Track track) => p.normalize(p.join(track.folderPath, track.fileName));

  final name = fileName.toLowerCase().endsWith('.m3u8')
      ? fileName
      : '$fileName.m3u8';

  final directory = Directory(directoryPath);
  if (!await directory.exists()) await directory.create(recursive: true);

  final file = File(p.join(directoryPath, name));
  await file.writeAsString(buildM3u8(tracks, pathOf: resolve));
  return file.path;
}
