/// Application service that turns a YouTube id into a playable URL.
///
/// Owns the cache and the quality policy. Backends only extract; this layer
/// decides which rendition the user's setting maps to and when a URL is too
/// old to hand to a player.
library;

import 'media_extractor.dart';
import 'stream_models.dart';
import 'stream_selection.dart';
import 'stream_url_cache.dart';

class StreamResolver {
  StreamResolver(this._extractor, {StreamUrlCache? cache})
    : _cache = cache ?? StreamUrlCache();

  final MediaExtractor _extractor;
  final StreamUrlCache _cache;

  /// Cached extraction for [videoId], refreshing first when it is inside the
  /// refresh margin. [forceRefresh] bypasses a still-valid entry.
  Future<MediaExtraction> extractionFor(
    String videoId, {
    bool forceRefresh = false,
  }) {
    final id = normalizeVideoId(videoId);
    if (id.isEmpty) {
      return Future<MediaExtraction>.error(
        const StreamResolutionException('A YouTube video id is required.'),
      );
    }

    Future<MediaExtraction> load() async {
      try {
        return await _extractor.extract(id);
      } on StreamResolutionException {
        rethrow;
      } catch (error) {
        throw StreamResolutionException(
          'Could not resolve YouTube video $id.',
          error,
        );
      }
    }

    return forceRefresh ? _cache.refresh(id, load) : _cache.get(id, load);
  }

  /// Audio-only playback (music streaming).
  Future<ResolvedMedia> resolveAudio(
    String videoId, {
    AudioQuality quality = AudioQuality.balanced128,
    bool forceRefresh = false,
  }) async {
    final info = await extractionFor(videoId, forceRefresh: forceRefresh);
    final audio = selectAudioStream(info.audioStreams, quality);
    if (audio == null) {
      throw StreamResolutionException(
        'No playable audio stream for '
        '${info.title.isEmpty ? videoId : info.title}.',
      );
    }

    return info.toResolved(
      audio: audio,
      audioWasCapped: audioExceedsCap(audio, quality),
    );
  }

  /// Video playback. When the chosen rendition is video-only, [audio] is
  /// selected too so the playback layer can merge the two DASH streams.
  Future<ResolvedMedia> resolveVideo(
    String videoId, {
    VideoQuality quality = VideoQuality.p720,
    AudioQuality audioQuality = AudioQuality.balanced128,
    bool forceRefresh = false,
  }) async {
    final info = await extractionFor(videoId, forceRefresh: forceRefresh);
    var video = selectVideoStream(info.videoStreams, quality);
    if (video == null) {
      throw StreamResolutionException(
        'No playable video stream for '
        '${info.title.isEmpty ? videoId : info.title}.',
      );
    }

    MediaStream? audio;
    var audioWasCapped = false;
    if (!video.isMuxed) {
      audio = selectAudioStream(info.audioStreams, audioQuality);
      if (audio == null) {
        // Video-only needs a separate audio stream to be watchable. If the
        // extraction has none, fall back to the best muxed rendition rather
        // than opening a silent video.
        final muxed = selectVideoStream(
          info.videoStreams.where((stream) => stream.isMuxed),
          quality,
        );
        if (muxed != null) video = muxed;
      } else {
        audioWasCapped = audioExceedsCap(audio, audioQuality);
      }
    }
    if (video.isMuxed) audio = null;

    return info.toResolved(
      audio: audio,
      video: video,
      audioWasCapped: audioWasCapped,
      videoWasCapped: quality.height > 0 && video.height > quality.height,
    );
  }
}
