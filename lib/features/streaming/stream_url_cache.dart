/// In-memory cache for signed stream extractions.
///
/// The URLs themselves are valid for ~6 h; a cached extraction is treated as
/// stale [refreshMargin] before that so a long video never starts on a URL
/// that expires mid-playback. In-flight requests are deduplicated, which
/// matters when several screens warm the same track at once.
library;

import 'stream_models.dart';

class StreamUrlCache {
  StreamUrlCache({
    this.refreshMargin = const Duration(minutes: 15),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// How close to expiry a cached extraction may get before it is refreshed.
  final Duration refreshMargin;

  final DateTime Function() _now;
  final Map<String, MediaExtraction> _entries = <String, MediaExtraction>{};
  final Map<String, Future<MediaExtraction>> _inFlight =
      <String, Future<MediaExtraction>>{};

  /// Returns a fresh-enough extraction, or null when the cache has nothing
  /// usable. Stale entries are evicted on read.
  MediaExtraction? read(String videoId) {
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
    final cached = read(videoId);
    if (cached != null) return Future<MediaExtraction>.value(cached);

    final pending = _inFlight[videoId];
    if (pending != null) return pending;

    final future = Future<MediaExtraction>.sync(load)
        .then((extraction) {
          _entries[videoId] = extraction;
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
    return get(videoId, load);
  }

  void invalidate(String videoId) {
    _entries.remove(videoId);
  }

  void clear() {
    _entries.clear();
  }

  /// Number of cached extractions (test/debug only).
  int get length => _entries.length;

  bool _isStale(MediaExtraction extraction) {
    final remaining = extraction.expiresAt.difference(_now());
    return remaining <= refreshMargin;
  }
}
