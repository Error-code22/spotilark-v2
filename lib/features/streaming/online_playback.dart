/// Bridges an online search result into the existing audio session.
///
/// M2 deliberately plays ONE online track at a time. just_audio needs every
/// playlist source up front, so a multi-result queue would force N extractions
/// before the first note. Online queueing with lazy per-item resolution is a
/// later milestone; search playback does not have to wait for it.
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/system_providers.dart';
import '../downloads/data/download_models.dart';
import '../downloads/data/download_playback.dart';
import '../downloads/data/download_providers.dart';
import '../playback/data/playback_providers.dart';
import 'online_search.dart';
import 'stream_models.dart';
import 'stream_resolver.dart';
import 'streaming_providers.dart';

/// Resolves [videoId] and builds the [MediaItem] the session should show.
///
/// The signed URL lives in extras rather than [MediaItem.id]: the id stays a
/// stable `youtube:<id>` so local-only features (track ids, lyrics, favorites,
/// listening stats) correctly see "not a library track".
///
/// When [downloaded] is supplied, no extraction happens at all: the saved file
/// is the source, so playback works offline and instantly.
Future<MediaItem> onlineMediaItemFor(
  StreamResolver resolver,
  String videoId, {
  OnlineTrack? hint,
  AudioQuality quality = AudioQuality.balanced128,
  DownloadedTrack? downloaded,
}) async {
  final normalized = normalizeVideoId(videoId);
  // A saved video file is not playable by the music engine; fall through to
  // extraction so streaming audio still works when only the video was saved.
  if (downloaded != null && !downloaded.isVideo) {
    return downloadedMediaItem(downloaded);
  }
  final resolved = await resolver.resolveAudio(normalized, quality: quality);
  final extraction = resolved.extraction;
  final audio = resolved.audio;
  if (audio == null) {
    throw const StreamResolutionException('No playable audio stream.');
  }

  final hintTitle = hint?.title ?? '';
  final hintArtist = hint?.uploader ?? '';
  final title = extraction.title.isNotEmpty
      ? extraction.title
      : hintTitle.isNotEmpty
      ? hintTitle
      : normalized;
  final uploader = extraction.uploader.isNotEmpty
      ? extraction.uploader
      : hintArtist;
  final duration = extraction.duration > Duration.zero
      ? extraction.duration
      : hint?.duration ?? Duration.zero;
  final reportedArt = extraction.thumbnailUrl ?? hint?.thumbnailUrl;
  final artUrl = bestYouTubeArtwork(normalized, reportedArt);

  return MediaItem(
    id: 'youtube:$normalized',
    title: title,
    artist: uploader.isEmpty ? null : uploader,
    duration: duration > Duration.zero ? duration : null,
    artUri: artUrl == null ? null : Uri.tryParse(artUrl),
    extras: <String, dynamic>{
      'source': 'youtube',
      'videoId': normalized,
      'streamUrl': audio.url,
      if (audio.headers.isNotEmpty) 'streamHeaders': audio.headers,
      'artUrl': ?artUrl,
      // The playlist/entry metadata (e.g. the clean Spotify title + artist
      // kept by a Spotify import) is a better lyrics query than YouTube's
      // video title and channel name.
      if (hintTitle.trim().isNotEmpty) 'lyricsTitle': hintTitle.trim(),
      if (hintArtist.trim().isNotEmpty) 'lyricsArtist': hintArtist.trim(),
      // The low-res still the extractor reported, used only if maxres 404s.
      if (reportedArt != null && reportedArt.isNotEmpty)
        'artFallbackUrl': reportedArt,
      'audioBitrateKbps': audio.bitrateKbps,
    },
  );
}

/// YouTube serves every still at several sizes. Extractors often report the
/// 480×360 `hqdefault`, which looks soft on a 320 dp player cover; the
/// `maxresdefault` master is 1280×720 for the same frame.
///
/// Only YouTube stills are rewritten — local/download artwork passes through.
/// Callers keep the reported URL as a fallback for videos without a maxres.
String? bestYouTubeArtwork(String videoId, String? reported) {
  final id = normalizeVideoId(videoId);
  if (id.isEmpty) return reported;
  final maxres = 'https://i.ytimg.com/vi/$id/maxresdefault.jpg';
  if (reported == null || reported.isEmpty) return maxres;
  if (reported.contains('i.ytimg.com') ||
      reported.contains('img.youtube.com')) {
    return maxres;
  }
  return reported;
}

/// Resolves and starts [videoId], replacing the current queue with this one
/// track. Throws [StreamResolutionException] so the search UI can report it.
Future<void> playOnlineVideo(
  WidgetRef ref,
  String videoId, {
  OnlineTrack? hint,
}) async {
  // A single online play replaces any in-flight progressive playlist filler.
  ref.read(queueSessionProvider.notifier).cancel();

  final item = await onlineMediaItemFor(
    ref.read(streamResolverProvider),
    videoId,
    hint: hint,
    downloaded: ref
        .read(activeDownloadStateProvider)
        .trackFor(normalizeVideoId(videoId)),
  );

  final handler = ref.read(audioHandlerProvider);
  await handler.setShuffleMode(AudioServiceShuffleMode.none);
  await handler.setQueueAndPlay([item]);

  unawaited(ref.read(notificationPromptProvider).maybeRequest());
}
