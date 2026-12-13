/// M1 — online stream resolution.
///
/// One extraction yields every audio/video rendition the source is willing to
/// serve for a video. Signed URLs expire (~6 h), so the *extraction* is what
/// gets cached and re-used; the URL is picked locally for the requested
/// quality. Nothing in this file touches the network — see
/// `media_extractor.dart` for the platform backends.
library;

import 'dart:io';

/// How much bandwidth the user is willing to spend on audio.
///
/// The names are persisted later (settings), so treat them as stable.
enum AudioQuality {
  dataSaver32(32, 'Data saver'),
  dataSaver64(64, 'Low'),
  balanced128(128, 'Balanced'),
  high256(256, 'High');

  const AudioQuality(this.kbps, this.label);

  /// Target ceiling in kbps. Selection picks the best stream at or below it.
  final int kbps;

  /// User-facing label for the settings sheet.
  final String label;
}

/// Target video rendition. [best] means "tallest the source offers".
enum VideoQuality {
  p360(360, '360p'),
  p480(480, '480p'),
  p720(720, '720p'),
  p1080(1080, '1080p'),
  best(0, 'Best');

  const VideoQuality(this.height, this.label);

  /// Ceiling in pixels; 0 means no ceiling.
  final int height;

  final String label;
}

/// One playable rendition from an extractor.
class MediaStream {
  const MediaStream({
    required this.url,
    required this.hasAudio,
    required this.hasVideo,
    this.mimeType,
    this.codec,
    this.bitrateKbps = 0,
    this.height = 0,
    this.width = 0,
    this.fps = 0,
    this.formatId = '',
    this.headers = const <String, String>{},
  });

  final String url;
  final bool hasAudio;
  final bool hasVideo;

  /// `audio/mp4`, `audio/webm`, `video/mp4`, `video/webm`, …
  final String? mimeType;

  /// Codec string as reported by the extractor (`mp4a.40.2`, `opus`, …).
  final String? codec;

  /// Average bitrate in kbps, normalised by the extractor.
  final int bitrateKbps;

  /// Video dimensions; 0 when the rendition is audio-only.
  final int height;
  final int width;
  final int fps;

  /// Extractor-specific id (yt-dlp `format_id`, NewPipe itag).
  final String formatId;

  /// Headers some signed CDN URLs require. Empty for normal YouTube streams.
  final Map<String, String> headers;

  bool get isAudioOnly => hasAudio && !hasVideo;
  bool get isVideoOnly => hasVideo && !hasAudio;
  bool get isMuxed => hasAudio && hasVideo;

  /// Serializes to JSON for disk cache.
  Map<String, dynamic> toJson() => {
        'url': url,
        'hasAudio': hasAudio,
        'hasVideo': hasVideo,
        if (mimeType != null) 'mimeType': mimeType,
        if (codec != null) 'codec': codec,
        'bitrateKbps': bitrateKbps,
        'height': height,
        'width': width,
        'fps': fps,
        'formatId': formatId,
        'headers': headers,
      };

  /// Deserializes from JSON, ignoring unknown keys.
  static MediaStream fromJson(Map<String, dynamic> json) {
    try {
      return MediaStream(
        url: json['url'] as String? ?? '',
        hasAudio: json['hasAudio'] as bool? ?? false,
        hasVideo: json['hasVideo'] as bool? ?? false,
        mimeType: json['mimeType'] as String?,
        codec: json['codec'] as String?,
        bitrateKbps: json['bitrateKbps'] as int? ?? 0,
        height: json['height'] as int? ?? 0,
        width: json['width'] as int? ?? 0,
        fps: json['fps'] as int? ?? 0,
        formatId: json['formatId'] as String? ?? '',
        headers: (json['headers'] as Map<String, dynamic>?)
                ?.map((k, v) => MapEntry(k, v as String)) ??
            <String, String>{},
      );
    } catch (_) {
      // Malformed entry: return a harmless placeholder that will fail
      // selection and be dropped on next refresh.
      return const MediaStream(
        url: '',
        hasAudio: false,
        hasVideo: false,
      );
    }
  }
}

/// Everything one extraction returned for a video.
///
/// [fetchedAt] is stamped by the backend when the URLs were minted; the cache
/// uses it to stop handing out URLs that are about to expire.
class MediaExtraction {
  const MediaExtraction({
    required this.videoId,
    required this.title,
    required this.fetchedAt,
    this.uploader = '',
    this.duration = Duration.zero,
    this.thumbnailUrl,
    this.audioStreams = const <MediaStream>[],
    this.videoStreams = const <MediaStream>[],
    this.ttl = defaultTtl,
  });

  /// Signed YouTube URLs are documented as valid for roughly six hours.
  static const Duration defaultTtl = Duration(hours: 6);

  final String videoId;
  final String title;
  final String uploader;
  final Duration duration;
  final String? thumbnailUrl;
  final DateTime fetchedAt;
  final Duration ttl;

  /// Audio-only renditions (DASH).
  final List<MediaStream> audioStreams;

  /// Video renditions, both muxed and video-only (DASH).
  final List<MediaStream> videoStreams;

  DateTime get expiresAt => fetchedAt.add(ttl);

  /// A local selection for one playback request.
  ///
  /// [audio] is null only when [video] is muxed (the URL already carries
  /// sound) or the source has no separate audio track.
  ResolvedMedia toResolved({
    MediaStream? audio,
    MediaStream? video,
    bool audioWasCapped = false,
    bool videoWasCapped = false,
  }) {
    return ResolvedMedia(
      extraction: this,
      audio: audio,
      video: video,
      audioWasCapped: audioWasCapped,
      videoWasCapped: videoWasCapped,
    );
  }

  /// Serializes to JSON for disk cache.
  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'uploader': uploader,
        'durationMs': duration.inMilliseconds,
        if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
        'fetchedAt': fetchedAt.toIso8601String(),
        'ttlMs': ttl.inMilliseconds,
        'audioStreams': audioStreams.map((s) => s.toJson()).toList(),
        'videoStreams': videoStreams.map((s) => s.toJson()).toList(),
      };

  /// Deserializes from JSON, ignoring unknown keys. Returns null on any
  /// parse failure so the caller can skip malformed entries.
  static MediaExtraction? fromJson(Map<String, dynamic> json) {
    try {
      return MediaExtraction(
        videoId: json['videoId'] as String? ?? '',
        title: json['title'] as String? ?? '',
        uploader: json['uploader'] as String? ?? '',
        duration: Duration(milliseconds: json['durationMs'] as int? ?? 0),
        thumbnailUrl: json['thumbnailUrl'] as String?,
        fetchedAt: DateTime.parse(json['fetchedAt'] as String? ?? ''),
        ttl: Duration(milliseconds: json['ttlMs'] as int? ?? defaultTtl.inMilliseconds),
        audioStreams: (json['audioStreams'] as List<dynamic>?)
                ?.map((e) => MediaStream.fromJson(e as Map<String, dynamic>))
                .where((s) => s.url.isNotEmpty)
                .toList() ??
            <MediaStream>[],
        videoStreams: (json['videoStreams'] as List<dynamic>?)
                ?.map((e) => MediaStream.fromJson(e as Map<String, dynamic>))
                .where((s) => s.url.isNotEmpty)
                .toList() ??
            <MediaStream>[],
      );
    } catch (_) {
      return null;
    }
  }
}

/// Result of resolving one playback request.
class ResolvedMedia {
  const ResolvedMedia({
    required this.extraction,
    this.audio,
    this.video,
    this.audioWasCapped = false,
    this.videoWasCapped = false,
  });

  final MediaExtraction extraction;
  final MediaStream? audio;
  final MediaStream? video;

  /// True when every available stream exceeded the requested ceiling, so the
  /// resolver had to pick one above it. The UI can show "network may be
  /// heavier than your data-saver setting".
  final bool audioWasCapped;
  final bool videoWasCapped;

  DateTime get expiresAt => extraction.expiresAt;

  bool get hasPlayableSource =>
      (audio?.url.isNotEmpty ?? false) || (video?.url.isNotEmpty ?? false);
}

/// Base error for the streaming layer. UI code catches this, never the
/// platform-specific exceptions from `yt_extractor` / `yt-dlp`.
class StreamResolutionException implements Exception {
  const StreamResolutionException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() {
    final suffix = cause == null ? '' : ' ($cause)';
    return 'StreamResolutionException: $message$suffix';
  }
}

/// Injectable process runner for tests; matches the subset of [Process.run]
/// used by yt-dlp based extractors.
typedef ProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

/// Accepts a raw 11-character id, a `youtu.be` link, or a full YouTube URL.
String normalizeVideoId(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return trimmed;

  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme) {
    if (uri.host == 'youtu.be' && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.first;
    }
    if (uri.host.endsWith('youtube.com')) {
      final v = uri.queryParameters['v'];
      if (v != null && v.isNotEmpty) return v;
      if (uri.pathSegments.length >= 2 &&
          (uri.pathSegments.first == 'shorts' ||
              uri.pathSegments.first == 'embed' ||
              uri.pathSegments.first == 'live')) {
        return uri.pathSegments[1];
      }
    }
  }

  return trimmed;
}
