import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/onboarding/data/onboarding_providers.dart';
import 'package:spotilark/features/onboarding/presentation/onboarding_overlay.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('restore only shows the guide when the marker is missing', () async {
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    await container.read(onboardingSeenProvider.notifier).restore();
    expect(container.read(onboardingSeenProvider), isFalse);

    final second = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(second.dispose);
    await AppSettingsStore(db).set('settings.onboarding.seen', '1');
    await second.read(onboardingSeenProvider.notifier).restore();
    expect(second.read(onboardingSeenProvider), isTrue);
  });

  testWidgets('short landscape viewport scrolls instead of overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: Scaffold(body: OnboardingOverlay())),
      ),
    );

    expect(find.text('Your music is already here'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('One swipe to the player'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pages advance and Start listening persists the marker', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: Scaffold(body: OnboardingOverlay())),
      ),
    );

    expect(find.text('Your music is already here'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('One swipe to the player'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Make it sound like yours'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);

    const extraTitles = [
      'Stream it or save it',
      'Lyrics that keep up',
      'Videos, fully loaded',
      'Phone and PC, together',
    ];
    for (final title in extraTitles) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text('Start listening'), findsNothing);
    }

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Yours, backed up'), findsOneWidget);
    expect(find.text('Start listening'), findsOneWidget);

    await tester.tap(find.text('Start listening'));
    await tester.pumpAndSettle();

    expect(await AppSettingsStore(db).get('settings.onboarding.seen'), '1');
  });
}
