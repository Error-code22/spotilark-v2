/// Riverpod wiring for cover art fetching and backfill.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../presentation/widgets/cover_color.dart';
import 'art_cache.dart';
import 'cover_art_eligibility.dart';
import 'cover_art_miss_store.dart';
import 'cover_art_service.dart';
import 'library_providers.dart';

/// Shared HTTP client for catalog lookups and cover image downloads.
final coverArtHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// The cover art fetching service.
final coverArtServiceProvider = Provider<CoverArtService>((ref) {
  return CoverArtService(client: ref.watch(coverArtHttpClientProvider));
});

/// Persistent negative cache for "catalogs have no cover" results.
final coverArtMissStoreProvider = Provider<CoverArtMissStore>((ref) {
  return CoverArtMissStore.lazy(() async {
    final root = await getApplicationSupportDirectory();
    return Directory(root.path);
  });
});

/// Input for a single album that needs cover art.
class AlbumArtJob {
  const AlbumArtJob({
    required this.albumId,
    required this.album,
    this.artist,
    this.trackTitle,
  });

  final int albumId;
  final String album;
  final String? artist;

  /// One track title from the album, used for song-level lookups when the
  /// album leg misses or the album tag is empty.
  final String? trackTitle;
}

enum CoverArtBackfillStatus { idle, running, done }

/// Progress and outcome of the last cover-art backfill run.
class CoverArtBackfillState {
  const CoverArtBackfillState({
    this.status = CoverArtBackfillStatus.idle,
    this.total = 0,
    this.processed = 0,
    this.added = 0,
    this.notFound = 0,
    this.failed = 0,
    this.offline = false,
  });

  final CoverArtBackfillStatus status;
  final int total;
  final int processed;
  final int added;
  final int notFound;
  final int failed;

  /// The batch stopped early because requests kept failing (usually offline).
  final bool offline;

  bool get isRunning => status == CoverArtBackfillStatus.running;

  CoverArtBackfillState copyWith({
    CoverArtBackfillStatus? status,
    int? total,
    int? processed,
    int? added,
    int? notFound,
    int? failed,
    bool? offline,
  }) {
    return CoverArtBackfillState(
      status: status ?? this.status,
      total: total ?? this.total,
      processed: processed ?? this.processed,
      added: added ?? this.added,
      notFound: notFound ?? this.notFound,
      failed: failed ?? this.failed,
      offline: offline ?? this.offline,
    );
  }
}

/// Fetches missing cover art, caches it, and refreshes the UI-facing art caches.
class CoverArtBackfillController extends Notifier<CoverArtBackfillState> {
  @override
  CoverArtBackfillState build() => const CoverArtBackfillState();

  /// Consecutive failed lookups/downloads before the batch stops assuming the
  /// network is down.
  static const _offlineFailureLimit = 3;

  static const _downloadTimeout = Duration(seconds: 10);

  /// Fetches covers for all albums in [jobs] and writes them to the cache.
  ///
  /// Runs sequentially to respect catalog rate limits and skips albums that
  /// already have cached art or a fresh definitive miss. Returns the count of
  /// covers successfully fetched and cached. Never throws; a call while a
  /// batch is already running returns 0.
  Future<int> backfill(List<AlbumArtJob> jobs) async {
    if (state.isRunning || jobs.isEmpty) return 0;

    // Defensive: callers normally pre-filter, but a direct job with a shared
    // placeholder album or invalid album id must never be looked up or cached.
    final eligible = [
      for (final job in jobs)
        if (isEligibleCoverArtJob(
          albumId: job.albumId,
          album: job.album,
          artist: job.artist,
          title: job.trackTitle,
        ))
          job,
    ];
    if (eligible.isEmpty) return 0;

    final service = ref.read(coverArtServiceProvider);
    final cache = ref.read(albumArtCacheProvider);
    final missStore = ref.read(coverArtMissStoreProvider);
    final client = ref.read(coverArtHttpClientProvider);

    state = CoverArtBackfillState(
      status: CoverArtBackfillStatus.running,
      total: eligible.length,
    );

    var processed = 0;
    var added = 0;
    var notFound = 0;
    var failed = 0;
    var consecutiveFailures = 0;
    var offline = false;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final misses = <int, CoverArtMiss>{};
    try {
      misses.addAll(await missStore.read());
    } catch (_) {
      // A broken miss store only costs extra lookups.
    }

    for (final job in eligible) {
      try {
        final existing = await cache.read(job.albumId);
        if (existing != null && existing.isNotEmpty) {
          processed++;
          state = state.copyWith(processed: processed);
          continue;
        }

        final prior = misses[job.albumId];
        if (prior != null &&
            prior.isFresh(
              album: job.album,
              artist: job.artist,
              title: job.trackTitle,
              nowMs: nowMs,
            )) {
          processed++;
          state = state.copyWith(processed: processed);
          continue;
        }

        final lookup = await service.lookup(
          album: job.album,
          artist: job.artist,
          title: job.trackTitle,
        );

        var transportFailure = false;
        switch (lookup.status) {
          case CoverArtLookupStatus.found:
            final url = lookup.url;
            final downloaded = url == null
                ? null
                : await _downloadCover(client, url);
            if (downloaded == null) {
              failed++;
              transportFailure = true;
            } else {
              final wrote = await cache.write(
                job.albumId,
                downloaded.bytes,
                mimeType: downloaded.mimeType,
              );
              if (wrote) {
                added++;
                if (misses.remove(job.albumId) != null) {
                  await missStore.write(misses, nowMs: nowMs);
                }
                // Seed the in-memory cache and invalidate the async providers
                // that memoized the miss so the UI picks up the new cover.
                ref.read(artCacheProvider).put(job.albumId, downloaded.bytes);
                evictCoverColor(job.albumId);
                ref.invalidate(albumArtProvider(job.albumId));
                ref.invalidate(coverColorProvider(job.albumId));
              } else {
                failed++;
              }
            }
          case CoverArtLookupStatus.notFound:
            notFound++;
            misses[job.albumId] = CoverArtMiss(
              album: job.album,
              artist: job.artist ?? '',
              title: job.trackTitle ?? '',
              checkedAtMs: nowMs,
            );
            await missStore.write(misses, nowMs: nowMs);
          case CoverArtLookupStatus.failed:
            failed++;
            transportFailure = true;
        }

        if (transportFailure) {
          consecutiveFailures++;
          if (consecutiveFailures >= _offlineFailureLimit) {
            processed++;
            offline = true;
            break;
          }
        } else {
          consecutiveFailures = 0;
        }
      } catch (_) {
        failed++;
        consecutiveFailures++;
        if (consecutiveFailures >= _offlineFailureLimit) {
          processed++;
          offline = true;
          break;
        }
      }

      processed++;
      state = state.copyWith(
        processed: processed,
        added: added,
        notFound: notFound,
        failed: failed,
      );
    }

    state = state.copyWith(
      status: CoverArtBackfillStatus.done,
      processed: processed,
      added: added,
      notFound: notFound,
      failed: failed,
      offline: offline,
    );
    return added;
  }

  Future<({Uint8List bytes, String? mimeType})?> _downloadCover(
    http.Client client,
    String url,
  ) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasScheme) return null;
      final response = await client
          .get(uri, headers: {'User-Agent': CoverArtService.userAgent})
          .timeout(_downloadTimeout);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      final mime = response.headers['content-type'];
      if (mime != null && mime.trim().isNotEmpty) {
        final lower = mime.toLowerCase();
        // Error pages can come back with status 200; only accept image data.
        if (!lower.startsWith('image/') && !lower.contains('octet-stream')) {
          return null;
        }
      }
      return (bytes: response.bodyBytes, mimeType: mime);
    } catch (_) {
      return null;
    }
  }
}

/// Provider for the backfill controller.
final coverArtBackfillProvider =
    NotifierProvider<CoverArtBackfillController, CoverArtBackfillState>(
      CoverArtBackfillController.new,
    );
