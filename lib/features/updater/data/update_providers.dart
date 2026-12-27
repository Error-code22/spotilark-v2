/// Riverpod wiring for the in-app updater.
///
/// Every external dependency (HTTP client, GitHub client, downloader, installer,
/// download directory, throttle store) has its own provider so tests can fake
/// it without touching the network, the database or the platform channels.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../settings/data/settings_providers.dart';
import 'github_release_client.dart';
import 'release_downloader.dart';
import 'update_installer.dart';
import 'update_models.dart';

final updatePlatformProvider = Provider<UpdatePlatform>(
  (ref) => detectUpdatePlatform(),
);

final updateTokenProvider = Provider<String>((ref) => resolveGithubToken());

final updateHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final updateReleaseClientProvider = Provider<GithubReleaseClient>((ref) {
  return GithubReleaseClient(
    client: ref.watch(updateHttpClientProvider),
    token: ref.watch(updateTokenProvider),
  );
});

final updateDownloaderProvider = Provider<ReleaseDownloader>((ref) {
  return ReleaseDownloader(
    client: ref.watch(updateHttpClientProvider),
    token: ref.watch(updateTokenProvider),
  );
});

final updateInstallerProvider = Provider<UpdateInstaller>((ref) {
  return UpdateInstaller(platform: ref.watch(updatePlatformProvider));
});

final updateDirectoryProvider = FutureProvider<Directory>((ref) async {
  final temp = await getTemporaryDirectory();
  return Directory(p.join(temp.path, 'updates'));
});

/// Persists the last update check so automatic checks run at most once a day.
abstract class UpdateCheckStore {
  Future<DateTime?> lastCheckedAt();
  Future<void> recordCheck(DateTime at);
}

class AppSettingsUpdateCheckStore implements UpdateCheckStore {
  AppSettingsUpdateCheckStore(this._db);

  static const String storageKey = 'updates.lastCheckedAtMs';

  final AppDatabase _db;

  @override
  Future<DateTime?> lastCheckedAt() async {
    final raw = await AppSettingsStore(_db).get(storageKey);
    final ms = int.tryParse(raw ?? '');
    return ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  @override
  Future<void> recordCheck(DateTime at) async {
    await AppSettingsStore(
      _db,
    ).set(storageKey, at.toUtc().millisecondsSinceEpoch.toString());
  }
}

/// Only created when a check actually runs, so merely opening About never
/// touches the database.
final updateCheckStoreProvider = Provider<UpdateCheckStore>((ref) {
  return AppSettingsUpdateCheckStore(ref.read(databaseProvider));
});

class UpdateController extends Notifier<UpdateState> {
  static const Duration throttleWindow = Duration(minutes: 30);

  bool _busy = false;

  @override
  UpdateState build() => const UpdateState();

  /// Throttled background check: silent on failures and skipped when the last
  /// check happened less than 24 hours ago.
  Future<void> autoCheck({DateTime? now}) async {
    final clock = (now ?? DateTime.now()).toUtc();
    try {
      final last = await ref.read(updateCheckStoreProvider).lastCheckedAt();
      if (last != null) {
        final elapsed = clock.difference(last);
        if (!elapsed.isNegative && elapsed < throttleWindow) return;
      }
    } catch (_) {
      // An unreadable timestamp should not prevent the check.
    }
    await check(silent: true, at: clock);
  }

  Future<void> check({bool silent = false, DateTime? at}) async {
    if (_busy) return;
    final phase = state.phase;
    if (phase == UpdatePhase.checking ||
        phase == UpdatePhase.downloading ||
        phase == UpdatePhase.installing) {
      return;
    }
    _busy = true;
    if (!silent) state = const UpdateState(phase: UpdatePhase.checking);
    try {
      final clock = (at ?? DateTime.now()).toUtc();
      try {
        await ref.read(updateCheckStoreProvider).recordCheck(clock);
      } catch (_) {
        // Persistence is only a throttle convenience.
      }

      final platform = ref.read(updatePlatformProvider);
      if (platform == UpdatePlatform.unsupported) {
        if (ref.mounted) {
          state = silent
              ? const UpdateState()
              : const UpdateState(
                  phase: UpdatePhase.failed,
                  error:
                      'Automatic updates are available on Windows and Android only.',
                );
        }
        return;
      }

      final info = await ref.read(appInfoProvider.future);
      if (info == null) {
        if (!ref.mounted) return;
        state = silent
            ? const UpdateState()
            : const UpdateState(
                phase: UpdatePhase.failed,
                error: 'Could not read the installed app version.',
              );
        return;
      }

      final release = await ref
          .read(updateReleaseClientProvider)
          .fetchLatestUpdate(
            installedVersion: info.version,
            installedBuild: info.buildNumber,
            platform: platform,
          );
      if (!ref.mounted) return;
      if (release == null) {
        state = const UpdateState(phase: UpdatePhase.upToDate);
        return;
      }
      final asset = selectReleaseAsset(release.assets, platform);
      if (asset == null) {
        state = UpdateState(
          phase: UpdatePhase.failed,
          release: release,
          error:
              'Release ${release.displayVersion} has no installable file for '
              'this platform.',
        );
        return;
      }
      state = UpdateState(
        phase: UpdatePhase.available,
        release: release,
        asset: asset,
        totalBytes: asset.size > 0 ? asset.size : null,
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = silent
          ? const UpdateState()
          : UpdateState(
              phase: UpdatePhase.failed,
              error: _messageFor(error, 'Could not check for updates.'),
            );
    } finally {
      _busy = false;
    }
  }

  Future<void> download() async {
    final current = state;
    if (_busy) return;
    if (current.phase == UpdatePhase.downloading ||
        current.phase == UpdatePhase.installing) {
      return;
    }
    final release = current.release;
    final asset = current.asset;
    if (release == null || asset == null) return;

    _busy = true;
    state = current.copyWith(
      phase: UpdatePhase.downloading,
      progress: 0.0,
      receivedBytes: 0,
      totalBytes: asset.size > 0 ? asset.size : null,
      filePath: null,
      error: null,
    );
    try {
      final directory = await ref.read(updateDirectoryProvider.future);
      final downloaded = await ref
          .read(updateDownloaderProvider)
          .download(
            release: release,
            asset: asset,
            targetDir: directory,
            onProgress: (received, total) {
              if (!ref.mounted) return;
              final snapshot = state;
              if (snapshot.phase != UpdatePhase.downloading) return;
              final totalBytes = total != null && total > 0
                  ? total
                  : snapshot.totalBytes;
              state = snapshot.copyWith(
                receivedBytes: received,
                totalBytes: totalBytes,
                progress: totalBytes == null || totalBytes <= 0
                    ? null
                    : (received / totalBytes).clamp(0.0, 1.0),
              );
            },
          );
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.readyToInstall,
        filePath: downloaded.filePath,
        receivedBytes: downloaded.bytes,
        totalBytes: downloaded.bytes,
        progress: 1.0,
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.failed,
        error: _messageFor(error, 'Could not download the update.'),
        progress: null,
        filePath: null,
      );
    } finally {
      _busy = false;
    }
  }

  Future<void> install() async {
    final current = state;
    final path = current.filePath;
    final release = current.release;
    if (_busy || path == null || release == null) return;
    if (current.phase == UpdatePhase.installing) return;

    _busy = true;
    state = current.copyWith(phase: UpdatePhase.installing, error: null);
    try {
      final installer = ref.read(updateInstallerProvider);
      final result = await installer.install(filePath: path, release: release);
      if (!ref.mounted) return;
      final nextPhase = switch (result.status) {
        UpdateInstallStatus.started =>
          installer.platform == UpdatePlatform.android
              ? UpdatePhase.readyToInstall
              : UpdatePhase.installing,
        UpdateInstallStatus.permissionRequired ||
        UpdateInstallStatus.unsupported ||
        UpdateInstallStatus.failed => UpdatePhase.failed,
      };
      state = state.copyWith(
        phase: nextPhase,
        error: nextPhase == UpdatePhase.failed
            ? (result.message ?? 'Could not start the installer.')
            : null,
      );
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.failed,
        error: _messageFor(error, 'Could not start the installer.'),
      );
    } finally {
      _busy = false;
    }
  }

  String _messageFor(Object error, String fallback) {
    if (error is UpdateException) return error.message;
    return fallback;
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);

/// Schedules an immediate check on startup, then re-checks every 30 minutes
/// while the app is open.
final autoUpdateCheckProvider = Provider<void>((ref) {
  // Initial check after a short delay so the UI isn't blocked on boot.
  ref.read(updateControllerProvider.notifier).autoCheck();

  final timer = Timer.periodic(const Duration(minutes: 30), (_) {
    if (!ref.mounted) return;
    ref.read(updateControllerProvider.notifier).autoCheck();
  });
  ref.onDispose(timer.cancel);
});
