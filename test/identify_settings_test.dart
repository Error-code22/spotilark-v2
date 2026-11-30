// R2/M11 — IdentifySettings over a real in-memory drift db: defaults,
// round-trips, blank-value fallback, and the opt-in paired-devices flag.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/identify/data/identify_settings.dart';

void main() {
  late AppDatabase db;
  late IdentifySettings settings;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = IdentifySettings(AppSettingsStore(db));
  });

  tearDown(() async => db.close());

  test(
    'defaults: python path is the platform default, paired devices off',
    () async {
      expect(await settings.pythonPath(), IdentifySettings.defaultPythonPath());
      expect(await settings.allowPairedDevices(), isFalse);
    },
  );

  test('python path round-trips', () async {
    await settings.setPythonPath(r'C:\Python312\python.exe');
    expect(await settings.pythonPath(), r'C:\Python312\python.exe');
    expect(
      await AppSettingsStore(db).get(IdentifySettings.pythonPathKey),
      r'C:\Python312\python.exe',
    );
  });

  test('blank stored python path falls back to the default', () async {
    final store = AppSettingsStore(db);
    await store.set(IdentifySettings.pythonPathKey, '   ');
    expect(await settings.pythonPath(), IdentifySettings.defaultPythonPath());
    await store.set(IdentifySettings.pythonPathKey, '');
    expect(await settings.pythonPath(), IdentifySettings.defaultPythonPath());
  });

  test('allowPairedDevices is opt-in: only exact "true" is true', () async {
    final store = AppSettingsStore(db);
    expect(await settings.allowPairedDevices(), isFalse);

    await store.set(IdentifySettings.allowPairedDevicesKey, 'false');
    expect(await settings.allowPairedDevices(), isFalse);

    await store.set(IdentifySettings.allowPairedDevicesKey, '1');
    expect(await settings.allowPairedDevices(), isFalse);

    await store.set(IdentifySettings.allowPairedDevicesKey, 'TRUE');
    expect(await settings.allowPairedDevices(), isFalse);

    await settings.setAllowPairedDevices(true);
    expect(await settings.allowPairedDevices(), isTrue);
    expect(await store.get(IdentifySettings.allowPairedDevicesKey), 'true');

    await settings.setAllowPairedDevices(false);
    expect(await settings.allowPairedDevices(), isFalse);
  });

  test('defaultPythonPath honours the isWindows override', () {
    expect(IdentifySettings.defaultPythonPath(isWindows: true), 'python');
    expect(IdentifySettings.defaultPythonPath(isWindows: false), 'python3');
  });
}
