/// In-memory cache for signed stream extractions.
///
/// The URLs themselves are valid for ~6 h; a cached extraction is treated as
/// stale [refreshMargin] before that so a long video never starts on a URL
/// that expires mid-playback. In-flight requests are deduplicated, which
/// matters when several screens warm the same track at once.
///
/// Optionally backed by a [StreamCacheStore] for persistence across restarts.
library;

import 'stream_models.dart';
import 'stream_cache_store.dart';

class StreamUrlCache {
  StreamUrlCache({
    this.refreshMargin = const Duration(minutes: 15),
    DateTime Function()? now,
    this.store,
  })  : _now = now ?? DateTime.now;

  /// How close to expiry a cached extraction may get before it is refreshed.
  final Duration refreshMargin;

  final DateTime Function() _now;
  final StreamCacheStore? store;
  final Map<String, MediaExtraction> _entries = <String, MediaExtraction>{};
  final Map<String, Future<MediaExtraction>> _inFlight =
      <String, Future<MediaExtraction>>{};
  bool _hydrated = false;

  /// Returns a fresh-enough extraction, or null when the cache has nothing
  /// usable. Stale entries are evicted on read.
  MediaExtraction? read(String videoId) {
    _hydrateIfNeeded();
    final cached = _entries[videoId];
    if (cached == null) return null;
    if (_isStale(cached)) {
      _entries.remove(videoId);
      return null;
    }
    return cached;
  }

  /// Cache-first extraction. Concurrent callers for the same [videoId] share
  /// one loader future even before it completes.
  Future<MediaExtraction> get(
    String videoId,
    Future<MediaExtraction> Function() load,
  ) {
    _hydrateIfNeeded();
    final cached = read(videoId);
    if (cached != null) return Future<MediaExtraction>.value(cached);

    final pending = _inFlight[videoId];
    if (pending != null) return pending;

    final future = Future<MediaExtraction>.sync(load)
        .then((extraction) {
          _entries[videoId] = extraction;
          store?.upsert(extraction);
          return extraction;
        })
        .whenComplete(() {
          _inFlight.remove(videoId);
        });

    _inFlight[videoId] = future;
    return future;
  }

  /// Drops the old entry and resolves again. Used by the proactive refresh
  /// path (and by a manual retry in the UI).
  Future<MediaExtraction> refresh(
    String videoId,
    Future<MediaExtraction> Function() load,
  ) {
    _entries.remove(videoId);
    store?.remove(videoId);
    return get(videoId, load);
  }

  void invalidate(String videoId) {
    _entries.remove(videoId);
    store?.remove(videoId);
  }

  void clear() {
    _entries.clear();
    store?.clear();
  }

  /// Number of cached extractions (test/debug only).
  int get length => _entries.length;

  void _hydrateIfNeeded() {
    if (_hydrated) return;
    final storeRef = store;
    if (storeRef == null || !storeRef.isLoaded) return;
    _hydrated = true;

    final now = _now();
    for (final entry in storeRef.entries) {
      if (entry.extraction.expiresAt.isAfter(now) &&
          !_isStale(entry.extraction)) {
        _entries[entry.videoId] = entry.extraction;
      }
    }
  }

  bool _isStale(MediaExtraction extraction) {
    final remaining = extraction.expiresAt.difference(_now());
    return remaining <= refreshMargin;
  }
}
