/// Riverpod wiring for downloads.
///
/// The engine is created lazily because the app-data folder is async, the same
/// pattern as the album-art cache and the yt-dlp locator. Until it lands the
/// state is empty; the first queued download awaits initialization.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../streaming/js_runtime.dart';
import '../../streaming/streaming_providers.dart';
import 'download_engine.dart';
import 'download_models.dart';
import 'download_repository.dart';

/// Downloads are desktop-only in this build.
///
/// Android reads YouTube through NewPipe (`yt_extractor`), which exposes
/// search and stream info but no download API, so there is no extractor to
/// drive there. The row stays absent rather than promising a button that
/// cannot work.
///
/// Deliberately platform-only: checking for a yt-dlp binary would initialize
/// the settings database just to render a menu row. A missing binary is
/// reported instead when the download starts, with a pointer to the Tools
/// screen.
final downloadsSupportedProvider = Provider<bool>((ref) {
  return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
});

final downloadManagerProvider =
    NotifierProvider<DownloadManager, DownloadState>(DownloadManager.new);

/// Thin Riverpod face over [DownloadEngine].
class DownloadManager extends Notifier<DownloadState> {
  DownloadEngine? _engine;
  late final Future<DownloadEngine?> _ready;

  /// Folder name under app support; also what the Downloads screen calls it.
  static const folderName = 'downloads';

  @override
  DownloadState build() {
    _ready = _createEngine();
    ref.onDispose(_dispose);
    return const DownloadState();
  }

  DownloadEngine? get engine => _engine;

  Future<DownloadEngine?> _createEngine() async {
    final Directory appData;
    try {
      appData = await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
    final toolsDir = p.join(appData.path, 'tools');
    // A download can be the first yt-dlp call, so make sure a JS runtime
    // exists here too; extraction normally installs it first.
    await ensureJsRuntime(
      toolsDirectory: toolsDir,
      ytDlpBinary: ref.read(ytDlpBinaryProvider)?.path,
    );
    final runtime = JsRuntime(toolsDirectory: toolsDir);
    final engine = DownloadEngine(
      repository: DownloadRepository(
        Directory(p.join(appData.path, folderName)),
      ),
      binary: () => ref.read(ytDlpBinaryProvider)?.path,
      jsArgs: () => runtime.args(
        ytDlpBinary: ref.read(ytDlpBinaryProvider)?.path,
      ),
    );
    if (!ref.mounted) {
      engine.dispose();
      return null;
    }
    _engine = engine;
    engine.state.addListener(_sync);
    await engine.load();
    _sync();
    return engine;
  }

  void _sync() {
    if (!ref.mounted) return;
    final engine = _engine;
    if (engine == null) return;
    state = engine.state.value;
  }

  void _dispose() {
    final engine = _engine;
    if (engine == null) return;
    engine.state.removeListener(_sync);
    engine.dispose();
    _engine = null;
  }

  Future<void> download(DownloadRequest request) async {
    final engine = await _ready;
    if (engine == null) {
      throw StateError('Downloads are unavailable on this device.');
    }
    await engine.enqueue(request);
  }

  Future<void> cancel(String videoId) async {
    await (await _ready)?.cancel(videoId);
  }

  /// Re-queues a failed or cancelled download.
  Future<void> retry(String videoId) async {
    await (await _ready)?.retry(videoId);
  }

  /// Deletes the saved file and its index entry.
  Future<void> remove(String videoId) async {
    await (await _ready)?.delete(videoId);
  }

  void clearFinished() => _engine?.clearFinished();
}
