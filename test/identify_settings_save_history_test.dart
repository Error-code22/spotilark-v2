// M11 R5 — identify.saveHistory setting tests.
// Defaults to true, round-trips false, garbage falls back to true.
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

  test('saveHistory defaults to true when unset', () async {
    expect(await settings.saveHistory(), isTrue);
  });

  test('saveHistory round-trips false', () async {
    await settings.setSaveHistory(false);
    expect(await settings.saveHistory(), isFalse);

    // Verify raw stored value.
    final store = AppSettingsStore(db);
    expect(await store.get(IdentifySettings.saveHistoryKey), 'false');
  });

  test('saveHistory round-trips true', () async {
    await settings.setSaveHistory(true);
    expect(await settings.saveHistory(), isTrue);

    final store = AppSettingsStore(db);
    expect(await store.get(IdentifySettings.saveHistoryKey), 'true');
  });

  test('saveHistory: blank stored value falls back to true', () async {
    final store = AppSettingsStore(db);

    await store.set(IdentifySettings.saveHistoryKey, '');
    expect(await settings.saveHistory(), isTrue);

    await store.set(IdentifySettings.saveHistoryKey, '   ');
    expect(await settings.saveHistory(), isTrue);
  });

  test('saveHistory: garbage stored value falls back to true', () async {
    final store = AppSettingsStore(db);

    await store.set(IdentifySettings.saveHistoryKey, 'not-a-bool');
    expect(await settings.saveHistory(), isTrue);

    await store.set(IdentifySettings.saveHistoryKey, '1');
    expect(await settings.saveHistory(), isTrue);

    await store.set(IdentifySettings.saveHistoryKey, 'yes');
    expect(await settings.saveHistory(), isTrue);

    // Case-insensitive: 'TRUE' -> 'true' after toLowerCase, so it's true.
    await store.set(IdentifySettings.saveHistoryKey, 'TRUE');
    expect(await settings.saveHistory(), isTrue);

    // 'False' -> 'false' after toLowerCase, so it's false.
    await store.set(IdentifySettings.saveHistoryKey, 'False');
    expect(await settings.saveHistory(), isFalse);
  });
}
