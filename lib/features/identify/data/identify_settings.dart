/// Opt-in settings for the M11 "Identify" feature (host side).
///
/// Stored in the `app_settings` kv table via [AppSettingsStore]. Pairing with
/// the identify capability is off by default — a paired phone must not
/// silently turn a PC into a Shazam client.
library;

import 'dart:io';

import '../../../core/db/app_settings_store.dart';

class IdentifySettings {
  IdentifySettings(this._store);

  final AppSettingsStore _store;

  /// Key for the Python interpreter used to run the helper script.
  static const pythonPathKey = 'identify.pythonPath';

  /// Key for "allow paired devices to identify music on this host" (opt-in).
  static const allowPairedDevicesKey = 'identify.enabled';

  /// Key for "save recognition history locally" (default on, local only).
  static const saveHistoryKey = 'identify.saveHistory';

  /// `python` on Windows, `python3` elsewhere. [isWindows] overrides the
  /// platform check so tests are platform-independent.
  static String defaultPythonPath({bool? isWindows}) {
    final windows = isWindows ?? Platform.isWindows;
    return windows ? 'python' : 'python3';
  }

  /// Configured Python path; blank stored values fall back to the default.
  Future<String> pythonPath() async {
    final raw = await _store.get(pythonPathKey);
    if (raw == null || raw.trim().isEmpty) return defaultPythonPath();
    return raw.trim();
  }

  Future<void> setPythonPath(String value) => _store.set(pythonPathKey, value);

  /// Whether paired devices may identify music on this host. False unless the
  /// stored value is exactly `'true'` — off by default.
  Future<bool> allowPairedDevices() async {
    final raw = await _store.get(allowPairedDevicesKey);
    return raw == 'true';
  }

  Future<void> setAllowPairedDevices(bool value) =>
      _store.set(allowPairedDevicesKey, value ? 'true' : 'false');

  /// Whether to persist successful recognitions to the local `recognitions`
  /// table. Default **true** (privacy doc: default on, local only). Missing,
  /// blank, or garbage stored values fall back to true.
  Future<bool> saveHistory() async {
    final raw = await _store.get(saveHistoryKey);
    if (raw == null) return true;
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return true;
    // Explicit 'false' (case-insensitive) means false; everything else
    // (including 'true', garbage, '1', 'yes', etc.) means true.
    return trimmed != 'false';
  }

  Future<void> setSaveHistory(bool value) =>
      _store.set(saveHistoryKey, value ? 'true' : 'false');
}
