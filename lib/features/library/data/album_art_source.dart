/// Where cover art comes from.
///
/// Android serves it from MediaStore; desktop reads the app-data cache the
/// filesystem scanner filled while it walked the folders. Both sources treat
/// a missing cover as a normal miss — they never throw, because a cover is a
/// nicety and must not take a screen down.
library;

import 'dart:typed_data';

import 'album_art_cache.dart';
import 'media_store_channel.dart';

/// Where cover art comes from.
abstract interface class AlbumArtSource {
  /// The cover bytes of [albumId], or null when there is none.
  Future<Uint8List?> albumArt(int albumId);

  /// The thumbnail bytes of [videoId], or null when there is none.
  Future<Uint8List?> videoThumb(int videoId);
}

/// Android: MediaStore.
class MediaStoreAlbumArtSource implements AlbumArtSource {
  MediaStoreAlbumArtSource(this._channel);

  final MediaStoreChannel _channel;

  @override
  Future<Uint8List?> albumArt(int albumId) async {
    // Invalid ids (0 / negative) are shared by untagged recordings; asking
    // MediaStore for their albumart can return an unrelated image.
    if (albumId <= 0) return null;
    try {
      return await _channel.getAlbumArt(albumId);
    } catch (_) {
      // A dead platform channel is a miss, not a crash.
      return null;
    }
  }

  @override
  Future<Uint8List?> videoThumb(int videoId) async {
    try {
      return await _channel.getVideoThumb(videoId);
    } catch (_) {
      return null;
    }
  }
}

/// Tries sources in order and returns the first non-empty image bytes.
///
/// Android uses this so catalog covers written to the app-data cache still
/// show up for albums MediaStore has no embedded art for.
class FallbackAlbumArtSource implements AlbumArtSource {
  const FallbackAlbumArtSource(this._sources);

  final List<AlbumArtSource> _sources;

  @override
  Future<Uint8List?> albumArt(int albumId) async {
    for (final source in _sources) {
      try {
        final bytes = await source.albumArt(albumId);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (_) {
        // Try the next source.
      }
    }
    return null;
  }

  @override
  Future<Uint8List?> videoThumb(int videoId) async {
    for (final source in _sources) {
      try {
        final bytes = await source.videoThumb(videoId);
        if (bytes != null && bytes.isNotEmpty) return bytes;
      } catch (_) {
        // Try the next source.
      }
    }
    return null;
  }
}

/// Resolves a video row id to an absolute file path on disk.
typedef VideoPathResolver = Future<String?> Function(int videoId);

/// Extracts thumbnail image bytes for the video at [path], or null.
typedef VideoThumbExtractor = Future<Uint8List?> Function(String path);

/// Desktop: the app-data cover cache written by the filesystem scanner.
///
/// Video thumbnails on desktop are extracted on demand (Windows shell
/// thumbnail handler) and persisted to a separate [videoCache], so the grid
/// only pays for a frame grab once per video. Android uses MediaStore.
class CachedAlbumArtSource implements AlbumArtSource {
  CachedAlbumArtSource(
    this._cache, {
    this.videoCache,
    this.videoPath,
    this.videoThumbExtractor,
  });

  final AlbumArtCache _cache;
  final AlbumArtCache? videoCache;
  final VideoPathResolver? videoPath;
  final VideoThumbExtractor? videoThumbExtractor;

  @override
  Future<Uint8List?> albumArt(int albumId) async {
    if (albumId <= 0) return null;
    try {
      return await _cache.read(albumId);
    } catch (_) {
      // An unreadable cache file is a miss, not a crash.
      return null;
    }
  }

  @override
  Future<Uint8List?> videoThumb(int videoId) async {
    final cache = videoCache;
    if (cache != null) {
      try {
        final cached = await cache.read(videoId);
        if (cached != null) return cached;
      } catch (_) {
        // Fall through to extraction.
      }
    }
    final extractor = videoThumbExtractor;
    final resolvePath = videoPath;
    if (extractor == null || resolvePath == null) return null;
    try {
      final path = await resolvePath(videoId);
      if (path == null || path.isEmpty) return null;
      final bytes = await extractor(path);
      if (bytes == null || bytes.isEmpty) return null;
      if (cache != null) {
        await cache.write(videoId, bytes, mimeType: 'image/png');
      }
      return bytes;
    } catch (_) {
      // A missing codec or unreadable file is a miss, not a crash.
      return null;
    }
  }
}
