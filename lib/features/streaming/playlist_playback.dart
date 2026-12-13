/// M10 — continuous playback for mixed local/YouTube playlists.
///
/// just_audio needs a source for every queue item up front, and resolving 500
/// YouTube URLs before the first note is unacceptable. The playlist queue is
/// therefore *progressive*: the first playable entry is resolved and started,
/// then the filler keeps at most two entries queued ahead of the live index,
/// resolving each online item only when it is about to be needed.
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_handler.dart';
import '../../core/db/app_database.dart';
import '../../core/platform/system_providers.dart';
import '../downloads/data/download_models.dart';
import '../downloads/data/download_providers.dart';
import '../playback/data/playback_notice.dart';
import '../playback/data/play_context.dart';
import '../playback/data/playback_providers.dart';
import 'online_playback.dart';
import 'online_search.dart';
import 'stream_models.dart';
import 'stream_resolver.dart';
import 'streaming_providers.dart';

/// Entries resolved and queued ahead of the currently-playing item. Two keeps
/// skip-next instant while limiting the number of live signed URLs.
const int _queueLookahead = 2;

/// Starts [entries] from [startIndex] and fills the rest of the queue in the
/// background.
///
/// Local rows are appended without network work; online rows are resolved one
/// at a time. A failed online row is skipped so one dead video cannot stop the
/// playlist. Throws [StreamResolutionException] only when no entry at or after
/// [startIndex] can start at all.
Future<void> playPlaylistEntries(
  WidgetRef ref,
  List<PlaylistEntry> entries, {
  int startIndex = 0,
  bool shuffle = false,
  PlayContext? context,
}) async {
  var playable = entries.where((entry) => entry.isPlayable).toList();
  if (playable.isEmpty) {
    throw const StreamResolutionException('This playlist has nothing to play.');
  }

  if (shuffle) {
    playable = [...playable]..shuffle();
  } else if (startIndex > 0) {
    final start = startIndex.clamp(0, playable.length - 1);
    playable = playable.sublist(start);
  }

  final handler = ref.read(audioHandlerProvider);
  final resolver = ref.read(streamResolverProvider);
  final session = ref.read(queueSessionProvider.notifier);
  final notice = ref.read(playbackNoticeProvider.notifier);
  final downloads = ref.read(activeDownloadStateProvider);
  final token = session.begin();

  MediaItem? first;
  var firstIndex = 0;
  StreamResolutionException? lastError;

  // If the selected row is an online item that fails, try the next entry
  // rather than leaving the user with a dead queue.
  for (var i = 0; i < playable.length; i++) {
    if (!session.isCurrent(token)) return;
    try {
      first = await _mediaItemFor(resolver, playable[i], downloads);
      firstIndex = i;
      break;
    } on StreamResolutionException catch (error) {
      lastError = error;
    } catch (error) {
      lastError = StreamResolutionException(
        'Could not play this video.',
        error,
      );
    }
  }

  if (first == null) {
    throw lastError ??
        const StreamResolutionException('Could not start this playlist.');
  }
  if (!session.isCurrent(token)) return;

  await handler.setShuffleMode(AudioServiceShuffleMode.none);
  PlayContextHolder.set(context);
  await handler.setQueueAndPlay([first]);

  unawaited(ref.read(notificationPromptProvider).maybeRequest());

  // Everything below uses the captured handler/resolver/session. The screen
  // may be disposed while the filler runs; a disposed WidgetRef must not be
  // touched.
  unawaited(
    _appendRemaining(
      handler: handler,
      resolver: resolver,
      session: session,
      notice: notice,
      downloads: downloads,
      token: token,
      entries: playable,
      firstIndex: firstIndex,
    ),
  );
}

Future<void> _appendRemaining({
  required PlaybackHandler handler,
  required StreamResolver resolver,
  required QueueSessionController session,
  required PlaybackNoticeController notice,
  required DownloadState downloads,
  required int token,
  required List<PlaylistEntry> entries,
  required int firstIndex,
}) async {
  var queued = 1;

  for (var i = firstIndex + 1; i < entries.length; i++) {
    await _waitForRoom(handler, session, token, queued);
    if (!session.isCurrent(token)) return;

    final MediaItem item;
    try {
      item = await _mediaItemFor(resolver, entries[i], downloads);
    } catch (_) {
      // One unavailable video must not stop the playlist. Tell the shell so
      // the user knows a row was skipped rather than silently vanishing.
      if (entries[i].isOnline) notice.reportSkippedOnlineTrack();
      continue;
    }
    if (!session.isCurrent(token)) return;

    await handler.addToQueue([item]);
    queued++;
  }
}

/// Blocks until the queue has fewer than [_queueLookahead] entries ahead of
/// the live index. Index changes cover normal playback, skips and edits.
Future<void> _waitForRoom(
  PlaybackHandler handler,
  QueueSessionController session,
  int token,
  int queued,
) async {
  while (session.isCurrent(token)) {
    final index = handler.currentIndex;
    if (index == null) return;
    if (queued - 1 - index < _queueLookahead) return;

    int? next;
    try {
      next = await handler.currentIndexStream
          .firstWhere(
            (value) => value != null && (queued - 1 - value) < _queueLookahead,
          )
          .timeout(const Duration(minutes: 14), onTimeout: () => null);
    } catch (_) {
      return;
    }
    if (next == null) return;
  }
}

Future<MediaItem> _mediaItemFor(
  StreamResolver resolver,
  PlaylistEntry entry,
  DownloadState downloads,
) async {
  final track = entry.track;
  if (track != null) return mediaItemForTrack(track);

  final videoId = entry.videoId;
  if (videoId == null || videoId.isEmpty) {
    throw const StreamResolutionException('This entry has no video id.');
  }

  return onlineMediaItemFor(
    resolver,
    videoId,
    hint: OnlineTrack(
      videoId: videoId,
      title: entry.displayTitle,
      uploader: entry.displayArtist,
      duration: Duration(milliseconds: entry.displayDurationMs),
      thumbnailUrl: entry.thumbnailUrl,
    ),
    downloaded: downloads.trackFor(videoId),
  );
}
