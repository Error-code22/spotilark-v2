/// Search result pre-fetch (warming) for faster first-play.
///
/// Warms the stream cache for the first online search result when the user's
/// preference allows it. Respects platform defaults (off on Android) and the
/// persisted setting. Never shows UI, never touches playback.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/app_database.dart';
import '../../core/db/app_settings_store.dart';
import '../../core/db/database_provider.dart';
import '../downloads/data/download_models.dart';
import '../downloads/data/download_providers.dart';
import 'stream_models.dart';
import 'stream_resolver.dart';
import 'streaming_providers.dart';

/// AppSettingsStore key for the pre-fetch toggle.
const String _prefetchSearchResultKey =
    'settings.streaming.prefetchSearchResult';

/// Effective value of the toggle for [db]: a stored value always wins, and the
/// fallback is ON for desktop / OFF for Android (metadata requests cost data).
Future<bool> _enabledFor(AppDatabase db) async {
  final stored = await AppSettingsStore(db).get(_prefetchSearchResultKey);
  if (stored != null) return stored == '1';
  return !Platform.isAndroid;
}

/// Persists the toggle. Callers should invalidate
/// [prefetchSearchResultProvider] afterwards.
Future<void> setPrefetchSearchResultEnabled(
  WidgetRef ref,
  bool enabled,
) async {
  await AppSettingsStore(
    ref.read(databaseProvider),
  ).set(_prefetchSearchResultKey, enabled ? '1' : '0');
}

/// Riverpod view of the toggle, for the Settings switch.
final prefetchSearchResultProvider = FutureProvider<bool>((ref) {
  return _enabledFor(ref.watch(databaseProvider));
});

/// Key for tracking the last warmed video id (in-memory, per session).
String? _lastWarmedVideoId;

/// Warms the stream cache for [videoId] when pre-fetching is enabled.
///
/// All providers are read synchronously before the first await, so this is
/// safe to call from a search callback even if the screen is disposed while
/// the extraction runs. Errors are swallowed: pre-fetch is an optimisation,
/// never a user-visible action.
Future<void> warmSearchResult(
  String videoId,
  StreamResolver resolver,
  DownloadState downloads,
  AppDatabase db,
) async {
  final normalized = normalizeVideoId(videoId);
  if (normalized.isEmpty) return;
  if (_lastWarmedVideoId == normalized) return;

  final enabled = await _enabledFor(db);
  if (!enabled) return;

  // A saved audio file plays offline; warming would only waste a request.
  final downloaded = downloads.trackFor(normalized);
  if (downloaded != null && !downloaded.isVideo) return;

  try {
    await resolver.resolveAudio(normalized, quality: AudioQuality.balanced128);
    _lastWarmedVideoId = normalized;
  } catch (_) {
    // Silent: the tap path resolves again and can report its own error.
  }
}

/// Warms the video stream cache for [videoId] when pre-fetching is enabled.
/// Resolves both video and audio streams so the video player can start faster.
///
/// Fire-and-forget; errors are swallowed. Only runs when audio pre-fetch is
/// enabled (same setting) and the track isn't already downloaded as video.
Future<void> warmVideoSearchResult(
  String videoId,
  StreamResolver resolver,
  DownloadState downloads,
  AppDatabase db, {
  VideoQuality quality = VideoQuality.p720,
}) async {
  final normalized = normalizeVideoId(videoId);
  if (normalized.isEmpty) return;

  final enabled = await _enabledFor(db);
  if (!enabled) return;

  // A saved video file plays offline; warming would only waste a request.
  final downloaded = downloads.trackFor(normalized);
  if (downloaded != null && downloaded.isVideo) return;

  try {
    // Resolve video (which also fetches audio for DASH renditions) to warm
    // the full extraction cache used by the video player.
    await resolver.resolveVideo(normalized, quality: quality);
  } catch (_) {
    // Silent: the tap path resolves again and can report its own error.
  }
}

/// Convenience wrapper that captures the providers for the caller.
///
/// Fire-and-forget: the caller never awaits the extraction.
void warmSearchResultInBackground(WidgetRef ref, String videoId) {
  final resolver = ref.read(streamResolverProvider);
  final downloads = ref.read(activeDownloadStateProvider);
  final db = ref.read(databaseProvider);
  // ignore: discarded_futures
  warmSearchResult(videoId, resolver, downloads, db);
}

/// Convenience wrapper for video pre-fetch.
void warmVideoSearchResultInBackground(WidgetRef ref, String videoId) {
  final resolver = ref.read(streamResolverProvider);
  final downloads = ref.read(activeDownloadStateProvider);
  final db = ref.read(databaseProvider);
  // ignore: discarded_futures
  warmVideoSearchResult(videoId, resolver, downloads, db);
}

/// Resets the in-memory "last warmed" guard. For tests only.
void resetLastWarmedVideoId() {
  _lastWarmedVideoId = null;
}
