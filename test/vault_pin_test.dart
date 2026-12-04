// Vault PIN encoding/verification unit tests.
//
// These test the pure helpers [encodeVaultPin] and [vaultPinMatches] as well
// as the controller-level behaviour via ProviderContainer + in-memory DB.

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/settings/data/settings_providers.dart';

late AppDatabase db;

ProviderContainer createContainer() {
  final c = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('encodeVaultPin', () {
    test('returns empty string for null input', () {
      expect(encodeVaultPin(null), '');
    });

    test('returns empty string for empty input', () {
      expect(encodeVaultPin(''), '');
    });

    test('produces a value starting with v1\$', () {
      final encoded = encodeVaultPin('1234');
      expect(encoded.startsWith('v1\$'), isTrue);
    });

    test('does not contain the raw PIN', () {
      final encoded = encodeVaultPin('1234');
      expect(encoded.contains('1234'), isFalse);
    });

    test('differs for the same PIN twice (random salt)', () {
      final encoded1 = encodeVaultPin('1234');
      final encoded2 = encodeVaultPin('1234');
      expect(encoded1, isNot(equals(encoded2)));
    });

    test('format has exactly three parts separated by \$', () {
      final encoded = encodeVaultPin('1234');
      final parts = encoded.split('\$');
      expect(parts.length, 3);
      expect(parts[0], 'v1');
      // salt is 16 bytes = 32 hex chars
      expect(parts[1].length, 32);
      // hash is 32 bytes = 64 hex chars
      expect(parts[2].length, 64);
    });
  });

  group('vaultPinMatches', () {
    test('empty stored -> true (no PIN)', () {
      expect(vaultPinMatches(null, '1234'), isTrue);
      expect(vaultPinMatches('', '1234'), isTrue);
    });

    test('correct PIN -> true', () {
      final stored = encodeVaultPin('1234');
      expect(vaultPinMatches(stored, '1234'), isTrue);
    });

    test('wrong PIN -> false', () {
      final stored = encodeVaultPin('1234');
      expect(vaultPinMatches(stored, '0000'), isFalse);
      expect(vaultPinMatches(stored, '123'), isFalse);
      expect(vaultPinMatches(stored, '12345'), isFalse);
    });

    test('legacy plaintext stored -> matches raw value', () {
      expect(vaultPinMatches('1234', '1234'), isTrue);
      expect(vaultPinMatches('0000', '0000'), isTrue);
    });

    test('legacy plaintext stored -> wrong value rejected', () {
      expect(vaultPinMatches('1234', '0000'), isFalse);
    });

    test('malformed v1\$ string -> false', () {
      expect(vaultPinMatches('v1\$onlytwo', '1234'), isFalse);
      expect(vaultPinMatches('v1\$salt\$hash\$extra', '1234'), isFalse);
      expect(vaultPinMatches('v2\$salt\$hash', '1234'), isFalse);
    });
  });

  group('VaultPinController via ProviderContainer', () {
    testWidgets('setPin persists a non-plaintext value', (tester) async {
      final c = createContainer();
      // Trigger restore and wait for it to complete.
      c.read(vaultPinProvider);
      await tester.pump();
      final notifier = c.read(vaultPinProvider.notifier);

      await notifier.setPin('1234');
      await tester.pump();

      final stored = await AppSettingsStore(db).get('playback.vault_pin');
      expect(stored, isNotNull);
      expect(stored!.startsWith('v1\$'), isTrue);
      expect(stored.contains('1234'), isFalse);
    });

    testWidgets('verify works after setPin', (tester) async {
      final c = createContainer();
      c.read(vaultPinProvider);
      await tester.pump();
      final notifier = c.read(vaultPinProvider.notifier);

      await notifier.setPin('1234');
      await tester.pump();

      expect(await notifier.verify('1234'), isTrue);
      expect(await notifier.verify('0000'), isFalse);
    });

    testWidgets('clearing PIN makes verify always true', (tester) async {
      final c = createContainer();
      c.read(vaultPinProvider);
      await tester.pump();
      final notifier = c.read(vaultPinProvider.notifier);

      await notifier.setPin('1234');
      await tester.pump();

      await notifier.setPin(null);
      await tester.pump();

      expect(await notifier.verify('1234'), isTrue);
      expect(await notifier.verify('0000'), isTrue);
      expect(await notifier.verify(''), isTrue);
    });

    testWidgets('legacy plaintext PIN is accepted and migrated', (tester) async {
      // Pre-seed legacy plaintext PIN in the DB.
      await AppSettingsStore(db).set('playback.vault_pin', '1234');

      final c = createContainer();
      // Trigger restore by reading the provider.
      c.read(vaultPinProvider);
      await tester.pump();
      final notifier = c.read(vaultPinProvider.notifier);

      // Legacy PIN should be accepted.
      expect(await notifier.verify('1234'), isTrue);
      expect(await notifier.verify('0000'), isFalse);

      // After successful verify, the stored value should be migrated to hashed format.
      final stored = await AppSettingsStore(db).get('playback.vault_pin');
      expect(stored, isNotNull);
      expect(stored!.startsWith('v1\$'), isTrue);
    });

    testWidgets('currentPin returns opaque stored representation', (tester) async {
      final c = createContainer();
      c.read(vaultPinProvider);
      await tester.pump();
      final notifier = c.read(vaultPinProvider.notifier);

      await notifier.setPin('1234');
      await tester.pump();

      final current = notifier.currentPin;
      expect(current, isNotNull);
      expect(current!.startsWith('v1\$'), isTrue);
      expect(current.contains('1234'), isFalse);
    });

    testWidgets('currentPin returns null when no PIN set', (tester) async {
      final c = createContainer();
      c.read(vaultPinProvider);
      await tester.pump();
      final notifier = c.read(vaultPinProvider.notifier);

      expect(notifier.currentPin, isNull);
    });
  });
}
