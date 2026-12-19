import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'album_art_source.dart';
import 'library_providers.dart';

/// In-memory cache of album art / video thumbnails (M4).
///
/// Memoizes the FUTURE, not just the bytes: repeated rows with the same
/// albumId share one lookup, and misses (null) are cached too so a library
/// of art-less tracks doesn't hammer the source on every rebuild.
/// Deliberately simple insertion-order eviction — art is small (thumbnails
/// are a few KB) and the cap only exists to bound a very long scroll
/// session.
class ArtCache {
  ArtCache(this._source, {this.maxEntries = 300});

  /// Where the bytes come from: MediaStore on Android, the app-data cover
  /// cache on desktop.
  final AlbumArtSource _source;

  final int maxEntries;

  final LinkedHashMap<int, Future<Uint8List?>> _album = LinkedHashMap();
  final LinkedHashMap<int, Future<Uint8List?>> _video = LinkedHashMap();

  Future<Uint8List?> albumArt(int albumId) {
    // MediaStore uses 0 (and bogus negative ids) for untagged audio such as
    // voice recordings; those ids are not real albums and must not be shared
    // as a cache key or resolved as artwork.
    if (albumId <= 0) return Future.value(null);
    return _memo(_album, albumId, () => _source.albumArt(albumId));
  }

  Future<Uint8List?> videoThumb(int videoId) =>
      _memo(_video, videoId, () => _source.videoThumb(videoId));

  /// Drops the memoized album lookup so the next [albumArt] re-reads the
  /// source. Call after the backing cover bytes change.
  void evict(int albumId) {
    _album.remove(albumId);
  }

  /// Seeds the memo with bytes that were just persisted, replacing a cached
  /// miss, so the next [albumArt] returns them immediately.
  void put(int albumId, Uint8List bytes) {
    _album.remove(albumId);
    _album[albumId] = Future<Uint8List?>.value(bytes);
    if (_album.length > maxEntries) {
      _album.remove(_album.keys.first);
    }
  }

  Future<Uint8List?> _memo(
    LinkedHashMap<int, Future<Uint8List?>> cache,
    int key,
    Future<Uint8List?> Function() load,
  ) {
    return cache.putIfAbsent(key, () {
      final future = load();
      // Drop the entry when the cap is exceeded (oldest first). The already
      // awaited value stays in any widget that displayed it.
      if (cache.length > maxEntries) {
        cache.remove(cache.keys.first);
      }
      return future;
    });
  }
}

/// App-lifetime cache (non-autoDispose: eviction is the cap's job, not the
/// widget tree's).
final artCacheProvider = Provider<ArtCache>((ref) {
  return ArtCache(ref.watch(albumArtSourceProvider));
});

/// Album cover bytes for [albumId]; null = no art (cached miss).
final albumArtProvider = FutureProvider.autoDispose.family<Uint8List?, int>((
  ref,
  albumId,
) {
  return ref.watch(artCacheProvider).albumArt(albumId);
});

/// Thumbnail bytes for a video id; null = no thumb (cached miss).
final videoThumbProvider = FutureProvider.autoDispose.family<Uint8List?, int>((
  ref,
  videoId,
) {
  return ref.watch(artCacheProvider).videoThumb(videoId);
});
