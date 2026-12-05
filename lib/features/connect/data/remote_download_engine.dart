/// Download engine for saving remote library tracks to local storage.
///
/// Pure Dart — no UI, no Riverpod. Uses the existing DownloadRepository for
/// persistence so offline tracks share the same `<app support>/downloads`
/// folder and index.json as YouTube downloads. Resume is supported via
/// `.part` files and Range headers.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../downloads/data/download_models.dart';
import '../../downloads/data/download_repository.dart';
import '../domain/connect_protocol.dart';

/// Result of a save-offline operation.
class RemoteSaveResult {
  const RemoteSaveResult({
    required this.success,
    this.track,
    this.error,
  });

  final bool success;
  final DownloadedTrack? track;
  final String? error;

  static RemoteSaveResult ok(DownloadedTrack track) =>
      RemoteSaveResult(success: true, track: track);
  static RemoteSaveResult fail(String error) =>
      RemoteSaveResult(success: false, error: error);
}

/// Progress callback for download updates.
typedef RemoteDownloadProgress = void Function(
  int trackId,
  double progress, // 0.0 .. 1.0
  int bytesWritten,
  int totalBytes,
);

/// Internal progress callback (without trackId since state knows it).
typedef _InternalProgressCallback = void Function(
  double progress,
  int bytesWritten,
  int totalBytes,
);

/// Engine for downloading remote library tracks for offline playback.
class RemoteDownloadEngine {
  RemoteDownloadEngine({
    required this.repository,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final DownloadRepository repository;
  final http.Client _httpClient;

  /// Currently active downloads, keyed by remote track id.
  final Map<int, _RemoteDownloadState> _activeDownloads = {};

  /// Notifier for progress updates.
  RemoteDownloadProgress? onProgress;

  /// Disposes the engine and cancels all active downloads.
  void dispose() {
    for (final state in _activeDownloads.values) {
      state.cancel();
    }
    _activeDownloads.clear();
    _httpClient.close();
  }

  /// Saves a remote track for offline playback.
  ///
  /// Downloads the audio file from the host's `/media/<token>/<trackId>` endpoint
  /// with Range support for resume. Also fetches and saves cover art.
  ///
  /// Never throws on network errors — returns a [RemoteSaveResult] with status.
  Future<RemoteSaveResult> saveRemoteTrackOffline({
    required ConnectLibraryItem item,
    required String token,
    required String host,
    required int port,
  }) async {
    // Validate inputs
    if (token.isEmpty || host.isEmpty || port < 1 || port > 65535) {
      return RemoteSaveResult.fail('Invalid connection parameters');
    }

    final trackId = item.id;
    final mediaUrl = 'http://$host:$port/media/$token/$trackId';
    final artworkUrl = '$mediaUrl/artwork';

    // Prepare file paths
    await repository.ensureDirectory();
    final extension = _extensionFromMimeType(item.mimeType);
    final baseName = 'remote_$trackId';
    final partPath = p.join(repository.directory.path, '$baseName.part');
    final finalPath = p.join(repository.directory.path, '$baseName.$extension');
    final artworkPath = p.join(repository.directory.path, '${baseName}_art.jpg');

    // Check if already downloaded
    final existingIndex = await repository.readIndex();
    final existingKey = baseName; // Use baseName (remote_$trackId) as index key to match filename prefix
    if (existingIndex.containsKey(existingKey)) {
      final existing = existingIndex[existingKey]!;
      if (await File(existing.path).exists()) {
        return RemoteSaveResult.ok(existing);
      }
    }

    // Check for existing .part file to resume
    int resumeOffset = 0;
    final partFile = File(partPath);
    if (await partFile.exists()) {
      try {
        resumeOffset = await partFile.length();
      } catch (_) {
        resumeOffset = 0;
      }
    }

    // Create download state
    final downloadState = _RemoteDownloadState(
      trackId: trackId,
      item: item,
      partPath: partPath,
      finalPath: finalPath,
      artworkPath: artworkPath,
      resumeOffset: resumeOffset,
      onProgress: (progress, bytesWritten, totalBytes) {
        this.onProgress?.call(trackId, progress, bytesWritten, totalBytes);
      },
    );
    _activeDownloads[trackId] = downloadState;

    try {
      // Download audio file
      final audioResult = await _downloadAudio(
        mediaUrl: mediaUrl,
        state: downloadState,
      );

      if (!audioResult.success) {
        return audioResult;
      }

      // Download artwork (best effort — don't fail the whole operation)
      await _downloadArtwork(artworkUrl: artworkUrl, artworkPath: artworkPath);

      // Create DownloadedTrack entry
      final file = File(finalPath);
      final bytes = await file.length();
      final track = DownloadedTrack(
        videoId: existingKey, // Use baseName (remote_$trackId) as the key to match filename prefix
        title: item.title,
        uploader: item.artist,
        duration: Duration(milliseconds: item.durationMs),
        thumbnailUrl: await File(artworkPath).exists() ? Uri.file(artworkPath).toString() : null,
        path: finalPath,
        bytes: bytes,
        downloadedAt: DateTime.now(),
      );

      // Write to index
      final updatedIndex = Map<String, DownloadedTrack>.from(existingIndex);
      updatedIndex[existingKey] = track;
      await repository.writeIndex(updatedIndex);

      // Clean up .part file
      if (await partFile.exists()) {
        await partFile.delete();
      }

      return RemoteSaveResult.ok(track);
    } finally {
      _activeDownloads.remove(trackId);
    }
  }

  /// Cancels an in-progress download for [trackId].
  Future<void> cancel(int trackId) async {
    final state = _activeDownloads[trackId];
    if (state != null) {
      state.cancel();
      _activeDownloads.remove(trackId);
    }
  }

  /// Deletes a saved remote track.
  Future<void> delete(int trackId) async {
    final key = 'remote_$trackId';
    final index = await repository.readIndex();
    final track = index[key];
    if (track != null) {
      await repository.deleteFile(track);
      await repository.deleteFiles(key);
      index.remove(key);
      await repository.writeIndex(index);
    }
  }

  /// Checks if a remote track is already saved offline.
  Future<bool> isSaved(int trackId) async {
    final index = await repository.readIndex();
    final key = 'remote_$trackId';
    final track = index[key];
    if (track == null) return false;
    return await File(track.path).exists();
  }

  /// Gets the local file path for a saved remote track, if available.
  Future<String?> getLocalPath(int trackId) async {
    final index = await repository.readIndex();
    final key = 'remote_$trackId';
    final track = index[key];
    if (track == null) return null;
    if (await File(track.path).exists()) return track.path;
    return null;
  }

  /// Downloads the audio file with Range header support for resume.
  Future<RemoteSaveResult> _downloadAudio({
    required String mediaUrl,
    required _RemoteDownloadState state,
  }) async {
    try {
      final request = http.Request('GET', Uri.parse(mediaUrl));
      if (state.resumeOffset > 0) {
        request.headers['Range'] = 'bytes=${state.resumeOffset}-';
      }
      final streamedResponse = await _httpClient.send(request);

      // Handle HTTP errors
      if (streamedResponse.statusCode == 404) {
        return RemoteSaveResult.fail('Track not found on host (404)');
      }
      if (streamedResponse.statusCode == 403) {
        return RemoteSaveResult.fail('Access denied (403) — token may have expired');
      }
      if (streamedResponse.statusCode == 416) {
        // Range not satisfiable — file may be complete or corrupted
        // Try without range header
        return await _downloadAudio(mediaUrl: mediaUrl, state: state.copyWithResumeOffset(0));
      }
      if (streamedResponse.statusCode < 200 || streamedResponse.statusCode >= 300) {
        return RemoteSaveResult.fail('Server error: ${streamedResponse.statusCode}');
      }

      // Get total size from Content-Range or Content-Length
      int totalBytes = state.resumeOffset;
      final contentRange = streamedResponse.headers['content-range'];
      if (contentRange != null) {
        // Format: bytes start-end/total
        final match = RegExp(r'bytes \d+-(\d+)/(\d+)').firstMatch(contentRange);
        if (match != null) {
          totalBytes = int.tryParse(match.group(2)!) ?? totalBytes;
        }
      } else {
        final contentLength = streamedResponse.headers['content-length'];
        if (contentLength != null) {
          totalBytes = state.resumeOffset + int.tryParse(contentLength)!;
        }
      }

      state.totalBytes = totalBytes;

      // Open part file for appending
      final partFile = File(state.partPath);
      final sink = partFile.openWrite(mode: FileMode.append);

      int bytesWritten = state.resumeOffset;
      await for (final chunk in streamedResponse.stream) {
        if (state.isCancelled) {
          await sink.close();
          return RemoteSaveResult.fail('Cancelled');
        }
        sink.add(chunk);
        bytesWritten += chunk.length;
        final progress = totalBytes > 0 ? bytesWritten / totalBytes : 0.0;
        state.onProgress.call(progress.clamp(0.0, 1.0), bytesWritten, totalBytes);
      }

      await sink.flush();
      await sink.close();

      // Move .part to final file
      await partFile.rename(state.finalPath);

      return const RemoteSaveResult(success: true);
    } on SocketException catch (e) {
      return RemoteSaveResult.fail('Network error: ${e.message}');
    } on HttpException catch (e) {
      return RemoteSaveResult.fail('HTTP error: ${e.message}');
    } on FormatException catch (e) {
      return RemoteSaveResult.fail('Invalid response: ${e.message}');
    } catch (e) {
      return RemoteSaveResult.fail('Download failed: $e');
    }
  }

  /// Downloads artwork (best effort).
  Future<void> _downloadArtwork({
    required String artworkUrl,
    required String artworkPath,
  }) async {
    try {
      final request = http.Request('GET', Uri.parse(artworkUrl));
      final streamedResponse = await _httpClient.send(request);

      if (streamedResponse.statusCode == 200) {
        final file = File(artworkPath);
        final sink = file.openWrite();
        await for (final chunk in streamedResponse.stream) {
          sink.add(chunk);
        }
        await sink.flush();
        await sink.close();
      }
    } catch (_) {
      // Artwork is optional — ignore failures
    }
  }

  /// Determines file extension from MIME type.
  String _extensionFromMimeType(String mimeType) {
    final lower = mimeType.toLowerCase();
    if (lower.contains('mp4') || lower.contains('m4a') || lower.contains('aac')) {
      return 'm4a';
    }
    if (lower.contains('webm') || lower.contains('opus')) {
      return 'webm';
    }
    if (lower.contains('mpeg') || lower.contains('mp3')) {
      return 'mp3';
    }
    if (lower.contains('flac')) {
      return 'flac';
    }
    if (lower.contains('ogg')) {
      return 'ogg';
    }
    if (lower.contains('wav')) {
      return 'wav';
    }
    return 'm4a'; // default
  }
}

/// Internal state for a single remote download.
class _RemoteDownloadState {
  _RemoteDownloadState({
    required this.trackId,
    required this.item,
    required this.partPath,
    required this.finalPath,
    required this.artworkPath,
    required int resumeOffset,
    required this.onProgress,
  }) : _resumeOffset = resumeOffset;

  final int trackId;
  final ConnectLibraryItem item;
  final String partPath;
  final String finalPath;
  final String artworkPath;
  final _InternalProgressCallback onProgress;

  final int _resumeOffset;
  int totalBytes = 0;
  bool _cancelled = false;

  int get resumeOffset => _resumeOffset;
  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  _RemoteDownloadState copyWithResumeOffset(int offset) {
    return _RemoteDownloadState(
      trackId: trackId,
      item: item,
      partPath: partPath,
      finalPath: finalPath,
      artworkPath: artworkPath,
      resumeOffset: offset,
      onProgress: onProgress,
    );
  }
}