/// M2 — online discovery.
///
/// Search is deliberately separate from stream resolution: a query returns
/// lightweight metadata (id, title, uploader, duration, thumbnail) and only
/// the tapped result is resolved into a playable URL. That keeps search cheap
/// and lets the library stay local-first.
library;

/// One video-shaped result from an online search.
class OnlineTrack {
  const OnlineTrack({
    required this.videoId,
    required this.title,
    this.uploader = '',
    this.duration = Duration.zero,
    this.thumbnailUrl,
  });

  final String videoId;
  final String title;
  final String uploader;
  final Duration duration;
  final String? thumbnailUrl;

  OnlineTrack copyWith({
    String? videoId,
    String? title,
    String? uploader,
    Duration? duration,
    String? thumbnailUrl,
  }) {
    return OnlineTrack(
      videoId: videoId ?? this.videoId,
      title: title ?? this.title,
      uploader: uploader ?? this.uploader,
      duration: duration ?? this.duration,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    );
  }
}

/// Backend interface for online search. Android uses NewPipe through
/// `yt_extractor`; desktop uses `yt-dlp`.
abstract interface class OnlineSearch {
  Future<List<OnlineTrack>> search(String query);
}

/// Search failures are typed so the UI never has to parse platform strings.
class OnlineSearchException implements Exception {
  const OnlineSearchException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() {
    final suffix = cause == null ? '' : ' ($cause)';
    return 'OnlineSearchException: $message$suffix';
  }
}

/// YouTube ids are exactly 11 url-safe characters. Search backends can also
/// return channels/playlists, whose urls must never reach the resolver.
bool isYouTubeVideoId(String value) {
  return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(value);
}

/// Smallest thumbnail YouTube will serve for a known video id. Used when an
/// extractor omits thumbnails (yt-dlp's flat search does).
String youtubeThumbnailUrl(String videoId) =>
    'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';
