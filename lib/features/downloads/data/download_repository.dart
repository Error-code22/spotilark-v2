/// The on-disk half of downloads: the folder, the JSON index and the files.
///
/// The index is a small JSON file rather than a drift table on purpose. A new
/// table would mean a schema version bump and regenerated drift code for a list
/// that is tiny, rebuildable from the files, and never queried by SQL. Keeping
/// it in app data also means deleting the folder is a complete reset.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'download_models.dart';

/// Owns `<app support>/downloads`: `index.json` plus one file per track.
class DownloadRepository {
  DownloadRepository(this.directory);

  final Directory directory;

  static const indexFileName = 'index.json';

  /// Suffixes that are never playable: yt-dlp's partial file and its own
  /// bookkeeping, plus our staged temp.
  static const _nonPlayableSuffixes = ['.part', '.ytdl', '.temp', '.tmp'];

  /// yt-dlp thumbnail sidecars (`--write-thumbnail`). They share the media
  /// file's `videoId.` prefix, so they must never be mistaken for the media
  /// file itself.
  static const _imageSuffixes = ['.jpg', '.jpeg', '.png', '.webp', '.avif'];

  File get indexFile => File(p.join(directory.path, indexFileName));

  Future<void> ensureDirectory() async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
  }

  /// Reads the saved-track index.
  ///
  /// A missing, unreadable or corrupt index reads as empty — a broken index
  /// must not stop the app from opening. Entries whose file vanished are
  /// dropped so "available offline" never points at nothing.
  Future<Map<String, DownloadedTrack>> readIndex() async {
    final tracks = <String, DownloadedTrack>{};
    try {
      if (!await indexFile.exists()) return tracks;
      final decoded = jsonDecode(await indexFile.readAsString());
      if (decoded is! Map) return tracks;
      final raw = decoded['tracks'];
      if (raw is! Map) return tracks;
      for (final entry in raw.entries) {
        final key = entry.key.toString();
        final track = DownloadedTrack.tryParse(entry.value);
        if (track == null || track.videoId != key) continue;
        if (!await File(track.path).exists()) continue;
        tracks[key] = track;
      }
    } catch (_) {
      return <String, DownloadedTrack>{};
    }
    return tracks;
  }

  /// Writes the index atomically through a temp file.
  ///
  /// The previous file is deleted first because Windows refuses to rename over
  /// an existing file in some situations (the same reason the yt-dlp installer
  /// stages and deletes). A crash in that window loses the index, not the
  /// audio: the files stay and a future rescan can adopt them.
  Future<void> writeIndex(Map<String, DownloadedTrack> tracks) async {
    await ensureDirectory();
    final payload = jsonEncode({
      'version': 1,
      'tracks': {
        for (final entry in tracks.entries) entry.key: entry.value.toJson(),
      },
    });
    final temp = File('${indexFile.path}.temp');
    await temp.writeAsString(payload, flush: true);
    if (await indexFile.exists()) {
      await indexFile.delete();
    }
    await temp.rename(indexFile.path);
  }

  /// Finds the finished audio file yt-dlp wrote for [videoId].
  ///
  /// `%(ext)s` means the container is only known after the download, so the
  /// caller scans for the id prefix instead of guessing `.m4a`. Leftover
  /// smaller files from an earlier failed attempt are removed when a clearly
  /// larger one wins.
  Future<File?> findAudioFile(String videoId) async {
    if (!await directory.exists()) return null;
    final prefix = '$videoId.';
    final candidates = <File>[];
    final stale = <File>[];
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith(prefix)) continue;
      if (name == indexFileName) continue;
      if (_imageSuffixes.any(name.toLowerCase().endsWith)) {
        // Cover sidecar, not media. findArtworkFile picks it up separately.
        continue;
      }
      if (_nonPlayableSuffixes.any(name.endsWith)) {
        stale.add(entity);
        continue;
      }
      candidates.add(entity);
    }
    // A finished download makes yt-dlp's partial files dead weight; remove
    // them so nothing can mistake one for a copy.
    for (final file in stale) {
      try {
        await file.delete();
      } catch (_) {
        // A stuck partial is harmless; it is never treated as playable.
      }
    }
    if (candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.first;

    candidates.sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
    final winner = candidates.first;
    for (final extra in candidates.skip(1)) {
      try {
        await extra.delete();
      } catch (_) {
        // A stuck leftover is harmless; the index points at the winner.
      }
    }
    return winner;
  }

  /// Finds the cover sidecar yt-dlp wrote for [videoId], if any.
  ///
  /// `--write-thumbnail` names the image `<id>.<ext>` (occasionally with a
  /// language tag before the extension), so the match is prefix + image
  /// suffix rather than one exact name. Returns the largest match; older
  /// duplicate images are left in place (they are tiny and harmless).
  Future<File?> findArtworkFile(String videoId) async {
    if (!await directory.exists()) return null;
    final prefix = '$videoId.';
    final candidates = <File>[];
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.startsWith(prefix)) continue;
      if (!_imageSuffixes.any(name.toLowerCase().endsWith)) continue;
      candidates.add(entity);
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => b.lengthSync().compareTo(a.lengthSync()));
    return candidates.first;
  }

  /// Deletes every file that belongs to [videoId], playable or partial.
  ///
  /// Used when a download fails or is cancelled: nothing half-written may be
  /// mistaken for an offline copy later.
  Future<void> deleteFiles(String videoId) async {
    try {
      if (!await directory.exists()) return;
      final prefix = '$videoId.';
      await for (final entity in directory.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.startsWith(prefix) || name == indexFileName) continue;
        try {
          await entity.delete();
        } catch (_) {
          // Best effort: the Windows file may still be held by the process
          // that is exiting. Callers never treat leftovers as playable.
        }
      }
    } catch (_) {
      // Same rule as the art cache: housekeeping never breaks the feature.
    }
  }

  /// Deletes one saved track's file and its cover sidecar. Missing files are
  /// not an error.
  Future<void> deleteFile(DownloadedTrack track) async {
    try {
      final file = File(track.path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // The caller drops the index entry regardless: a file we cannot delete
      // is no longer claimed as an offline copy.
    }
    final art = track.artworkPath;
    if (art == null || art.isEmpty) return;
    try {
      final file = File(art);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Same rule: housekeeping never breaks the feature.
    }
  }
}
