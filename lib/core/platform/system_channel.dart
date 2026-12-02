import 'package:flutter/services.dart';

/// M8f — the few Android system calls a music player needs that no existing
/// plugin covers cheaply (PLAN.md §2.7: platform code only where unavoidable):
/// the battery-optimization exemption ("Prevent music stop", §4 risk 1) and
/// the Android 13+ POST_NOTIFICATIONS prompt (audio_service 0.18 does not ask
/// for us — without it the media notification silently never appears).
///
/// Mirrors `MediaStoreChannel`: one channel, explicit methods, and a fail-safe
/// answer on every path. A platform error must never take playback down with
/// it. Below Android 6 / 13 the Kotlin side reports the feature as already
/// granted, so the Dart logic stays version-agnostic.
class SystemChannel {
  const SystemChannel([
    this._channel = const MethodChannel('spotilark/system'),
  ]);

  final MethodChannel _channel;

  /// True once Android has exempted Spotilark from battery optimization.
  Future<bool> isIgnoringBatteryOptimizations() =>
      _bool('isIgnoringBatteryOptimizations');

  /// Opens the system exemption dialog. False when the OEM/policy profile has
  /// no such screen — the Settings row then simply stays "not allowed".
  Future<bool> requestIgnoreBatteryOptimizations() =>
      _bool('requestIgnoreBatteryOptimizations');

  Future<bool> notificationsGranted() => _bool('notificationsGranted');

  /// Shows the runtime POST_NOTIFICATIONS dialog; true when granted.
  Future<bool> requestNotifications() => _bool('requestNotifications');

  /// App notification settings — the recovery path after "don't ask again".
  Future<void> openNotificationSettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } catch (_) {
      // Deep-linking into system settings is best-effort.
    }
  }

  /// Enters Picture-in-Picture mode (Android 8.0+). Returns true if PiP
  /// started; false if unsupported or denied.
  Future<bool> enterPictureInPicture() =>
      _bool('enterPictureInPicture');

  Future<bool> _bool(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } catch (_) {
      return false;
    }
  }
}
