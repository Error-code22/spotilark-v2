/// Riverpod wiring for cover art fetching and backfill.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'cover_art_service.dart';
import 'library_providers.dart';

/// The cover art fetching service.
final coverArtServiceProvider = Provider<CoverArtService>((ref) {
  return CoverArtService();
});

/// Input for a single album that needs cover art.
class AlbumArtJob {
  const AlbumArtJob({
    required this.albumId,
    required this.album,
    this.artist,
  });

  final int albumId;
  final String album;
  final String? artist;
}

/// Notifier that fetches missing cover art and writes it to the cache.
class CoverArtBackfillController extends Notifier<void> {
  @override
  void build() {
    // No state — this is an action holder.
  }

  /// Fetches covers for all albums in [jobs] and writes them to the cache.
  ///
  /// Runs sequentially to respect rate limits. Returns the count of covers
  /// successfully fetched and cached.
  Future<int> backfill(List<AlbumArtJob> jobs) async {
    final service = ref.read(coverArtServiceProvider);
    final cache = ref.read(albumArtCacheProvider);
    var written = 0;

    for (final job in jobs) {
      // Skip if already cached
      final existing = await cache.read(job.albumId);
      if (existing != null) continue;

      final url = await service.fetchCoverUrl(job.album, job.artist);
      if (url == null) continue;

      try {
        final response = await http.Client().get(
          Uri.parse(url),
          headers: {'User-Agent': CoverArtService.userAgent},
        ).timeout(const Duration(seconds: 10));

        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final mimeType = response.headers['content-type'];
          await cache.write(job.albumId, response.bodyBytes, mimeType: mimeType);
          written++;
        }
      } catch (_) {
        // Individual failures don't stop the batch.
      }
    }

    return written;
  }
}

/// Provider for the backfill controller.
final coverArtBackfillProvider =
    NotifierProvider<CoverArtBackfillController, void>(CoverArtBackfillController.new);