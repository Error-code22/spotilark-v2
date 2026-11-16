/// Persistence for Connect pairings and the local device id.
///
/// Everything goes through [AppSettingsStore] (the existing key-value table);
/// Connect does not add a drift table. Reads are forgiving: corrupt JSON is
/// treated as "not paired" rather than crashing startup.
library;

import 'dart:convert';
import 'dart:math';

import '../../../core/db/app_settings_store.dart';
import '../domain/connect_models.dart';

class ConnectStore {
  const ConnectStore(this._settings);

  final AppSettingsStore _settings;

  static const _clientKey = 'connect.client.pairing';
  static const _devicesKey = 'connect.host.devices';
  static const _deviceIdKey = 'connect.device.id';
  static const _portKey = 'connect.host.port';

  Future<ConnectClientPairing?> loadClientPairing() async {
    final raw = await _settings.get(_clientKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final pairing = ConnectClientPairing.fromJson(
        decoded.cast<String, dynamic>(),
      );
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
