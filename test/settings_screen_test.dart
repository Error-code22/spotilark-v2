// M8a — settings hub UI (Lark §11.1): the theme sheet applies mode + accent
// to the row live; the sleep-timer dialog arms presets/custom and the row
// (Lark's `tv_time`) counts down.
//
// TRAP: never pumpAndSettle while a sleep timer is armed — each fake second
// schedules the countdown row's frame, so settle loops until its 10-minute
// timeout. Use fixed pumps whenever the timer is active; end every test with
// the timer Off (belt: ProviderScope teardown also disposes the ticker).
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/platform/system_channel.dart';
import 'package:spotilark/core/platform/system_providers.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/settings/presentation/settings_screen.dart';
import 'package:spotilark/features/settings/presentation/theme_screen.dart';

late AppDatabase db;

/// M8f — the Playback rows ask Android about battery optimization and the
/// notification permission; both must be faked here (an unmocked channel
/// never answers under fakeAsync).
class _FakeSystem extends SystemChannel {
  bool batteryIgnored = false;
  bool granted = false;
  int batteryRequests = 0;
  int notificationRequests = 0;

  @override
  Future<bool> isIgnoringBatteryOptimizations() async => batteryIgnored;

  @override
  Future<bool> requestIgnoreBatteryOptimizations() async {
    batteryRequests++;
    batteryIgnored = true;
    return true;
  }

  @override
  Future<bool> notificationsGranted() async => granted;

  @override
  Future<bool> requestNotifications() async {
    notificationRequests++;
    granted = true;
    return true;
  }
}

Future<void> pumpSettings(
  WidgetTester tester, {
  Stream<int>? hiddenCount,
  SystemChannel? system,
}) async {
  // Phone-shaped surface: the Lark §10 dialog holds 8 rows, and the default
  // 800×600 test window is far shorter than any real device — without this
  // the dialog overflows (and its last rows fall outside the hit area).
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: '/settings',
    routes: [
      GoRoute(
        path: '/settings',
        builder: (_, _) => const SettingsScreen(),
        routes: [
          GoRoute(path: 'theme', builder: (_, _) => const ThemeScreen()),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // Settings watches a LIVE drift stream (hiddenCountProvider, M8c).
        // Under fakeAsync that subscription leaves drift's stream-cache timer
        // pending at teardown ("A Timer is still pending…"). Default to a
        // constant; the restore test supplies its own controllable stream.
        // (Riverpod 3 throws on a provider overridden twice, so this is a
        // parameter rather than an appended override.)
        hiddenCountProvider.overrideWith(
          (ref) => hiddenCount ?? Stream.value(0),
        ),
        hiddenFileCountProvider.overrideWith((ref) => Stream.value(0)),
        systemChannelProvider.overrideWithValue(system ?? _FakeSystem()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

/// Dialog-scoped finder: several labels (e.g. "Off") also live on the rows
/// behind the dialog, which would make a bare tap ambiguous.
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  testWidgets('theme page previews density and applies mode and accent', (
    tester,
  ) async {
    await pumpSettings(tester);
    expect(
      find.textContaining('System · Lark Yellow · Medium'),
      findsOneWidget,
    );

    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    expect(find.byType(ThemeScreen), findsOneWidget);
    expect(find.text('View style'), findsOneWidget);

    final medium = tester
        .getSize(find.byKey(const ValueKey('theme-preview-mini-Songs')))
        .height;
    await tester.tap(find.text('Small'));
    await tester.pumpAndSettle();
    final small = tester
        .getSize(find.byKey(const ValueKey('theme-preview-mini-Songs')))
        .height;
    expect(small, lessThan(medium));

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sky'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Dark · Sky · Small'), findsOneWidget);
    expect(await AppSettingsStore(db).get('settings.density'), 'small');
  });

  testWidgets('sleep timer dialog arms a preset and the row counts down', (
    tester,
  ) async {
    await pumpSettings(tester);
    expect(find.text('Off'), findsOneWidget);

    await tester.tap(find.text('Sleep timer'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(_inDialog('15 min'));
    await tester.pump(); // dialog pops — no settle: the ticker is now live
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('15:00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('14:59'), findsOneWidget);

    // Reopen while armed — fixed pumps again.
    await tester.tap(find.text('Sleep timer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(_inDialog('Off'));
    await tester.pump(); // cancel() runs before the pop animation
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AlertDialog), findsNothing);

    await tester.pump(const Duration(seconds: 5)); // no ghost ticks
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('custom sleep timer uses steppers and the Set timer button', (
    tester,
  ) async {
    await pumpSettings(tester);

    await tester.tap(find.text('Sleep timer'));
    await tester.pumpAndSettle();

    await tester.tap(_inDialog('Custom'));
    await tester.pump();
    expect(find.text('1 h'), findsOneWidget);
    expect(find.text('00 m'), findsOneWidget);
    expect(find.text('Set timer'), findsOneWidget);

    // Two taps on the MINUTE stepper's add (the last Icons.add in order).
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pump();
    expect(find.text('02 m'), findsOneWidget);

    await tester.tap(find.text('Set timer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('1:02:00'), findsOneWidget);

    // Turn it off so no ticker outlives the test.
    await tester.tap(find.text('Sleep timer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(_inDialog('Off'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('removed songs row shows the trash count', (tester) async {
    // The live counts come from drift streams; controllable constants keep
    // the stream cache from outliving the test. Per-item restore is covered
    // by hidden_tracks_test and the Removed songs screen.
    final counts = StreamController<int>();
    addTearDown(counts.close);
    counts.add(2);

    await pumpSettings(tester, hiddenCount: counts.stream);
    expect(find.text('Removed songs'), findsOneWidget);
    expect(find.textContaining('2 items'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('scan filter persists and updates its subtitle', (tester) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(find.text('Scan filters'), 300);

    await tester.tap(find.text('Scan filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 seconds'));
    await tester.pumpAndSettle();

    expect(find.text('Hide audio shorter than 30 seconds'), findsOneWidget);
    expect(
      await AppSettingsStore(db).get('settings.scan.minDurationMs'),
      '30000',
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lyrics online switch toggles and persists', (tester) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(find.text('Search lyrics online'), 300);
    // The settings list grew (Offline section), so the row can stop half
    // scrolled at the bottom edge; make sure the tap lands on it.
    await tester.ensureVisible(find.text('Search lyrics online'));
    await tester.pumpAndSettle();

    expect(find.text('Search lyrics online'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(
        find.byWidgetPredicate((w) =>
            w is SwitchListTile && (w.title as Text).data == 'Search lyrics online'),
      ).value,
      isTrue,
      reason: 'Lark fetches by default',
    );

    await tester.tap(find.text('Search lyrics online'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<SwitchListTile>(
        find.byWidgetPredicate((w) =>
            w is SwitchListTile && (w.title as Text).data == 'Search lyrics online'),
      ).value,
      isFalse,
    );
    expect(await AppSettingsStore(db).get('settings.lyrics.online'), '0');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'prevent music stop requests the exemption and flips to allowed',
    (tester) async {
      final system = _FakeSystem();
      await pumpSettings(tester, system: system);
      await tester.scrollUntilVisible(find.text('Prevent music stop'), 300);

      expect(find.text('Prevent music stop'), findsOneWidget);
      expect(find.textContaining('Tap to allow'), findsOneWidget);

      await tester.tap(find.text('Prevent music stop'));
      await tester.pumpAndSettle();

      expect(system.batteryRequests, 1);
      expect(find.textContaining('Allowed — Android'), findsOneWidget);
      expect(find.textContaining('Tap to allow'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('notifications row requests POST_NOTIFICATIONS and flips', (
    tester,
  ) async {
    final system = _FakeSystem();
    await pumpSettings(tester, system: system);
    await tester.scrollUntilVisible(find.text('Playback notifications'), 300);

    expect(find.text('Playback notifications'), findsOneWidget);
    expect(find.textContaining('Off — Android 13+'), findsOneWidget);

    await tester.tap(find.text('Playback notifications'));
    await tester.pumpAndSettle();

    expect(system.notificationRequests, 1);
    expect(find.textContaining('Allowed — lock-screen'), findsOneWidget);
    expect(find.textContaining('Off — Android 13+'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
