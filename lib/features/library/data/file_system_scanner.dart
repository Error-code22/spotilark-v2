/// Pure-Dart filesystem scanner for desktop (Windows/Linux).
///
/// Walks every [ScanRoot] recursively and returns one row per media file.
/// Nothing here touches a platform channel: ids are derived from the path,
/// tags come from an injected metadata reader, and cover art lands in the
/// [AlbumArtCache].
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'album_art_cache.dart';
import 'audio_metadata.dart';
import 'library_ids.dart';
import 'library_scan_models.dart';
import 'library_scanner.dart';

/// Extensions treated as audio. `.m4a` is audio — `.mp4` is video.
const _audioExtensions = {
  'mp3',
  'm4a',
  'aac',
  'flac',
  'ogg',
  'oga',
  'opus',
  'wav',
  'wave',
  'wma',
  'aiff',
  'aif',
  'mka',
};

/// Extensions treated as video.
const _videoExtensions = {
  'mp4',
  'mkv',
  'webm',
  'mov',
  'avi',
  'wmv',
  'flv',
  'm4v',
  'mpg',
  'mpeg',
  'ts',
  'm2ts',
  '3gp',
  '3g2',
};

/// Cover image file names looked for next to the tracks, in preference order.
///
/// Most local libraries never embed art and instead ship one image per album
/// folder, under one of these conventional names.
const _sidecarCoverNames = [
  'cover.jpg',
  'folder.jpg',
  'front.jpg',
  'album.jpg',
  'cover.png',
  'folder.png',
  'cover.webp',
  'folder.webp',
];

/// Largest sidecar cover read into memory (8 MiB).
///
/// The whole file is handed to the cache, so an accidentally huge image
/// (a scan, a poster) is skipped instead of being loaded.
const _maxSidecarCoverBytes = 8 * 1024 * 1024;

/// Walks one or more folders and returns the media rows.
class FileSystemLibraryScanner implements LibraryScanner {
  FileSystemLibraryScanner({
    required this.roots,
    this.artCache,
    Future<AudioMetadata?> Function(String path)? metadataReader,
  }) : _metadataReader = metadataReader ?? readMetadataFromFile;

  /// Folders to walk.
  final List<ScanRoot> roots;

  /// Optional cover-art cache. When given, embedded artwork is written here
  /// once per album.
  final AlbumArtCache? artCache;

  final Future<AudioMetadata?> Function(String path) _metadataReader;

  /// Whether a [fileName] is an audio file by extension.
  bool isSupportedAudioExtension(String fileName) => _audioExtensions.contains(
    p.extension(fileName).substring(1).toLowerCase(),
  );

  /// Whether a [fileName] is a video file by extension.
  bool isSupportedVideoExtension(String fileName) => _videoExtensions.contains(
    p.extension(fileName).substring(1).toLowerCase(),
  );

  @override
  Future<bool> hasAudioPermission() async => true;

  @override
  Future<bool> requestAudioPermission() async => true;

  @override
  Future<bool> hasVideoPermission() async => true;

  @override
  Future<bool> requestVideoPermission() async => true;

  @override
  Future<List<ScannedTrack>> scanAudio() async {
    final rows = <ScannedTrack>[];
    final visited = <String>{};
    final artWritten = <int>{}; // album ids already written to the cache
    for (final root in roots) {
      try {
        final collected = <_MediaFile>[];
        final nomediaDirs = <String>{};
        await _collectAudio(
          root.path,
          root,
          visited,
          collected,
          nomediaDirs,
          depth: 0,
        );
        for (final item in collected) {
          try {
            final row = await _buildTrack(
              item.file,
              root,
              isHidden: nomediaDirs.contains(p.dirname(item.file.path)),
            );
            if (row == null) continue;
            rows.add(row);
            if (row.albumId != null) {
              final cache = artCache;
              if (cache != null) {
                final albumId = row.albumId!;
                if (!artWritten.contains(albumId)) {
                  artWritten.add(albumId);
                  final already = await cache.read(albumId);
                  if (already == null) {
                    final meta = await _metadataReader(item.file.path);
                    final art = meta?.artwork;
                    if (art != null && art.isNotEmpty) {
                      await cache.write(
                        albumId,
                        art,
                        mimeType: meta?.artworkMimeType,
                      );
                    } else {
                      // No embedded cover: many libraries only ship a
                      // `folder.jpg` next to the tracks, so use that before
                      // giving up on this album.
                      final folderPath = row.folderPath;
                      final sidecar = folderPath == null
                          ? null
                          : await _readFolderCover(folderPath);
                      if (sidecar != null) {
                        await cache.write(
                          albumId,
                          sidecar.bytes,
                          mimeType: sidecar.mimeType,
                        );
                      }
                    }
                  }
                }
              }
            }
          } catch (_) {
            // One bad file never loses the library.
          }
        }
      } catch (_) {
        // A bad root must never fail the whole scan.
      }
    }
    rows.sort((a, b) => _trackPathKey(a).compareTo(_trackPathKey(b)));
    return rows;
  }

  @override
  Future<List<ScannedVideo>> scanVideo() async {
    final rows = <ScannedVideo>[];
    final visited = <String>{};
    for (final root in roots) {
      try {
        final collected = <_MediaFile>[];
        final nomediaDirs = <String>{};
        await _collectVideo(
          root.path,
          root,
          visited,
          collected,
          nomediaDirs,
          depth: 0,
        );
        for (final item in collected) {
          try {
            final row = await _buildVideo(
              item.file,
              root,
              isHidden: nomediaDirs.contains(p.dirname(item.file.path)),
            );
            if (row == null) continue;
            rows.add(row);
          } catch (_) {
            // One bad file never loses the library.
          }
        }
      } catch (_) {
        // A bad root must never fail the whole scan.
      }
    }
    rows.sort((a, b) => _videoPathKey(a).compareTo(_videoPathKey(b)));
    return rows;
  }

  Future<void> _collectAudio(
    String dir,
    ScanRoot root,
    Set<String> visited,
    List<_MediaFile> collected,
    Set<String> nomediaDirs, {
    required int depth,
  }) async {
    if (depth > 24) return;
    Directory directory;
    try {
      directory = Directory(dir);
      if (!await directory.exists()) return;
    } catch (_) {
      return;
    }
    String canonical;
    try {
      canonical = directory.uri.path;
      if (!visited.add(canonical)) return;
    } catch (_) {
      return;
    }

    List<FileSystemEntity> entries;
    try {
      entries = await directory.list().toList();
    } catch (_) {
      return;
    }

    bool thisDirHasNomedia = false;
    for (final entry in entries) {
      try {
        final base = p.basename(entry.path);
        if (base == '.nomedia') {
          thisDirHasNomedia = true;
          continue;
        }
        if (base.startsWith('.')) continue;
        if (entry is Directory) {
          final dirName = p.basename(entry.path);
          if (dirName.startsWith('.')) continue;
          await _collectAudio(
            entry.path,
            root,
            visited,
            collected,
            nomediaDirs,
            depth: depth + 1,
          );
        } else if (entry is File) {
          if (isSupportedAudioExtension(base)) {
            collected.add(_MediaFile(entry, dir));
          }
        }
      } catch (_) {
        continue;
      }
    }

    if (thisDirHasNomedia) nomediaDirs.add(dir);
  }

  Future<void> _collectVideo(
    String dir,
    ScanRoot root,
    Set<String> visited,
    List<_MediaFile> collected,
    Set<String> nomediaDirs, {
    required int depth,
  }) async {
    if (depth > 24) return;
    Directory directory;
    try {
      directory = Directory(dir);
      if (!await directory.exists()) return;
    } catch (_) {
      return;
    }
    String canonical;
    try {
      canonical = directory.uri.path;
      if (!visited.add(canonical)) return;
    } catch (_) {
      return;
    }

    List<FileSystemEntity> entries;
    try {
      entries = await directory.list().toList();
    } catch (_) {
      return;
    }

    bool thisDirHasNomedia = false;
    for (final entry in entries) {
      try {
        final base = p.basename(entry.path);
        if (base == '.nomedia') {
          thisDirHasNomedia = true;
          continue;
        }
        if (base.startsWith('.')) continue;
        if (entry is Directory) {
          final dirName = p.basename(entry.path);
          if (dirName.startsWith('.')) continue;
          await _collectVideo(
            entry.path,
            root,
            visited,
            collected,
            nomediaDirs,
            depth: depth + 1,
          );
        } else if (entry is File) {
          if (isSupportedVideoExtension(base)) {
            collected.add(_MediaFile(entry, dir));
          }
        }
      } catch (_) {
        continue;
      }
    }

    if (thisDirHasNomedia) nomediaDirs.add(dir);
  }

  Future<ScannedTrack?> _buildTrack(
    File file,
    ScanRoot root, {
    required bool isHidden,
  }) async {
    final absolute = p.normalize(file.path);
    final folderPath = p.dirname(absolute);
    final fileName = p.basename(absolute);

    if (fileName.startsWith('.')) return null;

    int sizeBytes;
    int dateModifiedSec;
    try {
      final stat = await file.stat();
      sizeBytes = stat.size;
      dateModifiedSec = (stat.modified.millisecondsSinceEpoch / 1000).round();
    } catch (_) {
      return null;
    }

    AudioMetadata? metadata;
    try {
      metadata = await _metadataReader(absolute);
    } catch (_) {
      metadata = null;
    }

    final title = (metadata?.title?.trim() ?? '').isNotEmpty
        ? metadata!.title!
        : _titleFromFileName(fileName);
    final artist = metadata?.artist;
    final album = metadata?.album;
    final albumArtist = metadata?.albumArtist;

    final albumId = albumKeyId(
      albumArtist ?? '',
      album ?? p.basename(folderPath),
    );

    return ScannedTrack(
      id: pathTrackId(absolute),
      title: title,
      artist: artist,
      album: album,
      albumId: albumId,
      durationMs: metadata?.durationMs,
      trackNumber: metadata?.trackNumber,
      year: metadata?.year,
      sizeBytes: sizeBytes,
      dateAddedSec: dateModifiedSec,
      dateModifiedSec: dateModifiedSec,
      mimeType: metadata?.mimeType,
      bitrate: metadata?.bitrate,
      folderPath: folderPath,
      fileName: fileName,
      isHidden: isHidden,
      artwork: null,
      artworkMimeType: null,
    );
  }

  Future<ScannedVideo?> _buildVideo(
    File file,
    ScanRoot root, {
    required bool isHidden,
  }) async {
    final absolute = p.normalize(file.path);
    final folderPath = p.dirname(absolute);
    final fileName = p.basename(absolute);

    if (fileName.startsWith('.')) return null;

    int sizeBytes;
    int dateModifiedSec;
    try {
      final stat = await file.stat();
      sizeBytes = stat.size;
      dateModifiedSec = (stat.modified.millisecondsSinceEpoch / 1000).round();
    } catch (_) {
      return null;
    }

    return ScannedVideo(
      id: pathTrackId(absolute),
      title: _titleFromFileName(fileName),
      durationMs: null,
      sizeBytes: sizeBytes,
      dateAddedSec: dateModifiedSec,
      dateModifiedSec: dateModifiedSec,
      mimeType: null,
      folderPath: folderPath,
      fileName: fileName,
      isHidden: isHidden,
    );
  }

  String _titleFromFileName(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    return base.isNotEmpty ? base : fileName;
  }

  String _trackPathKey(ScannedTrack row) =>
      '${row.folderPath ?? ''}${p.separator}${row.fileName ?? ''}';

  String _videoPathKey(ScannedVideo row) =>
      '${row.folderPath ?? ''}${p.separator}${row.fileName ?? ''}';
}

/// One media file with the directory it was found in.
class _MediaFile {
  _MediaFile(this.file, this.dir);
  final File file;
  final String dir;
}

/// Reads a `cover.jpg`-style image sitting in [folderPath], if any.
///
/// The directory is listed once and the names are matched case-insensitively:
/// Windows and most NAS shares hand back whatever case was used on disk
/// (`Cover.JPG`), while the candidates are written in lowercase. Any IO error
/// is a miss — artwork is never a reason to fail a scan.
Future<({Uint8List bytes, String mimeType})?> _readFolderCover(
  String folderPath,
) async {
  final Map<String, File> byName;
  try {
    byName = {
      for (final entry in await Directory(folderPath).list().toList())
        if (entry is File) p.basename(entry.path).toLowerCase(): entry,
    };
  } catch (_) {
    return null;
  }

  for (final name in _sidecarCoverNames) {
    final file = byName[name];
    if (file == null) continue;
    final mimeType = _coverMimeType(name);
    if (mimeType == null) continue;
    try {
      // Check the size first: reading a pathological file would otherwise
      // pull it all into memory before the cap could reject it.
      final length = await file.length();
      if (length <= 0 || length > _maxSidecarCoverBytes) continue;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) continue;
      return (bytes: bytes, mimeType: mimeType);
    } catch (_) {
      // One unreadable image must not hide the next candidate.
      continue;
    }
  }
  return null;
}

/// MIME type of a cover image from its file extension.
String? _coverMimeType(String fileName) {
  return switch (p.extension(fileName).toLowerCase()) {
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.png' => 'image/png',
    '.webp' => 'image/webp',
    _ => null,
  };
}
