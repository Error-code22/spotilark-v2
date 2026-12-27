/// Real [ConnectPlaybackBridge] over the single music engine.
///
/// Host-only. The desktop owns the playback session; a remote command is
/// translated into the same `PlaybackHandler` calls the local UI uses, so
/// notification/lock-screen state stays consistent.
library;

import 'dart:math';

import 'package:audio_service/audio_service.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/audio/media_item_track_id.dart';
import '../../../core/db/app_database.dart';
import '../../playback/data/play_context.dart';
import '../../streaming/online_playback.dart';
import '../../streaming/online_search.dart';
import '../../streaming/stream_models.dart';
import '../../streaming/stream_resolver.dart';
import '../../streaming/youtube_match.dart';
import '../domain/connect_models.dart';
import '../domain/connect_playback_bridge.dart';
import '../domain/connect_protocol.dart';
import '../domain/media_access.dart';

/// Origin for plays started by a paired PC rather than on this device.
const _connectContext = PlayContext(kind: 'connect', title: 'Remote control');

class PlaybackHandlerConnectBridge implements ConnectPlaybackBridge {
  PlaybackHandlerConnectBridge({
    required this.handler,
    required this.resolver,
    required this.database,
    required this.mediaTokens,
    this.onBeforeHostPlay,
  });

  final PlaybackHandler handler;
  final StreamResolver resolver;
  final AppDatabase database;
  final MediaTokenStore mediaTokens;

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
    final extras = item?.extras;
    final rawStreamUrl = extras?['streamUrl'];
    final rawHeaders = extras?['streamHeaders'];
    final streamUrl = rawStreamUrl is String && rawStreamUrl.isNotEmpty
        ? rawStreamUrl
        : null;
    final streamHeaders = rawHeaders is Map
        ? <String, String>{
            for (final entry in rawHeaders.entries)
              if (entry.key != null && entry.value != null)
                entry.key.toString(): entry.value.toString(),
          }
        : null;

    return ConnectPlaybackSnapshot(
      playing: session.playing,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
      mediaId: item?.id,
      trackId: item == null ? null : trackIdFromMediaItem(item),
      title: item?.title,
      artist: item?.artist,
      artUrl: item?.artUri?.toString(),
      streamUrl: streamUrl,
      streamHeaders: streamHeaders == null || streamHeaders.isEmpty
          ? null
          : streamHeaders,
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
    PlayContextHolder.set(_connectContext);
    await handler.setQueueAndPlay([item]);
  }

  @override
  Future<String> playTrack(
    ConnectPlayTrack request, {
    required String peerId,
  }) async {
    final requestId = _generateRequestId();
    final trackRef = request.trackRef;
    final kind = trackRef['kind'] as String? ?? '';
    final quality = _audioQuality(request.quality);

    switch (kind) {
      case 'local':
        await _playLocalTrack(requestId, trackRef, peerId);
      case 'youtube':
        await _playYouTubeTrack(requestId, trackRef, quality);
      case 'spotify':
        throw ConnectPlayTrackFailed(
          requestId: requestId,
          code: ConnectPlayTrackFailed.notSupported,
          message: 'Spotify import not yet supported on PC.',
        );
      case 'url':
        await _playUrlTrack(requestId, trackRef);
      default:
        throw ConnectPlayTrackFailed(
          requestId: requestId,
          code: ConnectPlayTrackFailed.notSupported,
          message: 'Unknown track kind: $kind',
        );
    }
    return requestId;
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

  Future<void> _playLocalTrack(
    String requestId,
    Map<String, dynamic> trackRef,
    String peerId,
  ) async {
    final id = trackRef['id'];
    final trackId = switch (id) {
      final int i => i,
      final String s => int.tryParse(s),
      final num n => n.toInt(),
      _ => null,
    };
    if (trackId == null || trackId <= 0) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.notFound,
        message: 'Invalid local track id.',
      );
    }

    // Look up track location in host database
    final location = await database.fetchTrackLocation(trackId);
    if (location == null) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.notFound,
        message: 'Track not found in library.',
      );
    }

    // Get the media token for this peer
    final grant = mediaTokens.grantForPeer(peerId);
    if (grant == null) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.unavailable,
        message: 'Media access not granted for this peer.',
      );
    }

    // Build media URL: /media/<token>/<trackId>
    final mediaUrl = '/media/${grant.token}/$trackId';

    final item = MediaItem(
      id: 'local:$trackId',
      title: trackRef['title'] as String? ?? 'Unknown',
      artist: trackRef['artist'] as String? ?? '',
      album: trackRef['album'] as String? ?? '',
      duration: Duration(milliseconds: trackRef['durationMs'] as int? ?? 0),
      artUri: trackRef['artworkUrl'] != null
          ? Uri.tryParse(trackRef['artworkUrl'] as String)
          : null,
      extras: <String, dynamic>{
        'source': 'local',
        'trackId': trackId,
        'streamUrl': mediaUrl,
        'folderPath': location.folderPath,
        'fileName': location.fileName,
      },
    );

    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    PlayContextHolder.set(_connectContext);
    await handler.setQueueAndPlay([item]);
  }

  Future<void> _playYouTubeTrack(
    String requestId,
    Map<String, dynamic> trackRef,
    AudioQuality quality,
  ) async {
    final videoId = trackRef['id'] as String? ?? '';
    if (videoId.isEmpty) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.notFound,
        message: 'Missing YouTube videoId.',
      );
    }

    try {
      final item = await onlineMediaItemFor(
        resolver,
        videoId,
        hint: OnlineTrack(
          videoId: videoId,
          title: trackRef['title'] as String? ?? '',
          uploader: trackRef['artist'] as String? ?? '',
          duration: Duration(milliseconds: trackRef['durationMs'] as int? ?? 0),
          thumbnailUrl: trackRef['thumbnailUrl'] as String?,
        ),
        quality: quality,
      );

      // When the caller knows which song this should be (Shazam does), make
      // sure the video really is that song before playing it. This keeps a
      // wrong YouTube match from becoming a wrong song on the speakers.
      final wantArtist = trackRef['artist'] as String? ?? '';
      final wantTitle = trackRef['title'] as String? ?? '';
      if (wantArtist.isNotEmpty && wantTitle.isNotEmpty) {
        final match = bestYouTubeMatch(
          [
            OnlineTrack(
              videoId: videoId,
              title: item.title,
              uploader: item.artist ?? '',
            ),
          ],
          artist: wantArtist,
          title: wantTitle,
        );
        if (match == null) {
          throw ConnectPlayTrackFailed(
            requestId: requestId,
            code: ConnectPlayTrackFailed.notFound,
            message:
                'The YouTube video "$videoId" did not match '
                '"$wantArtist - $wantTitle".',
          );
        }
      }

      await handler.setShuffleMode(AudioServiceShuffleMode.none);
      PlayContextHolder.set(_connectContext);
      await handler.setQueueAndPlay([item]);
    } on StreamResolutionException catch (e) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.unavailable,
        message: 'Could not resolve YouTube track: $e',
      );
    }
  }

  Future<void> _playUrlTrack(
    String requestId,
    Map<String, dynamic> trackRef,
  ) async {
    final url = trackRef['id'] as String? ?? '';
    if (url.isEmpty) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.notFound,
        message: 'Missing direct URL.',
      );
    }

    final uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw ConnectPlayTrackFailed(
        requestId: requestId,
        code: ConnectPlayTrackFailed.notSupported,
        message: 'Invalid URL scheme. Only http/https supported.',
      );
    }

    // Optional signed-CDN request headers forwarded from the phone.
    final headersRaw = trackRef['headers'];
    final headers = <String, String>{};
    if (headersRaw is Map) {
      headers.addAll(
        headersRaw.map((key, value) => MapEntry('$key', '$value')),
      );
    }

    final item = MediaItem(
      id: 'url:${_hashUrl(url)}',
      title: trackRef['title'] as String? ?? 'Stream',
      artist: trackRef['artist'] as String? ?? '',
      album: trackRef['album'] as String? ?? '',
      duration: Duration(milliseconds: trackRef['durationMs'] as int? ?? 0),
      artUri: trackRef['artworkUrl'] != null
          ? Uri.tryParse(trackRef['artworkUrl'] as String)
          : null,
      extras: <String, dynamic>{
        'source': 'url',
        'streamUrl': url,
        if (headers.isNotEmpty) 'streamHeaders': headers,
      },
    );

    await handler.setShuffleMode(AudioServiceShuffleMode.none);
    PlayContextHolder.set(_connectContext);
    await handler.setQueueAndPlay([item]);
  }

  static String _generateRequestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String _hashUrl(String url) {
    // Simple hash for ID generation
    int hash = 0;
    for (final codeUnit in url.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }

  static AudioQuality _audioQuality(String name) {
    return AudioQuality.values.asNameMap()[name] ?? AudioQuality.balanced128;
  }
}
