/// Shared scan-result models for every platform scanner.
///
/// Android fills them from MediaStore (`MediaStoreChannel`), desktop fills
/// them from the filesystem (`FileSystemLibraryScanner`). Keeping ONE model
/// means the repository, the drift mapping and the UI never branch on the
/// platform — only the scanner behind [LibraryScanner] does.
library;

import 'dart:typed_data';

/// One audio row as reported by a [LibraryScanner].
///
/// Nullable everywhere except [id], because metadata is frequently
/// incomplete for odd files (a missing album, an unreadable duration). The
/// repository falls back to the file name so a row is never blank.
class ScannedTrack {
  const ScannedTrack({
    required this.id,
    this.title,
    this.artist,
    this.album,
    this.albumId,
    this.durationMs,
    this.trackNumber,
    this.year,
    this.sizeBytes,
    this.dateAddedSec,
    this.dateModifiedSec,
    this.mimeType,
    this.bitrate,
    this.folderPath,
    this.fileName,
    this.isHidden,
    this.artwork,
    this.artworkMimeType,
  });

  /// Stable identity of the row.
  ///
  /// Android: the MediaStore `_ID`. Desktop: a path-derived id
  /// ([pathTrackId]) — the same file keeps the same id across rescans and
  /// restarts, which is what favourites, play counts and resume points need.
  final int id;

  final String? title;
  final String? artist;
  final String? album;

  /// Join key for album art. Android: the MediaStore album id. Desktop: an
  /// album-key hash, so every track of one album shares one cover.
  final int? albumId;

  final int? durationMs;
  final int? trackNumber;
  final int? year;
  final int? sizeBytes;
  final int? dateAddedSec;
  final int? dateModifiedSec;
  final String? mimeType;
  final int? bitrate;

  /// Folder the file lives in (no trailing separator) and its base name.
  /// Together they rebuild the absolute path on desktop.
  final String? folderPath;
  final String? fileName;

  /// Scanner-side hidden flag (dot-folders, `.nomedia`).
  final bool? isHidden;

  /// Embedded cover art, when the scanner could read it.
  ///
  /// Android leaves this null: MediaStore serves art by album id through
  /// the platform channel. Desktop fills it from the file's tags and writes
  /// it into the app-data art cache.
  final Uint8List? artwork;
  final String? artworkMimeType;

  /// Platform channels deliver `Map<Object?, Object?>` — cast every field
  /// explicitly rather than trusting the shape.
  factory ScannedTrack.fromPlatform(Map<Object?, Object?> m) {
    return ScannedTrack(
      id: m['id'] as int,
      title: m['title'] as String?,
      artist: m['artist'] as String?,
      album: m['album'] as String?,
      albumId: m['albumId'] as int?,
      durationMs: m['durationMs'] as int?,
      trackNumber: m['trackNumber'] as int?,
      year: m['year'] as int?,
      sizeBytes: m['sizeBytes'] as int?,
      dateAddedSec: m['dateAddedSec'] as int?,
      dateModifiedSec: m['dateModifiedSec'] as int?,
      mimeType: m['mimeType'] as String?,
      bitrate: m['bitrate'] as int?,
      folderPath: m['folderPath'] as String?,
      fileName: m['fileName'] as String?,
      isHidden: m['isHidden'] as bool?,
    );
  }
}

/// One video row as reported by a [LibraryScanner].
class ScannedVideo {
  const ScannedVideo({
    required this.id,
    this.title,
    this.durationMs,
    this.sizeBytes,
    this.dateAddedSec,
    this.dateModifiedSec,
    this.mimeType,
    this.folderPath,
    this.fileName,
    this.isHidden,
  });

  final int id;
  final String? title;
  final int? durationMs;
  final int? sizeBytes;
  final int? dateAddedSec;
  final int? dateModifiedSec;
  final String? mimeType;
  final String? folderPath;
  final String? fileName;
  final bool? isHidden;

  factory ScannedVideo.fromPlatform(Map<Object?, Object?> m) {
    return ScannedVideo(
      id: m['id'] as int,
      title: m['title'] as String?,
      durationMs: m['durationMs'] as int?,
      sizeBytes: m['sizeBytes'] as int?,
      dateAddedSec: m['dateAddedSec'] as int?,
      dateModifiedSec: m['dateModifiedSec'] as int?,
      mimeType: m['mimeType'] as String?,
      folderPath: m['folderPath'] as String?,
      fileName: m['fileName'] as String?,
      isHidden: m['isHidden'] as bool?,
    );
  }
}
