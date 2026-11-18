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
  AlbumArtCache(this.directory) : _resolve = null;

  /// Resolves the cache folder on first use.
  ///
  /// The app-data directory comes from `path_provider`, which is async —
  /// the scanner is built synchronously by a Riverpod provider, so the
  /// folder is resolved when the first cover is written or read.
  AlbumArtCache.lazy(Future<Directory> Function() resolve)
    : directory = null,
      _resolve = resolve;

  /// The cache folder (`<app data>/album_art`), when it is already known.
  final Directory? directory;

  final Future<Directory> Function()? _resolve;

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
  /// `.jpg`/`.png` on disk.
  Future<void> write(int albumId, Uint8List bytes, {String? mimeType}) async {
    if (bytes.isEmpty) return;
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
    } catch (_) {
      // Cover art is a nicety — a failed write must not fail the scan.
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
