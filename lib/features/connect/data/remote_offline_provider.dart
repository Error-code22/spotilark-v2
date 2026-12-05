/// Riverpod provider for remote library offline downloads.
///
/// Tracks which remote track IDs are saved locally and exposes download progress.
/// Uses the existing DownloadRepository so offline tracks share the same
/// `<app support>/downloads` folder and index.json as YouTube downloads.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../downloads/data/download_models.dart';
import '../../downloads/data/download_repository.dart';
import '../data/remote_download_engine.dart';
import '../domain/connect_protocol.dart';

/// Notifier for remote offline download state.
class RemoteOfflineNotifier extends Notifier<RemoteOfflineState> {
  RemoteDownloadEngine? _engine;
  late final Future<RemoteDownloadEngine?> _ready;
  StreamSubscription<void>? _indexSubscription;

  @override
  RemoteOfflineState build() {
    _ready = _createEngine();
    ref.onDispose(_dispose);
    return const RemoteOfflineState();
  }

  Future<RemoteDownloadEngine?> _createEngine() async {
    Directory appData;
    try {
      appData = await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
    final downloadsDir = Directory(p.join(appData.path, 'downloads'));
    final repository = DownloadRepository(downloadsDir);
    final engine = RemoteDownloadEngine(repository: repository);
    await engine.repository.ensureDirectory();

    // Load initial index
    final index = await repository.readIndex();
    final savedIds = <int>{};
    for (final entry in index.entries) {
      if (entry.key.startsWith('remote_')) {
        final idStr = entry.key.substring(7);
        final id = int.tryParse(idStr);
        if (id != null && await File(entry.value.path).exists()) {
          savedIds.add(id);
        }
      }
    }

    if (!ref.mounted) {
      engine.dispose();
      return null;
    }
    _engine = engine;
    // Wire up progress callback from engine to notifier
    engine.onProgress = (trackId, progress, bytesWritten, totalBytes) {
      updateProgress(trackId, progress, bytesWritten, totalBytes);
    };
    state = state.copyWith(savedTrackIds: savedIds);

    // Watch for index changes by polling (simple approach; could use a file watcher)
    _indexSubscription = Stream.periodic(const Duration(seconds: 2)).listen((_) {
      _refreshSavedIds();
    });

    return engine;
  }

  Future<void> _refreshSavedIds() async {
    final engine = await _ready;
    if (engine == null) return;
    final index = await engine.repository.readIndex();
    final savedIds = <int>{};
    for (final entry in index.entries) {
      if (entry.key.startsWith('remote_')) {
        final idStr = entry.key.substring(7);
        final id = int.tryParse(idStr);
        if (id != null && await File(entry.value.path).exists()) {
          savedIds.add(id);
        }
      }
    }
    if (ref.mounted && !_setEquals(state.savedTrackIds, savedIds)) {
      state = state.copyWith(savedTrackIds: savedIds);
    }
  }

  bool _setEquals(Set<int> a, Set<int> b) {
    if (a.length != b.length) return false;
    return a.containsAll(b);
  }

  Future<void> _dispose() async {
    await _indexSubscription?.cancel();
    final engine = _engine;
    if (engine != null) {
      engine.dispose();
      _engine = null;
    }
  }

  /// Saves a remote track for offline playback.
  Future<RemoteSaveResult> saveTrack({
    required ConnectLibraryItem item,
    required String token,
    required String host,
    required int port,
  }) async {
    final engine = await _ready;
    if (engine == null) {
      return RemoteSaveResult.fail('Offline downloads unavailable on this device');
    }

    final trackId = item.id;

    // Update progress state
    state = state.copyWith(
      progress: {...state.progress, trackId: 0.0},
      activeDownloads: {...state.activeDownloads, trackId},
    );

    final result = await engine.saveRemoteTrackOffline(
      item: item,
      token: token,
      host: host,
      port: port,
    );

    if (result.success && result.track != null) {
      state = state.copyWith(
        savedTrackIds: {...state.savedTrackIds, trackId},
        progress: {...state.progress, trackId: 1.0},
        activeDownloads: {...state.activeDownloads}..remove(trackId),
      );
    } else {
      state = state.copyWith(
        progress: {...state.progress}..remove(trackId),
        activeDownloads: {...state.activeDownloads}..remove(trackId),
      );
    }

    return result;
  }

  /// Cancels an in-progress download.
  Future<void> cancel(int trackId) async {
    final engine = await _ready;
    if (engine != null) {
      await engine.cancel(trackId);
    }
    state = state.copyWith(
      progress: {...state.progress}..remove(trackId),
      activeDownloads: {...state.activeDownloads}..remove(trackId),
    );
  }

  /// Deletes a saved remote track.
  Future<void> delete(int trackId) async {
    final engine = await _ready;
    if (engine != null) {
      await engine.delete(trackId);
    }
    state = state.copyWith(
      savedTrackIds: {...state.savedTrackIds}..remove(trackId),
      progress: {...state.progress}..remove(trackId),
    );
  }

  /// Gets the local file path for a saved remote track.
  Future<String?> getLocalPath(int trackId) async {
    final engine = await _ready;
    if (engine == null) return null;
    return engine.getLocalPath(trackId);
  }

  /// Checks if a remote track is saved offline.
  Future<bool> isSaved(int trackId) async {
    final engine = await _ready;
    if (engine == null) return false;
    return engine.isSaved(trackId);
  }

  /// Gets the full [DownloadedTrack] for a saved remote track, including local artwork path.
  Future<DownloadedTrack?> getDownloadedTrack(int trackId) async {
    final engine = await _ready;
    if (engine == null) return null;
    final index = await engine.repository.readIndex();
    final key = 'remote_$trackId';
    return index[key];
  }

  /// Updates download progress for a track (called by engine via callback).
  void updateProgress(int trackId, double progress, int bytesWritten, int totalBytes) {
    if (!ref.mounted) return;
    state = state.copyWith(
      progress: {...state.progress, trackId: progress.clamp(0.0, 1.0)},
      bytesWritten: {...state.bytesWritten, trackId: bytesWritten},
      totalBytes: {...state.totalBytes, trackId: totalBytes},
    );
  }
}

/// Immutable state for remote offline downloads.
class RemoteOfflineState {
  const RemoteOfflineState({
    this.savedTrackIds = const <int>{},
    this.progress = const <int, double>{},
    this.bytesWritten = const <int, int>{},
    this.totalBytes = const <int, int>{},
    this.activeDownloads = const <int>{},
  });

  /// Set of remote track IDs that are saved and available offline.
  final Set<int> savedTrackIds;

  /// Download progress for each active track (0.0 .. 1.0).
  final Map<int, double> progress;

  /// Bytes written so far for each active track.
  final Map<int, int> bytesWritten;

  /// Total bytes for each active track.
  final Map<int, int> totalBytes;

  /// Set of track IDs currently being downloaded.
  final Set<int> activeDownloads;

  /// Whether [trackId] is saved offline.
  bool isSaved(int trackId) => savedTrackIds.contains(trackId);

  /// Whether [trackId] is currently downloading.
  bool isDownloading(int trackId) => activeDownloads.contains(trackId);

  /// Download progress for [trackId] (0.0 .. 1.0), or null if not downloading.
  double? getProgress(int trackId) => progress[trackId];

  RemoteOfflineState copyWith({
    Set<int>? savedTrackIds,
    Map<int, double>? progress,
    Map<int, int>? bytesWritten,
    Map<int, int>? totalBytes,
    Set<int>? activeDownloads,
  }) {
    return RemoteOfflineState(
      savedTrackIds: savedTrackIds ?? this.savedTrackIds,
      progress: progress ?? this.progress,
      bytesWritten: bytesWritten ?? this.bytesWritten,
      totalBytes: totalBytes ?? this.totalBytes,
      activeDownloads: activeDownloads ?? this.activeDownloads,
    );
  }
}

/// Provider for the remote offline download notifier.
final remoteOfflineProvider =
    NotifierProvider<RemoteOfflineNotifier, RemoteOfflineState>(
  RemoteOfflineNotifier.new,
);

/// Provider for the RemoteDownloadEngine (for advanced use cases).
final remoteDownloadEngineProvider = Provider<Future<RemoteDownloadEngine?>>((ref) {
  return ref.read(remoteOfflineProvider.notifier)._ready;
});