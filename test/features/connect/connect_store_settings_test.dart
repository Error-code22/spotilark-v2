/// Tests for ConnectStore host settings (sharing + offline saves).
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/features/connect/data/connect_store.dart';

void main() {
  late AppDatabase db;
  late AppSettingsStore settingsStore;
  late ConnectStore connectStore;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settingsStore = AppSettingsStore(db);
    connectStore = ConnectStore(settingsStore);
  });

  tearDown(() => db.close());

  group('loadShareLibrary / setShareLibrary', () {
    test('defaults to true when unset', () async {
      final value = await connectStore.loadShareLibrary();
      expect(value, isTrue);
    });

    test('round-trips true', () async {
      await connectStore.setShareLibrary(true);
      final value = await connectStore.loadShareLibrary();
      expect(value, isTrue);
    });

    test('round-trips false', () async {
      await connectStore.setShareLibrary(false);
      final value = await connectStore.loadShareLibrary();
      expect(value, isFalse);
    });

    test('blank stored value falls back to true', () async {
      await settingsStore.set('connect.host.shareLibrary', '');
      final value = await connectStore.loadShareLibrary();
      expect(value, isTrue);
    });

    test('garbage stored value falls back to true', () async {
      await settingsStore.set('connect.host.shareLibrary', 'not-a-bool');
      final value = await connectStore.loadShareLibrary();
      expect(value, isTrue);
    });
  });

  group('loadAllowOfflineSaves / setAllowOfflineSaves', () {
    test('defaults to false when unset', () async {
      final value = await connectStore.loadAllowOfflineSaves();
      expect(value, isFalse);
    });

    test('round-trips true', () async {
      await connectStore.setAllowOfflineSaves(true);
      final value = await connectStore.loadAllowOfflineSaves();
      expect(value, isTrue);
    });

    test('round-trips false', () async {
      await connectStore.setAllowOfflineSaves(false);
      final value = await connectStore.loadAllowOfflineSaves();
      expect(value, isFalse);
    });

    test('blank stored value falls back to false', () async {
      await settingsStore.set('connect.host.allowOfflineSaves', '');
      final value = await connectStore.loadAllowOfflineSaves();
      expect(value, isFalse);
    });

    test('garbage stored value falls back to false', () async {
      await settingsStore.set('connect.host.allowOfflineSaves', 'not-a-bool');
      final value = await connectStore.loadAllowOfflineSaves();
      expect(value, isFalse);
    });
  });
}
