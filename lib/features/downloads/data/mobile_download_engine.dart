/// Mobile YouTube audio download engine using yt_extractor + native foreground service.
///
/// Design follows BitChord's downloader: sequential ~2 MiB Range chunks,
/// resume via .part files, 403 re-resolve once, free-space check, orphan cleanup,
/// and opt-in gate. The actual HTTP Range downloading runs in a Kotlin
/// foreground service so it survives app backgrounding. Dart manages the queue,
/// resolves streams via yt_extractor, and communicates with the service via
/// MethodChannel. No yt-dlp, no ffmpeg — the raw audio stream is saved as-is.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../../core/db/app_settings_store.dart';
import '../../streaming/stream_models.dart';
import '../../streaming/stream_resolver.dart';
import '../data/download_models.dart';
import '../data/download_repository.dart';

/// MethodChannel name for download service communication.
const String _downloadChannelName = 'spotilark/download';

/// Default User-Agent used when yt_extractor doesn't supply headers.
const String _defaultUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

/// Exception for download-specific errors the UI can surface.
class MobileDownloadException implements Exception {
  const MobileDownloadException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() {
    final suffix = cause == null ? '' : ' ($cause)';
    return 'MobileDownloadException: $message$suffix';
  }
}

/// Selects the best audio-only stream for downloading.
///
/// Prefers m4a/AAC (widely playable), falls back to highest-bitrate opus/webm.
MediaStream? selectBestAudioStream(List<MediaStream> streams) {
  if (streams.isEmpty) return null;

  // First pass: m4a/AAC streams (preferred container).
  final m4aStreams = streams.where((s) {
    final mime = (s.mimeType ?? '').toLowerCase();
    final codecStr = (s.codec ?? '').toLowerCase();
    return mime.contains('mp4') || mime.contains('m4a') || mime.contains('aac') ||
           codecStr.contains('mp4a') || codecStr.contains('aac');
  }).toList();

  if (m4aStreams.isNotEmpty) {
    m4aStreams.sort((a, b) => b.bitrateKbps.compareTo(a.bitrateKbps));
    return m4aStreams.first;
  }

  // Second pass: opus/webm streams.
  final opusStreams = streams.where((s) {
    final mime = (s.mimeType ?? '').toLowerCase();
    final codecStr = (s.codec ?? '').toLowerCase();
    return mime.contains('webm') || mime.contains('opus') || codecStr.contains('opus');
  }).toList();

  if (opusStreams.isNotEmpty) {
    opusStreams.sort((a, b) => b.bitrateKbps.compareTo(a.bitrateKbps));
    return opusStreams.first;
  }

  // Fallback: highest bitrate overall.
  streams.sort((a, b) => b.bitrateKbps.compareTo(a.bitrateKbps));
  return streams.first;
}

/// Extension to determine file extension from stream format/codec.
extension MediaStreamDownloadExt on MediaStream {
  String get preferredExtension {
    final mime = (mimeType ?? '').toLowerCase();
    final codecStr = (codec ?? '').toLowerCase();
    if (mime.contains('mp4') || mime.contains('m4a') || mime.contains('aac') ||
        codecStr.contains('mp4a') || codecStr.contains('aac')) {
      return 'm4a';
    }
    if (mime.contains('webm') || mime.contains('opus') || codecStr.contains('opus')) {
      return 'webm';
    }
    return 'm4a'; // default
  }

  Map<String, String> get downloadHeaders {
    // yt_extractor's AudioStream does not expose headers. YouTube signed URLs
    // normally work with just a browser-like User-Agent. If 403, we re-resolve.
    return {'User-Agent': _defaultUserAgent};
  }
}

/// State for a download currently running in the native service.
class _NativeDownloadState {
  _NativeDownloadState({
    required this.videoId,
    required this.request,
    required this.finalPath,
    required this.totalBytes,
    this.completer,
  });

  final String videoId;
  final DownloadRequest request;
  final String finalPath;
  int totalBytes; // Non-final so we can update on re-resolve
  final Completer<void>? completer;
  int bytesWritten = 0;
  double progress = 0.0;
  bool hasRetried403 = false;
}

/// The mobile download engine: sequential queue, native Range-chunk downloads.
class MobileDownloadEngine {
  MobileDownloadEngine({
    required this.repository,
    required this.streamResolver,
    required this.settingsStore,
    this.progressInterval = const Duration(milliseconds: 250),
  });

  final DownloadRepository repository;
  final StreamResolver streamResolver;
  final AppSettingsStore settingsStore;
  final Duration progressInterval;

  final List<DownloadJob> _jobs = <DownloadJob>[];
  Map<String, DownloadedTrack> _tracks = <String, DownloadedTrack>{};
  bool _pumping = false;
  Completer<void>? _idleCompleter;
  bool _disposed = false;
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);

  /// Currently active native download (one at a time).
  _NativeDownloadState? _currentNativeDownload;

  /// MethodChannel for communicating with the Kotlin DownloadService.
  final MethodChannel _channel = const MethodChannel(_downloadChannelName);

  /// Stream subscription for progress updates from the native service.
  StreamSubscription<dynamic>? _progressSubscription;

  /// Opt-in key in app_settings.
  static const optInKey = 'downloads.mobile_opt_in';

  /// Observable snapshot. Listeners get a new immutable [DownloadState].
  final ValueNotifier<DownloadState> state = ValueNotifier(const DownloadState());

  /// Completes when the queue has no queued jobs and no running download.
  Future<void> get idle {
    final completer = _idleCompleter;
    return completer == null ? Future<void>.value() : completer.future;
  }

  /// Reads the existing index and cleans orphan .part files. Safe to call once at startup.
  Future<void> load() async {
    _tracks = await repository.readIndex();
    await _cleanOrphanPartFiles();
    _listenForNativeProgress();
    _emit();
  }

  void dispose() {
    _disposed = true;
    _progressSubscription?.cancel();
    _cancelCurrentNativeDownload();
    state.dispose();
  }

  /// Sets up the listener for progress events from the native service.
  void _listenForNativeProgress() {
    _progressSubscription?.cancel();
    _channel.setMethodCallHandler(_handleNativeCall);
    // The MethodChannel doesn't expose a stream of incoming calls directly.
    // Progress/error/complete come as method calls TO Dart, handled by the handler above.
    // We don't need to listen to a stream; the handler is called for each call.
  }

  /// Handles incoming method calls from the native DownloadService.
  Future<dynamic> _handleNativeCall(MethodCall call) async {
    final native = _currentNativeDownload;
    if (native == null) return null;

    switch (call.method) {
      case 'progress':
        final progress = (call.arguments['progress'] as num?)?.toDouble() ?? 0.0;
        final bytesWritten = (call.arguments['bytesWritten'] as num?)?.toInt() ?? 0;
        native.bytesWritten = bytesWritten;
        native.progress = progress.clamp(0.0, 1.0);
        _update(
          native.videoId,
          (job) => job.copyWith(
            progress: native.progress,
            bytes: bytesWritten,
          ),
        );
        final now = DateTime.now();
        if (native.progress >= 1.0 ||
            now.difference(_lastProgressEmit) >= progressInterval) {
          _lastProgressEmit = now;
          _emit();
        }
        break;

      case 'complete':
        await _onNativeComplete(native, success: true, message: null);
        break;

      case 'error':
        final message = call.arguments['message'] as String? ?? 'Unknown error';
        // Check if it's a 403 error that we can retry by re-resolving.
        if (message.contains('403') && !native.hasRetried403) {
          native.hasRetried403 = true;
          unawaited(_retryWithFreshUrl(native));
        } else {
          await _onNativeComplete(native, success: false, message: message);
        }
        break;

      default:
        // Ignore unknown calls.
        break;
    }
    return null;
  }

  /// Retries the current download with a fresh URL after a 403 error.
  Future<void> _retryWithFreshUrl(_NativeDownloadState native) async {
    final videoId = native.videoId;
    _update(
      videoId,
      (job) => job.copyWith(
        message: 'URL expired, refreshing…',
        progress: native.progress,
        bytes: native.bytesWritten,
      ),
    );

    try {
      // Force a fresh extraction (bypass cache).
      final extraction = await streamResolver.extractionFor(videoId, forceRefresh: true);
      final audioStream = selectBestAudioStream(extraction.audioStreams);
      if (audioStream == null) {
        _finish(
          videoId,
          DownloadStage.failed,
          message: 'No playable audio stream found after re-resolve.',
        );
        _currentNativeDownload = null;
        native.completer?.complete();
        unawaited(_pump());
        return;
      }

      final url = audioStream.url;
      final headers = audioStream.downloadHeaders;
      final totalBytes = audioStream.bitrateKbps > 0
          ? (audioStream.bitrateKbps * 125 * extraction.duration.inSeconds) // kbps * 125 = bytes/sec
          : 0;

      // Resume from where we left off (the .part file already has the bytes).
      final resumeOffset = native.bytesWritten;

      // Start the native download again with the new URL.
      try {
        await _channel.invokeMethod('startDownload', {
          'videoId': videoId,
          'url': url,
          'headers': headers,
          'destPath': native.finalPath,
          'title': native.request.title.isEmpty ? videoId : native.request.title,
          'totalBytes': totalBytes,
          'resumeOffset': resumeOffset,
        });
        // Update the native state with new totalBytes.
        native.totalBytes = totalBytes;
      } on PlatformException catch (e) {
        _finish(
          videoId,
          DownloadStage.failed,
          message: 'Failed to restart native download: ${e.message}',
        );
        _currentNativeDownload = null;
        native.completer?.complete();
        unawaited(_pump());
      }
    } catch (error) {
      _finish(
        videoId,
        DownloadStage.failed,
        message: 'Re-resolve failed: $error',
      );
      _currentNativeDownload = null;
      native.completer?.complete();
      unawaited(_pump());
    }
  }

  /// Called when the native service reports completion (success or failure).
  Future<void> _onNativeComplete(
    _NativeDownloadState native, {
    required bool success,
    String? message,
  }) async {
    final videoId = native.videoId;

    if (success) {
      // Verify the final file exists.
      final file = File(native.finalPath);
      if (!await file.exists()) {
        _finish(
          videoId,
          DownloadStage.failed,
          message: 'Native download completed but file not found.',
        );
      } else {
        final bytes = await file.length();
        final track = DownloadedTrack(
          videoId: videoId,
          title: native.request.title.isEmpty ? videoId : native.request.title,
          uploader: native.request.uploader,
          duration: native.request.duration,
          thumbnailUrl: native.request.thumbnailUrl,
          path: native.finalPath,
          bytes: bytes,
          downloadedAt: DateTime.now(),
        );
        _tracks[videoId] = track;
        try {
          await repository.writeIndex(_tracks);
        } catch (_) {
          // Index retry on next download.
        }
        _finish(videoId, DownloadStage.completed, progress: 1, bytes: bytes);
      }
    } else {
      _finish(
        videoId,
        DownloadStage.failed,
        message: message,
      );
    }

    _currentNativeDownload = null;
    native.completer?.complete();
    unawaited(_pump());
  }

  /// Whether the user has opted in to mobile YouTube downloads.
  Future<bool> get hasOptIn async {
    final value = await settingsStore.get(optInKey);
    return value == '1';
  }

  /// Sets the opt-in choice (persisted).
  Future<void> setOptIn(bool value) async {
    await settingsStore.set(optInKey, value ? '1' : '0');
  }

  /// Queues [request]. No-ops when already saved or already queued.
  Future<void> enqueue(DownloadRequest request) async {
    if (!await hasOptIn) {
      throw const MobileDownloadException(
        'Mobile YouTube downloads require opt-in. '
        'Open Settings → Downloads to enable.',
      );
    }

    final videoId = normalizeVideoId(request.videoId);
    if (videoId.isEmpty) return;
    if (_tracks.containsKey(videoId)) return;
    if (_jobs.any((job) => job.request.videoId == videoId && job.isActive)) {
      return;
    }
    _jobs.insert(0, DownloadJob(request: request.copyWith(videoId: videoId)));
    _emit();
    unawaited(_pump());
  }

  /// Re-queues a failed or cancelled download.
  Future<void> retry(String videoId) async {
    if (!await hasOptIn) {
      throw const MobileDownloadException(
        'Mobile YouTube downloads require opt-in.',
      );
    }
    if (_tracks.containsKey(videoId)) return;
    final index = _jobs.indexWhere(
      (job) => job.request.videoId == videoId && !job.isActive,
    );
    if (index < 0) return;
    final job = _jobs.removeAt(index);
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

    // If it's the currently running native download, cancel it.
    if (_currentNativeDownload?.videoId == videoId) {
      await _cancelCurrentNativeDownload();
    }
  }

  /// Deletes a saved track: file, index entry and any finished job row.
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
      // Index retry on next download.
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
    _update(
      videoId,
      (job) => job.copyWith(
        stage: DownloadStage.running,
        progress: 0,
        clearMessage: true,
      ),
    );

    // Resolve stream info and pick best audio stream.
    final extraction = await _extractStreamInfo(videoId);
    final audioStream = selectBestAudioStream(extraction.audioStreams);
    if (audioStream == null) {
      _finish(
        videoId,
        DownloadStage.failed,
        message: 'No playable audio stream found.',
      );
      return;
    }

    // Check free space before starting (best effort).
    await _checkFreeSpace(videoId);

    final url = audioStream.url;
    final headers = audioStream.downloadHeaders;
    final totalBytes = audioStream.bitrateKbps > 0
        ? (audioStream.bitrateKbps * 125 * extraction.duration.inSeconds) // kbps * 125 = bytes/sec
        : 0;
    final finalPath = _finalPathFor(videoId, audioStream);
    final partFile = _partFileFor(videoId);

    // Ensure parent directory exists.
    await File(partFile).parent.create(recursive: true);

    // Get resume offset from existing .part file.
    final resumeOffset = await _getResumeOffset(partFile);

    // Start the native foreground service download.
    final completer = Completer<void>();
    _currentNativeDownload = _NativeDownloadState(
      videoId: videoId,
      request: _jobs.firstWhere((j) => j.request.videoId == videoId).request,
      finalPath: finalPath,
      totalBytes: totalBytes,
      completer: completer,
    );

    try {
      await _channel.invokeMethod('startDownload', {
        'videoId': videoId,
        'url': url,
        'headers': headers,
        'destPath': finalPath,
        'title': _currentNativeDownload!.request.title.isEmpty
            ? videoId
            : _currentNativeDownload!.request.title,
        'totalBytes': totalBytes,
        'resumeOffset': resumeOffset,
      });
    } on PlatformException catch (e) {
      _finish(
        videoId,
        DownloadStage.failed,
        message: 'Failed to start native download: ${e.message}',
      );
      _currentNativeDownload = null;
      return;
    }

    // Wait for the native download to complete.
    await completer.future;
  }

  Future<MediaExtraction> _extractStreamInfo(String videoId,
      {bool forceRefresh = false}) async {
    try {
      return await streamResolver.extractionFor(videoId, forceRefresh: forceRefresh);
    } on StreamResolutionException {
      rethrow;
    } catch (error) {
      throw MobileDownloadException('Could not resolve YouTube video $videoId.', error);
    }
  }

  /// Cancels the currently running native download.
  Future<void> _cancelCurrentNativeDownload() async {
    if (_currentNativeDownload == null) return;
    try {
      await _channel.invokeMethod('cancelDownload');
    } catch (_) {
      // Ignore channel errors; the service will stop itself.
    }
    _currentNativeDownload?.completer?.complete();
    _currentNativeDownload = null;
  }

  /// Returns the byte offset to resume from (size of existing .part file).
  Future<int> _getResumeOffset(String partFile) async {
    final file = File(partFile);
    if (!await file.exists()) return 0;
    try {
      return await file.length();
    } catch (_) {
      return 0;
    }
  }

  String _partFileFor(String videoId) {
    return p.join(repository.directory.path, '$videoId.part');
  }

  String _finalPathFor(String videoId, MediaStream stream) {
    return p.join(repository.directory.path, '$videoId.${stream.preferredExtension}');
  }

  /// Best-effort free space check. On Android, attempts a small write to verify.
  Future<void> _checkFreeSpace(String videoId) async {
    try {
      final dir = repository.directory;
      await dir.create(recursive: true);
      // Try a tiny test write; if it fails, we'll surface the error during download.
      final testFile = File(p.join(dir.path, '.space_check_$videoId'));
      await testFile.writeAsBytes([0]);
      await testFile.delete();
    } catch (_) {
      // Ignore; the real download will fail with a clear error.
    }
  }

  /// Removes .part files for videoIds not in the queue or index.
  Future<void> _cleanOrphanPartFiles() async {
    try {
      if (!await repository.directory.exists()) return;
      final knownIds = <String>{..._tracks.keys};
      for (final job in _jobs) {
        if (job.isActive) knownIds.add(job.request.videoId);
      }
      await for (final entity in repository.directory.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.endsWith('.part')) continue;
        final videoId = name.substring(0, name.length - 5);
        if (!knownIds.contains(videoId)) {
          try {
            await entity.delete();
          } catch (_) {
            // Best effort.
          }
        }
      }
    } catch (_) {
      // Housekeeping never breaks the feature.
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
