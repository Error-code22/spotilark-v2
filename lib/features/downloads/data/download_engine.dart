/// The serial download queue.
///
/// One yt-dlp process at a time, on purpose: yt-dlp is CPU- and
/// bandwidth-hungry, and a queue of ten simultaneous downloads makes every
/// progress bar meaningless. The engine owns no widgets and no Riverpod state;
/// it publishes an immutable [DownloadState] through a [ValueNotifier] so the
/// provider layer (and plain unit tests) can watch the same thing.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../streaming/stream_models.dart';
import 'download_models.dart';
import 'download_process.dart';
import 'download_repository.dart';

/// The yt-dlp argument list for one download.
///
/// Audio: `bestaudio[ext=m4a]/bestaudio/best` asks for the best audio-only
/// stream, preferring m4a (AAC) because every target player handles it.
///
/// Video: with ffmpeg, a separate video + audio pair is merged into mp4 (the
/// only way past YouTube's 720p ceiling on progressive streams). Without
/// ffmpeg, a progressive combined stream is the only playable choice, so the
/// selectors stay single-file and no merge flags are emitted.
///
/// A thumbnail sidecar (`--write-thumbnail`) needs no ffmpeg and gives every
/// saved track a cover. Conversion and embedding are ffmpeg-only extras.
List<String> buildDownloadArguments({
  required String videoId,
  required String outputTemplate,
  List<String> jsArgs = const <String>[],
  DownloadMediaKind kind = DownloadMediaKind.audio,
  DownloadQuality quality = DownloadQuality.best,
  bool hasFfmpeg = false,
}) {
  final maxHeight = quality.maxHeight;
  final audioFmt = 'bestaudio[ext=m4a]/bestaudio/best';
  final String format;
  if (kind == DownloadMediaKind.video) {
    // Prefer a single progressive MP4 when ffmpeg is absent; otherwise merge
    // best video (height-capped by quality) with best m4a audio into MP4.
    final videoSource = maxHeight == null
        ? 'bestvideo[ext=mp4]'
        : 'bestvideo[height<=$maxHeight][ext=mp4]';
    final fallback = maxHeight == null
        ? 'best[ext=mp4]'
        : 'best[height<=$maxHeight][ext=mp4]';
    format = hasFfmpeg
        ? '$videoSource+bestaudio[ext=m4a]/$fallback/best'
        : '$fallback/best';
  } else {
    format = audioFmt;
  }
  return [
    '--no-playlist',
    '--no-warnings',
    '--newline',
    '--no-mtime',
    if (jsArgs.isNotEmpty) ...jsArgs,
    '-f',
    format,
    '-o',
    outputTemplate,
    '--write-thumbnail',
    if (hasFfmpeg) ...[
      '--convert-thumbnails',
      'jpg',
      '--embed-thumbnail',
      if (kind == DownloadMediaKind.video) ...['--merge-output-format', 'mp4'],
    ],
    '--',
    'https://www.youtube.com/watch?v=$videoId',
  ];
}

/// Locates an ffmpeg binary: a copy in the app's tools folder first, then
/// PATH.
///
/// Returns null when neither exists. Callers then keep video downloads to a
/// progressive (single-file) stream and skip thumbnail embedding.
Future<String?> detectFfmpeg({String? toolsDirectory}) async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    return null;
  }
  if (toolsDirectory != null && toolsDirectory.isNotEmpty) {
    final name = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    try {
      final local = File(p.join(toolsDirectory, name));
      if (await local.exists()) return local.path;
    } catch (_) {
      // Fall through to the PATH lookup.
    }
  }
  try {
    final result = await Process.run(
      Platform.isWindows ? 'where' : 'which',
      ['ffmpeg'],
      runInShell: true,
    );
    if (result.exitCode != 0) return null;
    final out = result.stdout is String ? result.stdout as String : '';
    for (final line in out.split(RegExp(r'\r?\n'))) {
      final path = line.trim();
      if (path.isNotEmpty) return path;
    }
  } catch (_) {
    // No PATH lookup available; treat ffmpeg as missing.
  }
  return null;
}

/// `[download]  42.3% of 3.12MiB at 1.2MiB/s ETA 00:02` -> 42.3.
///
/// Returns null for every other line, including yt-dlp's "Destination:" and
/// "100% of ..." completion line (which *does* match; callers clamp it).
double? parseDownloadPercent(String line) {
  final match = RegExp(
    r'^\[download\]\s+(\d{1,3}(?:\.\d+)?)%',
  ).firstMatch(line.trim());
  if (match == null) return null;
  final value = double.tryParse(match.group(1)!);
  if (value == null) return null;
  return value.clamp(0, 100).toDouble();
}

class DownloadEngine {
  DownloadEngine({
    required this.repository,
    required String? Function() binary,
    List<String> Function()? jsArgs,
    DownloadProcessStarter? starter,
    this.hasFfmpeg = false,
    this.progressInterval = const Duration(milliseconds: 250),
    this.timeout = const Duration(minutes: 30),
  }) : _binary = binary,
       _jsArgs = jsArgs ?? (() => const <String>[]),
       _starter = starter ?? startDownloadProcess;

  final DownloadRepository repository;

  /// Whether an ffmpeg binary was found at startup. Video downloads use a
  /// merged stream and embed the cover when true; audio never needs it.
  final bool hasFfmpeg;

  /// Resolved lazily: the path can change after the user updates yt-dlp.
  final String? Function() _binary;

  /// JavaScript-runtime arguments (`--js-runtimes ...`) for yt-dlp.
  final List<String> Function() _jsArgs;

  final DownloadProcessStarter _starter;

  /// Progress lines arrive several times a second; the UI does not need every
  /// one. Stage changes are always published immediately.
  final Duration progressInterval;

  final Duration timeout;

  /// Observable snapshot. Listeners get a new immutable [DownloadState].
  final ValueNotifier<DownloadState> state = ValueNotifier(
    const DownloadState(),
  );

  final List<DownloadJob> _jobs = <DownloadJob>[];
  Map<String, DownloadedTrack> _tracks = <String, DownloadedTrack>{};

  bool _pumping = false;
  Completer<void>? _idleCompleter;
  DownloadProcess? _current;
  bool _disposed = false;
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);

  /// Completes when the queue has no queued jobs and no running process.
  /// Tests use it; the UI never needs to wait.
  Future<void> get idle {
    final completer = _idleCompleter;
    return completer == null ? Future<void>.value() : completer.future;
  }

  /// Reads the existing index. Safe to call once, at startup.
  Future<void> load() async {
    _tracks = await repository.readIndex();
    _emit();
  }

  void dispose() {
    _disposed = true;
    _current?.kill();
    state.dispose();
  }

  /// Queues [request]. No-ops when the same kind is already saved or already
  /// queued. A request for the other kind (audio after video) replaces the
  /// saved file.
  Future<void> enqueue(DownloadRequest request) async {
    final videoId = normalizeVideoId(request.videoId);
    if (videoId.isEmpty) return;
    final existing = _tracks[videoId];
    if (existing != null && existing.kind == request.kind) return;
    if (_jobs.any((job) => job.request.videoId == videoId && job.isActive)) {
      return;
    }
    _jobs.insert(0, DownloadJob(request: request.copyWith(videoId: videoId)));
    _emit();
    unawaited(_pump());
  }

  /// Puts a failed or cancelled job back at the front of the queue.
  ///
  /// The request is unchanged; only the row's stage, progress and message are
  /// reset. No-ops when the track is already saved or the job is still active,
  /// so a double tap cannot start two processes for one video.
  Future<void> retry(String videoId) async {
    final index = _jobs.indexWhere(
      (job) => job.request.videoId == videoId && !job.isActive,
    );
    if (index < 0) return;
    final job = _jobs[index];
    final existing = _tracks[videoId];
    if (existing != null && existing.kind == job.request.kind) return;
    _jobs.removeAt(index);
    _jobs.insert(
      0,
      job.copyWith(
        stage: DownloadStage.queued,
        progress: 0,
        clearMessage: true,
      ),
    );
    _emit();
    unawaited(_pump());
  }

  /// Stops [videoId] whether it is queued or running.
  Future<void> cancel(String videoId) async {
    final index = _jobs.indexWhere(
      (job) => job.request.videoId == videoId && job.isActive,
    );
    if (index < 0) return;
    final job = _jobs[index];
    _jobs[index] = job.copyWith(stage: DownloadStage.cancelled);
    _emit();
    if (job.stage == DownloadStage.running) {
      // The runner sees the cancelled stage after the process exits and
      // removes whatever was written.
      _current?.kill();
    }
  }

  /// Deletes a saved track: file, index entry and any finished job row.
  ///
  /// Deleting while the same id is downloading only cancels it; the file is
  /// still being written and cannot be removed on Windows.
  Future<void> delete(String videoId) async {
    if (_jobs.any((job) => job.request.videoId == videoId && job.isActive)) {
      await cancel(videoId);
      return;
    }
    final track = _tracks.remove(videoId);
    if (track != null) await repository.deleteFile(track);
    await repository.deleteFiles(videoId);
    try {
      await repository.writeIndex(_tracks);
    } catch (_) {
      // The in-memory map is already correct; a failed write is retried by
      // the next download.
    }
    _jobs.removeWhere((job) => job.request.videoId == videoId);
    _emit();
  }

  /// Removes completed/failed/cancelled rows from the queue view.
  void clearFinished() {
    _jobs.removeWhere((job) => !job.isActive);
    _emit();
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    final idle = _idleCompleter = Completer<void>();
    try {
      while (!_disposed) {
        final index = _jobs.indexWhere(
          (job) => job.stage == DownloadStage.queued,
        );
        if (index < 0) break;
        await _run(_jobs[index].request.videoId);
      }
    } finally {
      _pumping = false;
      if (!idle.isCompleted) idle.complete();
      if (identical(_idleCompleter, idle)) _idleCompleter = null;
    }
  }

  Future<void> _run(String videoId) async {
    final binary = _binary();
    if (binary == null) {
      _finish(
        videoId,
        DownloadStage.failed,
        message:
            'yt-dlp was not found. Open Settings → Tools → YouTube engine.',
      );
      return;
    }

    final request = _jobs
        .firstWhere((job) => job.request.videoId == videoId)
        .request;

    // Switching between audio and video reuses the same file prefix. Clear the
    // old copy first so the folder never holds two playable files for one id.
    final existing = _tracks[videoId];
    if (existing != null && existing.kind != request.kind) {
      _tracks.remove(videoId);
      await repository.deleteFiles(videoId);
      _emit();
    }

    _update(
      videoId,
      (job) => job.copyWith(
        stage: DownloadStage.running,
        progress: 0,
        clearMessage: true,
      ),
    );

    final DownloadProcess process;
    try {
      await repository.ensureDirectory();
      process = await _starter(
        binary,
        buildDownloadArguments(
          videoId: videoId,
          outputTemplate: p.join(repository.directory.path, '$videoId.%(ext)s'),
          jsArgs: _jsArgs(),
          kind: request.kind,
          quality: request.quality,
          hasFfmpeg: hasFfmpeg,
        ),
      );
    } catch (error) {
      _finish(
        videoId,
        DownloadStage.failed,
        message: 'Could not start yt-dlp: $error',
      );
      return;
    }

    _current = process;

    // A cancel can land while yt-dlp is still starting. The kill below is the
    // reason `cancel()` does not have to win a race with process startup.
    if (_jobs.any(
      (job) =>
          job.request.videoId == videoId &&
          job.stage == DownloadStage.cancelled,
    )) {
      process.kill();
    }

    var timedOut = false;

    final linesDone = Completer<void>();
    final subscription = process.lines.listen(
      (line) => _onLine(videoId, line),
      onError: (_) {
        if (!linesDone.isCompleted) linesDone.complete();
      },
      onDone: () {
        if (!linesDone.isCompleted) linesDone.complete();
      },
    );

    int code;
    try {
      code = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      timedOut = true;
      process.kill();
      code = -1;
    }
    // The process is gone, but its last buffered progress lines may still be
    // arriving. Wait briefly; a stuck pipe must not hang the whole queue.
    await linesDone.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {},
    );
    await subscription.cancel();
    _current = null;

    if (_disposed) return;

    final cancelled = _jobs.any(
      (job) =>
          job.request.videoId == videoId &&
          job.stage == DownloadStage.cancelled,
    );
    if (cancelled) {
      await repository.deleteFiles(videoId);
      return;
    }

    if (code != 0) {
      final stderr = (await process.stderrText).trim();
      await repository.deleteFiles(videoId);
      _finish(
        videoId,
        DownloadStage.failed,
        message: timedOut
            ? 'Download timed out.'
            : stderr.isEmpty
            ? 'yt-dlp exited with code $code.'
            : stderr.split(RegExp(r'\r?\n')).first,
      );
      return;
    }

    final file = await repository.findAudioFile(videoId);
    if (file == null) {
      _finish(
        videoId,
        DownloadStage.failed,
        message: request.kind == DownloadMediaKind.video
            ? 'yt-dlp finished but wrote no video file.'
            : 'yt-dlp finished but wrote no audio file.',
      );
      return;
    }

    final artwork = await repository.findArtworkFile(videoId);
    final track = DownloadedTrack(
      videoId: videoId,
      title: request.title.isEmpty ? videoId : request.title,
      uploader: request.uploader,
      duration: request.duration,
      thumbnailUrl: request.thumbnailUrl,
      artworkPath: artwork?.path,
      kind: request.kind,
      path: file.path,
      bytes: await file.length(),
      downloadedAt: DateTime.now(),
    );
    _tracks[videoId] = track;
    try {
      await repository.writeIndex(_tracks);
    } catch (_) {
      // The file is playable this session either way; the index is retried on
      // the next successful download.
    }
    _finish(videoId, DownloadStage.completed, progress: 1, bytes: track.bytes);
  }

  void _onLine(String videoId, String line) {
    final index = _jobs.indexWhere(
      (job) =>
          job.request.videoId == videoId && job.stage == DownloadStage.running,
    );
    if (index < 0) return;
    final job = _jobs[index];

    final percent = parseDownloadPercent(line);
    if (percent == null) {
      if (line.startsWith('ERROR:')) {
        _jobs[index] = job.copyWith(
          message: line.substring('ERROR:'.length).trim(),
        );
        _emit();
      }
      return;
    }

    _jobs[index] = job.copyWith(progress: percent / 100);
    final now = DateTime.now();
    if (percent >= 100 ||
        now.difference(_lastProgressEmit) >= progressInterval) {
      _lastProgressEmit = now;
      _emit();
    }
  }

  void _update(String videoId, DownloadJob Function(DownloadJob) change) {
    final index = _jobs.indexWhere((job) => job.request.videoId == videoId);
    if (index < 0) return;
    _jobs[index] = change(_jobs[index]);
    _emit();
  }

  void _finish(
    String videoId,
    DownloadStage stage, {
    double? progress,
    String? message,
    int? bytes,
  }) {
    _update(
      videoId,
      (job) => job.copyWith(
        stage: stage,
        progress: progress,
        message: message,
        bytes: bytes,
        clearMessage: message == null && stage != DownloadStage.failed,
      ),
    );
  }

  void _emit() {
    if (_disposed) return;
    state.value = DownloadState(
      jobs: List<DownloadJob>.unmodifiable(_jobs),
      tracks: Map<String, DownloadedTrack>.unmodifiable(_tracks),
    );
  }
}
