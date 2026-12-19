/// Persistence for Connect pairings, the local device id, and host settings.
///
/// Everything goes through [AppSettingsStore] (the existing key-value table);
/// Connect does not add a drift table. Reads are forgiving: corrupt/missing
/// values fall back to documented defaults.
library;

import 'dart:convert';
import 'dart:math';

import '../../../core/db/app_settings_store.dart';
import '../domain/connect_models.dart';
import '../domain/connect_relay_models.dart';

class ConnectStore {
  const ConnectStore(this._settings);

  /// The underlying settings store. Exposed for features that need direct access
  /// (e.g., IdentifySettings which shares the same key-value table).
  AppSettingsStore get settingsStore => _settings;

  final AppSettingsStore _settings;

  static const _clientKey = 'connect.client.pairing';
  static const _devicesKey = 'connect.host.devices';
  static const _deviceIdKey = 'connect.device.id';
  static const _portKey = 'connect.host.port';
  static const _relayHostKey = 'connect.relay.host';
  static const _shareLibraryKey = 'connect.host.shareLibrary';
  static const _allowOfflineSavesKey = 'connect.host.allowOfflineSaves';
  static const _allowRemoteFriendsKey = 'connect.host.allowRemoteFriends';

  Future<ConnectClientPairing?> loadClientPairing() async {
    final raw = await _settings.get(_clientKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final pairing = ConnectClientPairing.fromJson(
        decoded.cast<String, dynamic>(),
      );
      // A relay-only pairing has no LAN token and may have no LAN address.
      // A LAN pairing still needs both.
      if (pairing.relay?.isValid ?? false) return pairing;
      return pairing.token.isEmpty || pairing.hostAddress.isEmpty
          ? null
          : pairing;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveClientPairing(ConnectClientPairing pairing) {
    return _settings.set(_clientKey, jsonEncode(pairing.toJson()));
  }

  Future<void> clearClientPairing() => _settings.delete(_clientKey);

  Future<List<ConnectPairedDevice>> loadPairedDevices() async {
    final raw = await _settings.get(_devicesKey);
    return decodeConnectList(raw, ConnectPairedDevice.fromJson);
  }

  Future<void> savePairedDevices(List<ConnectPairedDevice> devices) {
    return _settings.set(
      _devicesKey,
      jsonEncode(devices.map((device) => device.toJson()).toList()),
    );
  }

  Future<void> addPairedDevice(ConnectPairedDevice device) async {
    final devices = await loadPairedDevices();
    final next = [
      for (final existing in devices)
        if (existing.deviceId != device.deviceId) existing,
      device,
    ];
    await savePairedDevices(next);
  }

  Future<void> removePairedDevice(String deviceId) async {
    final devices = await loadPairedDevices();
    await savePairedDevices(
      devices.where((device) => device.deviceId != deviceId).toList(),
    );
  }

  /// Stable per-install id, generated once and persisted.
  Future<String> deviceId() async {
    final existing = await _settings.get(_deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final id = generateConnectToken();
    await _settings.set(_deviceIdKey, id);
    return id;
  }

  Future<int> loadHostPort() async {
    final raw = await _settings.get(_portKey);
    final value = int.tryParse(raw ?? '');
    if (value == null || value < 1024 || value > 65535) {
      return connectDefaultPort;
    }
    return value;
  }

  Future<void> saveHostPort(int port) {
    return _settings.set(_portKey, '$port');
  }

  /// The PC's relay channel. Reused across restarts so remote pairings keep
  /// working; replaced only when the old channel is gone from the project.
  Future<ConnectRelayChannel?> loadRelayHostChannel() async {
    final raw = await _settings.get(_relayHostKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final channel = ConnectRelayChannel.fromJson(
        decoded.cast<String, dynamic>(),
      );
      return channel.isValid ? channel : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRelayHostChannel(ConnectRelayChannel channel) {
    return _settings.set(_relayHostKey, jsonEncode(channel.toJson()));
  }

  Future<void> clearRelayHostChannel() => _settings.delete(_relayHostKey);

  /// Whether the host shares its library with paired devices.
  ///
  /// **Defaults to `true` when unset** — deliberate deviation from the spec
  /// while the feature is tested. Blank/garbage stored values fall back to `true`.
  Future<bool> loadShareLibrary() async {
    final raw = await _settings.get(_shareLibraryKey);
    if (raw == null || raw.trim().isEmpty) {
      return true; // default ON while testing
    }
    final v = raw.trim();
    if (v == 'true') return true;
    if (v == 'false') return false;
    return true; // garbage → default
  }

  Future<void> setShareLibrary(bool value) =>
      _settings.set(_shareLibraryKey, value ? 'true' : 'false');

  /// Whether paired devices may download (save offline) files from the host.
  ///
  /// Defaults to `false` when unset. Blank/garbage stored values fall back to `false`.
  Future<bool> loadAllowOfflineSaves() async {
    final raw = await _settings.get(_allowOfflineSavesKey);
    if (raw == null || raw.trim().isEmpty) return false;
    final v = raw.trim();
    if (v == 'true') return true;
    if (v == 'false') return false;
    return false; // garbage → default
  }

  Future<void> setAllowOfflineSaves(bool value) =>
      _settings.set(_allowOfflineSavesKey, value ? 'true' : 'false');

  /// Whether the host allows remote friends to join via Supabase relay.
  ///
  /// Defaults to `false` when unset (opt-in). Blank/garbage stored values fall back to `false`.
  Future<bool> loadAllowRemoteFriends() async {
    final raw = await _settings.get(_allowRemoteFriendsKey);
    if (raw == null || raw.trim().isEmpty) return false;
    final v = raw.trim();
    if (v == 'true') return true;
    if (v == 'false') return false;
    return false; // garbage → default
  }

  Future<void> setAllowRemoteFriends(bool value) =>
      _settings.set(_allowRemoteFriendsKey, value ? 'true' : 'false');
}

/// 256 bits of randomness, base64url. Used for device ids and bearer tokens.
String generateConnectToken({Random? random}) {
  final source = random ?? Random.secure();
  final bytes = List<int>.generate(32, (_) => source.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// Six digits, including leading zeroes.
String generatePairingCode({Random? random}) {
  final source = random ?? Random.secure();
  final value = source.nextInt(1000000);
  return value.toString().padLeft(6, '0');
}
