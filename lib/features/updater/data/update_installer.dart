/// Hands a downloaded update to the OS: Inno Setup on Windows, the Android
/// package installer (via a FileProvider-backed view intent) on Android.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'update_models.dart';

enum UpdateInstallStatus { started, permissionRequired, unsupported, failed }

class UpdateInstallResult {
  const UpdateInstallResult._(this.status, this.message);

  const UpdateInstallResult.started() : this._(UpdateInstallStatus.started, null);

  const UpdateInstallResult.permissionRequired([String? message])
    : this._(UpdateInstallStatus.permissionRequired, message);

  const UpdateInstallResult.unsupported(String message)
    : this._(UpdateInstallStatus.unsupported, message);

  const UpdateInstallResult.failed(String message)
    : this._(UpdateInstallStatus.failed, message);

  final UpdateInstallStatus status;
  final String? message;
}

class UpdateInstaller {
  UpdateInstaller({
    UpdatePlatform? platform,
    this.channel = const MethodChannel('spotilark/updater'),
    Future<void> Function(String path)? launchWindowsInstaller,
    Future<void> Function(int code)? exitApp,
    this.exitDelay = const Duration(milliseconds: 900),
  }) : platform = platform ?? detectUpdatePlatform(),
       _launchWindows = launchWindowsInstaller ?? _defaultLaunchWindows,
       _exitApp = exitApp ?? _defaultExit;

  final UpdatePlatform platform;
  final MethodChannel channel;
  final Future<void> Function(String path) _launchWindows;
  final Future<void> Function(int code) _exitApp;
  final Duration exitDelay;

  static Future<void> _defaultLaunchWindows(String path) async {
    await Process.start(path, const [], mode: ProcessStartMode.detached);
  }

  static Future<void> _defaultExit(int code) async {
    exit(code);
  }

  /// Starts installation of [filePath]. On Windows the app exits shortly after
  /// the installer process starts; on Android `permissionRequired` means the
  /// unknown-sources settings screen was opened and the user must retry.
  Future<UpdateInstallResult> install({
    required String filePath,
    required AppRelease release,
  }) async {
    switch (platform) {
      case UpdatePlatform.windows:
        try {
          if (!await File(filePath).exists()) {
            return const UpdateInstallResult.failed(
              'The downloaded installer is missing. Download the update again.',
            );
          }
          await _launchWindows(filePath);
          if (exitDelay > Duration.zero) {
            await Future<void>.delayed(exitDelay);
          }
          await _exitApp(0);
          return const UpdateInstallResult.started();
        } catch (error) {
          return UpdateInstallResult.failed(
            'Could not start the installer: $error',
          );
        }
      case UpdatePlatform.android:
        try {
          final raw = await channel.invokeMethod<String>('installApk', {
            'path': filePath,
          });
          return switch (raw) {
            'started' => const UpdateInstallResult.started(),
            'permission' => const UpdateInstallResult.permissionRequired(
              'Allow Spotilark to install apps in Settings, then tap '
              'Install update again.',
            ),
            _ => UpdateInstallResult.failed(
              'The Android installer did not open (${raw ?? 'no response'}).',
            ),
          };
        } on PlatformException catch (error) {
          return UpdateInstallResult.failed(
            error.message ?? 'Could not open the Android installer.',
          );
        } on MissingPluginException {
          return const UpdateInstallResult.failed(
            'The Android installer channel is unavailable in this build.',
          );
        } catch (error) {
          return UpdateInstallResult.failed(
            'Could not open the Android installer: $error',
          );
        }
      case UpdatePlatform.unsupported:
        return const UpdateInstallResult.unsupported(
          'Automatic updates are available on Windows and Android only.',
        );
    }
  }

  /// Opens the release page in the platform browser; best effort.
  Future<void> openReleasePage(String url) async {
    if (url.isEmpty) return;
    try {
      if (platform == UpdatePlatform.android) {
        await channel.invokeMethod<void>('openUrl', url);
      } else if (platform == UpdatePlatform.windows) {
        await Process.start(
          'rundll32',
          ['url.dll,FileProtocolHandler', url],
          mode: ProcessStartMode.detached,
        );
      }
    } catch (_) {
      // The release page button is a convenience; no error UI needed.
    }
  }
}
