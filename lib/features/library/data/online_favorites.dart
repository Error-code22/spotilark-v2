/// Locally saved Liked Songs whose source is YouTube (or a downloaded video).
///
/// The library's `tracks` table only holds local files, so online likes live
/// as a JSON list in `app_settings` under `library.onlineFavorites`. That
/// avoids a Drift schema bump and rides along in local backups automatically
/// (backups export/restore every app setting).
library;

import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../streaming/online_search.dart';
import '../../streaming/stream_models.dart';

const String _onlineFavoritesKey = 'library.onlineFavorites';

/// One liked online track, persisted in `app_settings`.
class OnlineFavorite {
  const OnlineFavorite({
    required this.videoId,
    required this.title,
    this.uploader = '',
    this.durationMs = 0,
    this.thumbnailUrl,
    this.favoritedAtMs = 0,
  });

  final String videoId;
  final String title;
  final String uploader;
  final int durationMs;
  final String? thumbnailUrl;

  /// Epoch milliseconds of the like, used for newest-like-first ordering
  /// alongside local `tracks.favoritedAtMs`.
  final int favoritedAtMs;

  Duration get duration => Duration(milliseconds: durationMs);

  /// Shape used by playback queues, action sheets and playlists.
  OnlineTrack toOnlineTrack() => OnlineTrack(
    videoId: videoId,
    title: title,
    uploader: uploader,
    duration: duration,
    thumbnailUrl: thumbnailUrl,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'videoId': videoId,
    'title': title,
    'uploader': uploader,
    'durationMs': durationMs,
    if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
    'favoritedAtMs': favoritedAtMs,
  };

  static OnlineFavorite? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final videoId = raw['videoId'];
    if (videoId is! String || videoId.trim().isEmpty) return null;
    final title = raw['title'];
    final uploader = raw['uploader'];
    final durationMs = raw['durationMs'];
    final thumbnailUrl = raw['thumbnailUrl'];
    final favoritedAtMs = raw['favoritedAtMs'];
    return OnlineFavorite(
      videoId: videoId,
      title: title is String ? title : '',
      uploader: uploader is String ? uploader : '',
      durationMs: durationMs is num ? durationMs.toInt() : 0,
      thumbnailUrl: thumbnailUrl is String && thumbnailUrl.isNotEmpty
          ? thumbnailUrl
          : null,
      favoritedAtMs: favoritedAtMs is num ? favoritedAtMs.toInt() : 0,
    );
  }

  OnlineFavorite withVideoId(String id) => OnlineFavorite(
    videoId: id,
    title: title,
    uploader: uploader,
    durationMs: durationMs,
    thumbnailUrl: thumbnailUrl,
    favoritedAtMs: favoritedAtMs,
  );
}

/// Builds the [OnlineTrack] behind a playing [MediaItem], or null when the
/// item is a local library track.
///
/// Online items carry `extras.source` = `youtube` (streamed) or `download`
/// (saved video), plus `youtube:<id>` as the id. A Spotify-imported playlist
/// keeps the clean Spotify title/artist in `lyricsTitle`/`lyricsArtist`; those
/// win over the noisy YouTube extraction title.
OnlineTrack? onlineTrackFromMediaItem(MediaItem item) {
  final videoId = _onlineVideoId(item);
  if (videoId == null) return null;
  final extras = item.extras ?? const <String, dynamic>{};
  final lyricsTitle = extras['lyricsTitle'];
  final lyricsArtist = extras['lyricsArtist'];
  final rawTitle = lyricsTitle is String && lyricsTitle.trim().isNotEmpty
      ? lyricsTitle.trim()
      : item.title.trim();
  final title = rawTitle.isEmpty ? videoId : rawTitle;
  final uploader = lyricsArtist is String && lyricsArtist.trim().isNotEmpty
      ? lyricsArtist.trim()
      : (item.artist ?? '').trim();
  final rawArtUrl = extras['artUrl'];
  final artUrl = rawArtUrl is String && rawArtUrl.isNotEmpty
      ? rawArtUrl
      : item.artUri?.toString();
  return OnlineTrack(
    videoId: videoId,
    title: title,
    uploader: uploader,
    duration: item.duration ?? Duration.zero,
    thumbnailUrl: artUrl,
  );
}

String? _onlineVideoId(MediaItem item) {
  final extras = item.extras ?? const <String, dynamic>{};
  final source = extras['source'];
  final rawVideoId = extras['videoId'];
  final isOnlineSource = source == 'youtube' || source == 'download';
  if (isOnlineSource && rawVideoId is String) {
    final id = normalizeVideoId(rawVideoId);
    if (id.isNotEmpty) return id;
  }
  if (item.id.startsWith('youtube:')) {
    final id = normalizeVideoId(item.id.substring('youtube:'.length));
    if (id.isNotEmpty) return id;
  }
  return null;
}

bool containsOnlineFavorite(List<OnlineFavorite> favorites, String videoId) {
  final id = normalizeVideoId(videoId);
  if (id.isEmpty) return false;
  return favorites.any((favorite) => favorite.videoId == id);
}

final onlineFavoritesProvider =
    NotifierProvider<OnlineFavoritesController, List<OnlineFavorite>>(
      OnlineFavoritesController.new,
    );

/// In-memory list + JSON persistence for liked YouTube tracks.
class OnlineFavoritesController extends Notifier<List<OnlineFavorite>> {
  // Mutations made before the initial settings read finishes; merged into the
  // stored list so a fast heart tap is never overwritten by hydration.
  final Map<String, OnlineFavorite?> _pending = <String, OnlineFavorite?>{};
  Future<void> _writeChain = Future<void>.value();
  Future<void> _ready = Future<void>.value();

  @override
  List<OnlineFavorite> build() {
    _ready = _restore();
    return const <OnlineFavorite>[];
  }

  /// Completes once the persisted list has been loaded into [state].
  Future<void> get ready => _ready;

  /// Completes once all queued settings writes have finished.
  Future<void> get persisted => _writeChain;

  Future<void> _restore() async {
    List<OnlineFavorite> stored;
    try {
      final raw = await AppSettingsStore(
        ref.read(databaseProvider),
      ).get(_onlineFavoritesKey);
      stored = _decodeFavorites(raw);
    } catch (_) {
      stored = const <OnlineFavorite>[];
    }
    if (!ref.mounted) return;
    var merged = stored;
    for (final entry in _pending.entries) {
      merged = _applyFavorite(merged, entry.key, entry.value);
    }
    _pending.clear();
    state = merged;
  }

  bool isFavorite(String videoId) => containsOnlineFavorite(state, videoId);

  void setFavorite(OnlineTrack track, {required bool favorite}) {
    final id = normalizeVideoId(track.videoId);
    if (id.isEmpty) return;
    final next = favorite
        ? OnlineFavorite(
            videoId: id,
            title: track.title.trim().isEmpty ? id : track.title.trim(),
            uploader: track.uploader.trim(),
            durationMs: track.duration.inMilliseconds,
            thumbnailUrl: track.thumbnailUrl,
            favoritedAtMs: DateTime.now().millisecondsSinceEpoch,
          )
        : null;
    _pending[id] = next;
    state = _applyFavorite(state, id, next);
    _schedulePersist(state);
  }

  void toggle(OnlineTrack track) {
    setFavorite(track, favorite: !isFavorite(track.videoId));
  }

  void _schedulePersist(List<OnlineFavorite> favorites) {
    final store = AppSettingsStore(ref.read(databaseProvider));
    final encoded = jsonEncode([
      for (final favorite in favorites) favorite.toJson(),
    ]);
    _writeChain = _writeChain.then((_) => store.set(_onlineFavoritesKey, encoded));
  }
}

List<OnlineFavorite> _applyFavorite(
  List<OnlineFavorite> favorites,
  String id,
  OnlineFavorite? value,
) {
  final others = favorites.where((favorite) => favorite.videoId != id);
  if (value == null) return List<OnlineFavorite>.unmodifiable(others);
  return List<OnlineFavorite>.unmodifiable([value, ...others]);
}

List<OnlineFavorite> _decodeFavorites(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const <OnlineFavorite>[];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const <OnlineFavorite>[];
    final favorites = <OnlineFavorite>[];
    final seen = <String>{};
    for (final entry in decoded) {
      final favorite = OnlineFavorite.fromJson(entry);
      if (favorite == null) continue;
      final id = normalizeVideoId(favorite.videoId);
      if (id.isEmpty || !seen.add(id)) continue;
      favorites.add(favorite.videoId == id ? favorite : favorite.withVideoId(id));
    }
    final indexed = [
      for (var i = 0; i < favorites.length; i++) (i, favorites[i]),
    ];
    indexed.sort((a, b) {
      final byTime = b.$2.favoritedAtMs.compareTo(a.$2.favoritedAtMs);
      return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
    });
    return List<OnlineFavorite>.unmodifiable([
      for (final item in indexed) item.$2,
    ]);
  } catch (_) {
    return const <OnlineFavorite>[];
  }
}
