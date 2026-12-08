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

import '../../../../core/db/app_settings_store.dart';
import '../../../../core/db/database_provider.dart';
import '../../streaming/js_runtime.dart';
import '../../streaming/streaming_providers.dart';
import 'download_engine.dart';
import 'download_models.dart';
import 'download_repository.dart';
import 'mobile_download_engine.dart';

/// Whether downloads are supported on the current platform.
///
/// Desktop: yt-dlp engine. Android: yt_extractor + http Range engine.
/// Other platforms: unsupported.
final downloadsSupportedProvider = Provider<bool>((ref) {
  return Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS ||
      Platform.isAndroid;
});

/// Whether combined video downloads are offered (desktop yt-dlp only).
///
/// Mobile stays audio-only: NewPipe yields an audio stream, and muxing a video
/// would need ffmpeg, which the app deliberately does not ship.
final videoDownloadsSupportedProvider = Provider<bool>((ref) {
  return Platform.isWindows || Platform.isLinux || Platform.isMacOS;
});

/// Desktop download manager (yt-dlp). Null on mobile.
final downloadManagerProvider =
    NotifierProvider<DownloadManager, DownloadState>(DownloadManager.new);

/// Mobile download manager (yt_extractor + http). Null on desktop.
final mobileDownloadManagerProvider =
    NotifierProvider<MobileDownloadManager, DownloadState>(
  MobileDownloadManager.new,
);

/// The download manager that actually runs on this platform.
///
/// UI and playback code talk to this instead of the desktop or mobile provider
/// directly, so an Android install never consults the (unavailable) yt-dlp
/// engine when checking whether a track is saved offline.
final activeDownloadManagerProvider = Provider<ActiveDownloadManager>((ref) {
  return Platform.isAndroid
      ? ref.watch(mobileDownloadManagerProvider.notifier)
      : ref.watch(downloadManagerProvider.notifier);
});

/// The live download state for this platform.
final activeDownloadStateProvider = Provider<DownloadState>((ref) {
  return Platform.isAndroid
      ? ref.watch(mobileDownloadManagerProvider)
      : ref.watch(downloadManagerProvider);
});

/// Shared surface of the desktop and mobile download managers.
abstract class ActiveDownloadManager extends Notifier<DownloadState> {
  Future<void> download(DownloadRequest request);
  Future<void> cancel(String videoId);
  Future<void> retry(String videoId);
  Future<void> remove(String videoId);
  void clearFinished();

  /// Re-reads the on-disk index (pull-to-refresh / Refresh button).
  Future<void> reload();

  /// Whether YouTube downloads need explicit consent on this platform.
  Future<bool> get hasOptIn;

  /// Persists the consent choice. A no-op on desktop, which has no gate.
  Future<void> setOptIn(bool value);
}

/// Thin Riverpod face over [DownloadEngine].
class DownloadManager extends ActiveDownloadManager {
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
    // Desktop only: the mobile engine owns Android, and other platforms have
    // no yt-dlp story at all.
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return null;
    }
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
    // ffmpeg is optional: without it video downloads fall back to a
    // progressive stream and covers stay as sidecar images.
    final ffmpeg = await detectFfmpeg(toolsDirectory: toolsDir);
    final engine = DownloadEngine(
      repository: DownloadRepository(
        Directory(p.join(appData.path, folderName)),
      ),
      binary: () => ref.read(ytDlpBinaryProvider)?.path,
      jsArgs: () => runtime.args(
        ytDlpBinary: ref.read(ytDlpBinaryProvider)?.path,
      ),
      hasFfmpeg: ffmpeg != null,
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

  @override
  Future<void> download(DownloadRequest request) async {
    final engine = await _ready;
    if (engine == null) {
      throw StateError('Downloads are unavailable on this device.');
    }
    await engine.enqueue(request);
  }

  /// Desktop downloads have no consent gate.
  @override
  Future<bool> get hasOptIn async => true;

  @override
  Future<void> setOptIn(bool value) async {
    // No gate on desktop — nothing to persist.
  }

  @override
  Future<void> reload() async {
    await (await _ready)?.load();
  }

  @override
  Future<void> cancel(String videoId) async {
    await (await _ready)?.cancel(videoId);
  }

  /// Re-queues a failed or cancelled download.
  @override
  Future<void> retry(String videoId) async {
    await (await _ready)?.retry(videoId);
  }

  /// Deletes the saved file and its index entry.
  @override
  Future<void> remove(String videoId) async {
    await (await _ready)?.delete(videoId);
  }

  @override
  void clearFinished() => _engine?.clearFinished();
}

/// Thin Riverpod face over [MobileDownloadEngine].
class MobileDownloadManager extends ActiveDownloadManager {
  MobileDownloadEngine? _engine;
  late final Future<MobileDownloadEngine?> _ready;

  /// Folder name under app support; shared with desktop so the same folder works.
  static const folderName = 'downloads';

  @override
  DownloadState build() {
    _ready = _createEngine();
    ref.onDispose(_dispose);
    return const DownloadState();
  }

  MobileDownloadEngine? get engine => _engine;

  Future<MobileDownloadEngine?> _createEngine() async {
    if (!Platform.isAndroid) return null;
    final Directory appData;
    try {
      appData = await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
    final engine = MobileDownloadEngine(
      repository: DownloadRepository(
        Directory(p.join(appData.path, folderName)),
      ),
      streamResolver: ref.read(streamResolverProvider),
      settingsStore: AppSettingsStore(ref.read(databaseProvider)),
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

  /// Whether the user has opted in to mobile YouTube downloads.
  @override
  Future<bool> get hasOptIn async {
    final engine = await _ready;
    return engine?.hasOptIn ?? false;
  }

  /// Sets the opt-in choice (persisted).
  @override
  Future<void> setOptIn(bool value) async {
    final engine = await _ready;
    await engine?.setOptIn(value);
  }

  @override
  Future<void> download(DownloadRequest request) async {
    final engine = await _ready;
    if (engine == null) {
      throw StateError('Mobile downloads are unavailable on this device.');
    }
    await engine.enqueue(request);
  }

  @override
  Future<void> cancel(String videoId) async {
    await (await _ready)?.cancel(videoId);
  }

  /// Re-queues a failed or cancelled download.
  @override
  Future<void> retry(String videoId) async {
    await (await _ready)?.retry(videoId);
  }

  /// Deletes the saved file and its index entry.
  @override
  Future<void> remove(String videoId) async {
    await (await _ready)?.delete(videoId);
  }

  @override
  void clearFinished() => _engine?.clearFinished();

  @override
  Future<void> reload() async {
    await (await _ready)?.load();
  }
}
