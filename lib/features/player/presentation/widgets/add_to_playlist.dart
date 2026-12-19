/// Opens the shared playlist picker for the item currently loaded in the
/// player.
///
/// The player shell renders ABOVE the router's Navigator (`MaterialApp.builder`),
/// so the pill's own context has no Navigator ancestor to host a modal sheet.
/// This helper resolves the router Navigator's overlay and falls back to the
/// caller's context for harnesses that keep the shell below a Navigator.
library;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/audio/media_item_track_id.dart';
import '../../../../core/router/app_router.dart';
import '../../../library/data/library_providers.dart';
import '../../../library/presentation/widgets/playlist_picker.dart';
import '../../../playback/data/playback_providers.dart';
import '../../../streaming/online_search.dart';

Future<void> showAddCurrentToPlaylist(
  BuildContext fallbackContext,
  WidgetRef ref, {
  required MediaItem item,
}) async {
  final navigator = ref
      .read(appRouterProvider)
      .routerDelegate
      .navigatorKey
      .currentState;
  final overlayContext = navigator?.overlay?.context;
  final host = overlayContext != null && overlayContext.mounted
      ? overlayContext
      : Navigator.maybeOf(fallbackContext) != null
      ? fallbackContext
      : null;
  if (host == null) return;

  // Capture everything the sheet's async callback needs before the sheet is
  // pushed: the pill can outlive the tap, but the controller and ids are the
  // values the user chose to add.
  final controller = ref.read(playlistControllerProvider);
  final currentTrackId = ref.read(currentTrackProvider).value?.id;
  final videoId = _videoIdOf(item);

  await showPlaylistPicker(
    host,
    add: (playlistId) {
      if (videoId != null) {
        return controller.addOnlineTrack(
          playlistId,
          OnlineTrack(
            videoId: videoId,
            title: item.title,
            uploader: item.artist ?? '',
            duration: item.duration ?? Duration.zero,
            thumbnailUrl: _httpThumbnailOf(item),
          ),
        );
      }
      final trackId = currentTrackId ?? trackIdFromMediaItem(item);
      if (trackId == null) return Future<bool?>.value(null);
      return controller.addTracks(playlistId, [trackId]);
    },
  );
}

String? _videoIdOf(MediaItem item) {
  final raw = item.extras?['videoId'];
  if (raw is String && raw.isNotEmpty) return raw;
  const prefix = 'youtube:';
  if (item.id.startsWith(prefix)) {
    final id = item.id.substring(prefix.length);
    if (id.isNotEmpty) return id;
  }
  return null;
}

String? _httpThumbnailOf(MediaItem item) {
  final art = item.extras?['artUrl'];
  if (art is String && art.startsWith('http')) return art;
  final uri = item.artUri?.toString();
  if (uri != null && uri.startsWith('http')) return uri;
  return null;
}
