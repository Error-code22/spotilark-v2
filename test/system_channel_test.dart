// M8f — the `spotilark/system` channel wrapper and the once-per-install
// notification prompt. The wrapper is exercised against a mocked
// MethodChannel (method names + the fail-safe fallbacks); the prompt against
// a fake channel + the real kv store, because its contract is "ask once".
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/platform/system_channel.dart';
import 'package:spotilark/core/platform/system_providers.dart';

class _FakeSystem extends SystemChannel {
  _FakeSystem({this.granted = false});

  bool granted;
  int notificationRequests = 0;

  @override
  Future<bool> notificationsGranted() async => granted;

  @override
  Future<bool> requestNotifications() async {
    notificationRequests++;
    granted = true;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SystemChannel', () {
    late List<String> calls;

    void mock(Future<Object?> Function(MethodCall call) handler) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('spotilark/system'),
            handler,
          );
    }

    setUp(() => calls = []);

    tearDown(() => mock((call) async => null));

    test('maps each Dart method onto the Kotlin side', () async {
      mock((call) async {
        calls.add(call.method);
        return switch (call.method) {
          'isIgnoringBatteryOptimizations' => false,
          'requestIgnoreBatteryOptimizations' => true,
          'notificationsGranted' => true,
          'requestNotifications' => false,
          _ => null,
        };
      });

      const channel = SystemChannel();
      expect(await channel.isIgnoringBatteryOptimizations(), isFalse);
      expect(await channel.requestIgnoreBatteryOptimizations(), isTrue);
      expect(await channel.notificationsGranted(), isTrue);
      expect(await channel.requestNotifications(), isFalse);
      await channel.openNotificationSettings();
      expect(calls, [
        'isIgnoringBatteryOptimizations',
        'requestIgnoreBatteryOptimizations',
        'notificationsGranted',
        'requestNotifications',
        'openNotificationSettings',
      ]);
    });

    test('platform errors degrade to false, never throw', () async {
      mock((call) async => throw PlatformException(code: 'system_error'));

      const channel = SystemChannel();
      expect(await channel.notificationsGranted(), isFalse);
      expect(await channel.isIgnoringBatteryOptimizations(), isFalse);
      expect(await channel.requestNotifications(), isFalse);
      await channel.openNotificationSettings(); // must not throw either
    });
  });

  group('NotificationPrompt', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() async => db.close());

    ProviderContainer container(_FakeSystem fake) {
      final c = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          systemChannelProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('asks once per install and records the ask', () async {
      final fake = _FakeSystem();
      final c = container(fake);

      await c.read(notificationPromptProvider).maybeRequest();
      expect(fake.notificationRequests, 1);
      expect(
        await AppSettingsStore(db).get('settings.notifications.asked'),
        '1',
      );

      await c.read(notificationPromptProvider).maybeRequest();
      expect(fake.notificationRequests, 1, reason: 'asked once only');
    });

    test('stays silent when the permission is already granted', () async {
      final fake = _FakeSystem(granted: true);
      final c = container(fake);

      await c.read(notificationPromptProvider).maybeRequest();
      expect(fake.notificationRequests, 0);
      expect(
        await AppSettingsStore(db).get('settings.notifications.asked'),
        '1',
      );
    });
  });
}
