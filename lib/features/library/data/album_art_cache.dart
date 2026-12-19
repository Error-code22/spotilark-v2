/// Where the desktop scanner stores extracted cover art.
///
/// The bytes live in the app's support directory (app data), never next to
/// the music: Spotilark does not write into the user's library folders.
/// One file per album id, so the album list needs a single read per row and
/// the cache can be wiped without touching the library.
library;

import 'dart:io';
import 'dart:typed_data';

/// App-data cache of album covers, keyed by album id.
class AlbumArtCache {
  AlbumArtCache(this.directory, {this.maxBytes = defaultMaxBytes})
    : _resolve = null;

  /// Resolves the cache folder on first use.
  ///
  /// The app-data directory comes from `path_provider`, which is async —
  /// the scanner is built synchronously by a Riverpod provider, so the
  /// folder is resolved when the first cover is written or read.
  AlbumArtCache.lazy(
    Future<Directory> Function() resolve, {
    this.maxBytes = defaultMaxBytes,
  }) : directory = null,
       _resolve = resolve;

  /// The default size budget: 256 MiB of covers per library.
  ///
  /// The cache has to stop somewhere — every full scan can add a cover for
  /// a new album, and nothing else ever shrinks the folder. 256 MiB is
  /// enough for thousands of covers while staying small next to the music.
  static const defaultMaxBytes = 256 * 1024 * 1024;

  /// How many bytes may be written before the next prune.
  ///
  /// Checking the whole folder on every write would stat thousands of files
  /// during a scan, so a prune only runs once this much new art has landed.
  static const _pruneAfterBytes = 8 * 1024 * 1024;

  /// The cache folder (`<app data>/album_art`), when it is already known.
  final Directory? directory;

  /// The folder's size budget, in bytes. Pruning evicts the oldest covers
  /// beyond it.
  final int maxBytes;

  final Future<Directory> Function()? _resolve;

  /// Bytes written since the last prune, to avoid scanning on every write.
  int _bytesSincePrune = 0;

  static const _folderName = 'album_art';

  /// The cache folder name inside the app-data root.
  static String folderNameIn(String appDataRoot) =>
      '$appDataRoot${Platform.pathSeparator}$_folderName';

  /// The cache folder, resolved on demand.
  Future<Directory> folder() async {
    final known = directory;
    if (known != null) return known;
    return await _resolve!();
  }

  /// Writes [bytes] as the cover of [albumId], replacing an older one.
  ///
  /// The extension follows the MIME type so the common case is a real
  /// `.jpg`/`.png` on disk. Returns true when the bytes were persisted.
  Future<bool> write(int albumId, Uint8List bytes, {String? mimeType}) async {
    if (bytes.isEmpty) return false;
    try {
      final dir = await folder();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final target = _fileFor(dir, albumId, mimeType: mimeType);
      for (final old in await _filesFor(dir, albumId)) {
        if (old.path != target.path) {
          await old.delete();
        }
      }
      await target.writeAsBytes(bytes);
      _bytesSincePrune += bytes.length;
      if (_bytesSincePrune > _pruneAfterBytes) {
        await prune();
      }
      return true;
    } catch (_) {
      // Cover art is a nicety — a failed write must not fail the scan.
      return false;
    }
  }

  /// Reads the cover of [albumId], or null when there is none.
  Future<Uint8List?> read(int albumId) async {
    try {
      final dir = await folder();
      for (final file in await _filesFor(dir, albumId)) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }
    } catch (_) {
      // A missing or unreadable cache file is a miss, not an error.
    }
    return null;
  }

  /// Removes every cached cover (used when the library is rebuilt).
  Future<void> clear() async {
    try {
      final dir = await folder();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Best effort.
    }
    // The folder is gone, so nothing written before counts towards a prune.
    _bytesSincePrune = 0;
  }

  /// Evicts the oldest covers until the folder fits [maxBytes].
  ///
  /// Covers are least-recently-written first: a rescan refreshes an album's
  /// mtime, so the art of albums that are still in the library is kept.
  /// Never throws — a failed prune must not fail a scan.
  Future<void> prune() async {
    try {
      final dir = await folder();
      if (!await dir.exists()) {
        _bytesSincePrune = 0;
        return;
      }
      final files = await dir
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      // The scan below replaces the counter, even if it finds nothing to do.
      _bytesSincePrune = 0;

      final entries = <_CacheFile>[];
      var total = 0;
      for (final file in files) {
        final stat = await file.stat();
        total += stat.size;
        entries.add(_CacheFile(file, stat.size, stat.modified));
      }
      if (total <= maxBytes) return;

      entries.sort((a, b) {
        final byAge = a.modified.compareTo(b.modified);
        if (byAge != 0) return byAge;
        return a.file.path.compareTo(b.file.path);
      });
      for (final entry in entries) {
        if (total <= maxBytes) break;
        try {
          await entry.file.delete();
          total -= entry.size;
        } catch (_) {
          // A file that vanished under us costs nothing to skip.
        }
      }
    } catch (_) {
      // Cover art is a nicety — pruning must never break a scan.
    }
  }

  File _fileFor(Directory dir, int albumId, {String? mimeType}) {
    return File(
      '${dir.path}${Platform.pathSeparator}$albumId.${_extension(mimeType)}',
    );
  }

  Future<List<File>> _filesFor(Directory dir, int albumId) async {
    try {
      if (!await dir.exists()) return const [];
      final prefix = '$albumId.';
      final files = await dir
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .where((file) {
            final name = file.uri.pathSegments.isEmpty
                ? ''
                : file.uri.pathSegments.last;
            return name.startsWith(prefix);
          })
          .toList();
      files.sort((a, b) => a.path.compareTo(b.path));
      return files;
    } catch (_) {
      return const [];
    }
  }

  static String _extension(String? mimeType) {
    final type = mimeType?.toLowerCase() ?? '';
    if (type.contains('png')) return 'png';
    if (type.contains('gif')) return 'gif';
    if (type.contains('webp')) return 'webp';
    if (type.contains('bmp')) return 'bmp';
    return 'jpg';
  }
}

/// One cached file, with the metadata [AlbumArtCache.prune] sorts on.
class _CacheFile {
  const _CacheFile(this.file, this.size, this.modified);

  final File file;
  final int size;
  final DateTime modified;
}
