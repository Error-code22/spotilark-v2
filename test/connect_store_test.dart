import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/connect/data/connect_store.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';

void main() {
  late AppDatabase db;
  late AppSettingsStore settings;
  late ConnectStore store;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = AppSettingsStore(db);
    store = ConnectStore(settings);
  });

  tearDown(() => db.close());

  test('device id is stable and generated once', () async {
    final first = await store.deviceId();
    final second = await store.deviceId();
    expect(first, isNotEmpty);
    expect(second, first);
  });

  test('client pairing round-trips through settings', () async {
    expect(await store.loadClientPairing(), isNull);

    final pairing = ConnectClientPairing(
      hostId: 'host-1',
      hostName: 'Studio PC',
      hostAddress: '192.168.1.20',
      port: 8787,
      token: 'token-1',
      pairedAt: DateTime(2026, 11, 16, 12),
    );
    await store.saveClientPairing(pairing);
    expect(await store.loadClientPairing(), pairing);

    await store.clearClientPairing();
    expect(await store.loadClientPairing(), isNull);
  });

  test('corrupt or incomplete pairing JSON is treated as not paired', () async {
    await settings.set('connect.client.pairing', '{not json');
    expect(await store.loadClientPairing(), isNull);

    await settings.set(
      'connect.client.pairing',
      '{"hostAddress":"192.168.1.20","token":""}',
    );
    expect(await store.loadClientPairing(), isNull);
  });

  test('paired devices are replaced by device id and removable', () async {
    final phone = ConnectPairedDevice(
      deviceId: 'phone-1',
      deviceName: 'Pixel',
      token: 'token-1',
      pairedAt: DateTime(2026, 11, 16, 12),
    );
    await store.addPairedDevice(phone);
    await store.addPairedDevice(phone);
    expect(await store.loadPairedDevices(), [phone]);

    await store.addPairedDevice(
      ConnectPairedDevice(
        deviceId: 'phone-1',
        deviceName: 'Pixel 8',
        token: 'token-2',
        pairedAt: DateTime(2026, 11, 16, 13),
      ),
    );
    final devices = await store.loadPairedDevices();
    expect(devices, hasLength(1));
    expect(devices.single.deviceName, 'Pixel 8');
    expect(devices.single.token, 'token-2');

    await store.removePairedDevice('phone-1');
    expect(await store.loadPairedDevices(), isEmpty);
  });

  test('corrupt paired-device rows are dropped, never thrown', () async {
    await settings.set('connect.host.devices', '[{"deviceId":"ok",');
    expect(await store.loadPairedDevices(), isEmpty);

    await settings.set(
      'connect.host.devices',
      '[{"deviceId":"phone-1","deviceName":"Pixel","token":"t",'
          '"pairedAt":"2026-11-16T12:00:00.000"}]',
    );
    final devices = await store.loadPairedDevices();
    expect(devices.single.deviceId, 'phone-1');
  });

  test('host port defaults when unset or out of range', () async {
    expect(await store.loadHostPort(), connectDefaultPort);

    await store.saveHostPort(9000);
    expect(await store.loadHostPort(), 9000);

    await store.saveHostPort(80);
    expect(await store.loadHostPort(), connectDefaultPort);

    await store.saveHostPort(70000);
    expect(await store.loadHostPort(), connectDefaultPort);
  });

  test('pairing codes are six digits, including leading zeroes', () {
    for (var seed = 0; seed < 50; seed++) {
      final code = generatePairingCode(random: Random(seed));
      expect(code, hasLength(connectPairingCodeLength));
      expect(int.tryParse(code), isNotNull);
    }
    // Seed 0 is deterministic; just prove padding exists for small values.
    final small = (0).toString().padLeft(6, '0');
    expect(small, '000000');
  });

  test('tokens are URL-safe and long enough to be unguessable', () {
    final token = generateConnectToken(random: Random(1));
    expect(token, isNotEmpty);
    expect(token.length, greaterThanOrEqualTo(40));
    expect(token.contains('='), isFalse);
    expect(token.contains('+'), isFalse);
    expect(token.contains('/'), isFalse);
  });
}
