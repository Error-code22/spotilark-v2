/// Turns a saved stream into the same [MediaItem] shape the rest of the app
/// already understands.
///
/// The id stays `youtube:<id>` — the queue, lyrics lookup, play counting and
/// the Connect bridge all key off it. Only the bytes come from disk: the file
/// URI rides in `extras['streamUrl']`, exactly where an online item keeps its
/// signed URL, so the audio handler needs to know nothing about downloads.
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/system_providers.dart';
import '../../playback/data/playback_providers.dart';
import 'download_models.dart';

MediaItem downloadedMediaItem(DownloadedTrack track) {
  final fileUrl = Uri.file(track.path).toString();
  final thumbnail = track.thumbnailUrl;
  final artwork = track.artworkPath;
  // A saved cover sidecar wins over the remote URL: it works offline and it is
  // exactly what yt-dlp wrote next to the media file.
  final artUri = artwork != null && artwork.isNotEmpty
      ? Uri.file(artwork)
      : thumbnail == null || thumbnail.isEmpty
      ? null
      : Uri.tryParse(thumbnail);
  return MediaItem(
    id: 'youtube:${track.videoId}',
    title: track.title,
    artist: track.uploader.isEmpty ? null : track.uploader,
    duration: track.duration > Duration.zero ? track.duration : null,
    artUri: artUri,
    extras: <String, dynamic>{
      'source': 'download',
      'videoId': track.videoId,
      'streamUrl': fileUrl,
      // The URL-expiry refresher checks this path first: a saved track never
      // needs the network, even after the signed URL for it would have died.
      'downloadPath': track.path,
      'artUrl': ?thumbnail,
    },
  );
}

/// Replaces the queue with one saved track and starts playback.
Future<void> playDownloadedTrack(WidgetRef ref, DownloadedTrack track) async {
  ref.read(queueSessionProvider.notifier).cancel();
  final handler = ref.read(audioHandlerProvider);
  await handler.setShuffleMode(AudioServiceShuffleMode.none);
  await handler.setQueueAndPlay([downloadedMediaItem(track)]);
  unawaited(ref.read(notificationPromptProvider).maybeRequest());
}
