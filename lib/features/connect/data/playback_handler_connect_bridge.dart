/// Real [ConnectPlaybackBridge] over the single music engine.
///
/// Host-only. The desktop owns the playback session; a remote command is
/// translated into the same `PlaybackHandler` calls the local UI uses, so
/// notification/lock-screen state stays consistent.
library;

import 'package:audio_service/audio_service.dart';

import '../../../core/audio/audio_handler.dart';
import '../../streaming/online_playback.dart';
import '../../streaming/online_search.dart';
import '../../streaming/stream_models.dart';
import '../../streaming/stream_resolver.dart';
import '../domain/connect_models.dart';
import '../domain/connect_playback_bridge.dart';
import '../domain/connect_protocol.dart';

class PlaybackHandlerConnectBridge implements ConnectPlaybackBridge {
  PlaybackHandlerConnectBridge({
    required this.handler,
    required this.resolver,
    this.onBeforeHostPlay,
  });

  final PlaybackHandler handler;
  final StreamResolver resolver;

  /// Called before a delegated online play starts. Used to invalidate the
  /// progressive playlist filler, exactly like a local online play.
  final void Function()? onBeforeHostPlay;

  @override
  ConnectPlaybackSnapshot snapshot() {
    final item = handler.mediaItem.value;
    final session = handler.playbackState.value;
    final queue = handler.queue.value;
    final index = handler.currentIndex ?? -1;
    final duration = item?.duration ?? Duration.zero;
    final position = handler.position;

    return ConnectPlaybackSnapshot(
      playing: session.playing,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      mediaId: item?.id,
      title: item?.title,
      artist: item?.artist,
      artUrl: item?.artUri?.toString(),
      index: index,
      queueLength: queue.length,
      canNext: index >= 0 && index + 1 < queue.length,
      canPrevious: index > 0,
    );
  }

  @override
  Future<void> execute(ConnectCommand command) async {
    switch (command.action) {
      case ConnectCommandAction.play:
        await handler.play();
      case ConnectCommandAction.pause:
        await handler.pause();
      case ConnectCommandAction.seek:
        final positionMs = command.positionMs;
        if (positionMs == null || positionMs < 0) {
          throw const ConnectProtocolException(
            'A seek command needs a non-negative positionMs.',
          );
        }
        await handler.seek(Duration(milliseconds: positionMs));
      case ConnectCommandAction.next:
        await handler.skipToNext();
      case ConnectCommandAction.previous:
        await handler.skipToPrevious();
    }
  }

  @override
  Future<void> playOnline(ConnectPlayOnline request) async {
    onBeforeHostPlay?.call();
    final item = await onlineMediaItemFor(
      resolver,
      request.videoId,
      hint: OnlineTrack(
        videoId: request.videoId,
        title: request.title,
        uploader: request.uploader,
        duration: Duration(milliseconds: request.durationMs),
        thumbnailUrl: request.thumbnailUrl,
      ),
      quality: _audioQuality(request.quality),
    );
    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    await handler.setQueueAndPlay([item]);
  }

  @override
  Future<ConnectMediaResolution> resolve(ConnectResolve request) async {
    final videoId = normalizeVideoId(request.videoId);
    final resolved = await resolver.resolveAudio(
      videoId,
      quality: _audioQuality(request.quality),
    );
    final audio = resolved.audio;
    if (audio == null) {
      throw const StreamResolutionException('No playable audio stream.');
    }
    final extraction = resolved.extraction;
    return ConnectMediaResolution(
      videoId: videoId,
      streamUrl: audio.url,
      headers: audio.headers,
      title: extraction.title,
      uploader: extraction.uploader,
      durationMs: extraction.duration.inMilliseconds,
      thumbnailUrl: extraction.thumbnailUrl,
    );
  }

  static AudioQuality _audioQuality(String name) {
    return AudioQuality.values.asNameMap()[name] ?? AudioQuality.balanced128;
  }
}
