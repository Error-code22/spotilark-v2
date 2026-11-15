/// The only surface [StreamResolver] needs from a platform backend.
library;

import 'stream_models.dart';

abstract interface class MediaExtractor {
  /// Extracts metadata and every playable rendition for [videoId].
  ///
  /// Implementations must never return a URL they did not just obtain from
  /// the source; the resolver owns caching and expiry.
  Future<MediaExtraction> extract(String videoId);
}
