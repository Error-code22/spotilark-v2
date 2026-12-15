/// Download bookkeeping: what was saved, what is queued, and what the queue
/// currently looks like.
///
/// Saved media lands in app data, never in the user's music folders — the same
/// rule as the album-art cache. Desktop can save audio or a combined video;
/// mobile stays audio-only (NewPipe yields an audio stream). The metadata here
/// is the source of truth for "available offline", because the saved files
/// carry no tags we can rely on (yt-dlp embeds tags only when ffmpeg is
/// present).
library;

/// What a download request should save.
enum DownloadMediaKind { audio, video }

/// Desired quality for the saved stream. `best` keeps yt-dlp's default
/// (highest available); the rest cap resolution / bitrate so a download
/// doesn't eat disk or bandwidth unnecessarily.
enum DownloadQuality { best, high, medium, low }

extension DownloadQualityExt on DownloadQuality {
  /// Human-readable label shown in the download quality picker.
  String get label {
    switch (this) {
      case DownloadQuality.best:
        return 'Best quality';
      case DownloadQuality.high:
        return 'High (1080p / 256k)';
      case DownloadQuality.medium:
        return 'Medium (720p / 128k)';
      case DownloadQuality.low:
        return 'Low (480p / 96k)';
    }
  }

  /// Maximum video height yt-dlp may select, or null for no cap.
  int? get maxHeight {
    switch (this) {
      case DownloadQuality.best:
        return null;
      case DownloadQuality.high:
        return 1080;
      case DownloadQuality.medium:
        return 720;
      case DownloadQuality.low:
        return 480;
    }
  }
}

/// One stream saved to disk.
class DownloadedTrack {
  const DownloadedTrack({
    required this.videoId,
    required this.title,
    required this.path,
    required this.bytes,
    required this.downloadedAt,
    this.uploader = '',
    this.duration = Duration.zero,
    this.thumbnailUrl,
    this.artworkPath,
    this.kind = DownloadMediaKind.audio,
  });

  /// YouTube id, without the `youtube:` prefix.
  final String videoId;

  final String title;
  final String uploader;
  final Duration duration;
  final String? thumbnailUrl;

  /// Optional sidecar cover written next to the media file (yt-dlp
  /// `--write-thumbnail`). Works without ffmpeg.
  final String? artworkPath;

  /// Audio or combined video.
  final DownloadMediaKind kind;

  /// Absolute path of the saved media file.
  final String path;

  final int bytes;
  final DateTime downloadedAt;

  bool get isVideo => kind == DownloadMediaKind.video;

  /// Container extension without the dot (`m4a`, `webm`, `mp4`, …).
  String get extension {
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return '';
    return path.substring(dot + 1).toLowerCase();
  }

  Map<String, Object?> toJson() => {
    'videoId': videoId,
    'title': title,
    'uploader': uploader,
    'durationMs': duration.inMilliseconds,
    'thumbnailUrl': thumbnailUrl,
    'artworkPath': artworkPath,
    'kind': kind.name,
    'path': path,
    'bytes': bytes,
    'downloadedAtMs': downloadedAt.millisecondsSinceEpoch,
  };

  /// Returns null for an entry that cannot be trusted instead of throwing:
  /// a half-written index must not take the whole downloads screen down.
  static DownloadedTrack? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final videoId = raw['videoId'];
    final path = raw['path'];
    if (videoId is! String || videoId.isEmpty) return null;
    if (path is! String || path.isEmpty) return null;
    final bytes = raw['bytes'];
    final downloadedAtMs = raw['downloadedAtMs'];
    return DownloadedTrack(
      videoId: videoId,
      title: raw['title'] is String ? raw['title'] as String : videoId,
      uploader: raw['uploader'] is String ? raw['uploader'] as String : '',
      duration: Duration(
        milliseconds: raw['durationMs'] is num
            ? (raw['durationMs'] as num).toInt()
            : 0,
      ),
      thumbnailUrl: raw['thumbnailUrl'] is String
          ? raw['thumbnailUrl'] as String
          : null,
      artworkPath: raw['artworkPath'] is String
          ? raw['artworkPath'] as String
          : null,
      kind: raw['kind'] == 'video'
          ? DownloadMediaKind.video
          : DownloadMediaKind.audio,
      path: path,
      bytes: bytes is num ? bytes.toInt() : 0,
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(
        downloadedAtMs is num
            ? downloadedAtMs.toInt()
            : DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
}

/// What the UI knows about a track before it is saved.
class DownloadRequest {
  const DownloadRequest({
    required this.videoId,
    required this.title,
    this.uploader = '',
    this.duration = Duration.zero,
    this.thumbnailUrl,
    this.kind = DownloadMediaKind.audio,
    this.quality = DownloadQuality.best,
  });

  final String videoId;
  final String title;
  final String uploader;
  final Duration duration;
  final String? thumbnailUrl;
  final DownloadMediaKind kind;
  final DownloadQuality quality;

  DownloadRequest copyWith({String? videoId}) {
    return DownloadRequest(
      videoId: videoId ?? this.videoId,
      title: title,
      uploader: uploader,
      duration: duration,
      thumbnailUrl: thumbnailUrl,
      kind: kind,
      quality: quality,
    );
  }
}

enum DownloadStage { queued, running, completed, failed, cancelled }

/// One entry in the serial download queue.
class DownloadJob {
  const DownloadJob({
    required this.request,
    this.stage = DownloadStage.queued,
    this.progress = 0,
    this.message,
    this.bytes,
  });

  final DownloadRequest request;
  final DownloadStage stage;

  /// 0..1, from yt-dlp's `--newline` progress lines.
  final double progress;

  /// Error text, or the last interesting line, for a failed job.
  final String? message;

  /// Saved size, once [stage] is [DownloadStage.completed].
  final int? bytes;

  bool get isActive =>
      stage == DownloadStage.queued || stage == DownloadStage.running;

  DownloadJob copyWith({
    DownloadStage? stage,
    double? progress,
    String? message,
    int? bytes,
    bool clearMessage = false,
  }) {
    return DownloadJob(
      request: request,
      stage: stage ?? this.stage,
      progress: progress ?? this.progress,
      message: clearMessage ? null : (message ?? this.message),
      bytes: bytes ?? this.bytes,
    );
  }
}

/// One immutable snapshot of the downloads feature.
class DownloadState {
  const DownloadState({
    this.jobs = const <DownloadJob>[],
    this.tracks = const <String, DownloadedTrack>{},
  });

  /// Newest job first. Finished jobs stay visible until cleared.
  final List<DownloadJob> jobs;

  /// Saved tracks, keyed by YouTube id.
  final Map<String, DownloadedTrack> tracks;

  DownloadedTrack? trackFor(String videoId) => tracks[videoId];

  /// The active job for [videoId], when one exists.
  DownloadJob? jobFor(String videoId) {
    for (final job in jobs) {
      if (job.request.videoId == videoId && job.isActive) return job;
    }
    return null;
  }

  List<DownloadJob> get activeJobs =>
      jobs.where((job) => job.isActive).toList(growable: false);

  List<DownloadJob> get finishedJobs =>
      jobs.where((job) => !job.isActive).toList(growable: false);

  int get totalBytes =>
      tracks.values.fold(0, (sum, track) => sum + track.bytes);
}
