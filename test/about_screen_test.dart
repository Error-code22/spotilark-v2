// Session 26 — Settings → About shows the installed manifest identity (real
// version/build/package, not a Dart copy of pubspec) plus the licenses entry.
// The provider is overridden: package_info_plus is a platform channel and the
// point of the screen is the rendering contract.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/settings/data/settings_providers.dart';
import 'package:spotilark/features/settings/presentation/about_screen.dart';

Widget _host(AppInfo? info) {
  return ProviderScope(
    overrides: [appInfoProvider.overrideWith((ref) async => info)],
    child: const MaterialApp(home: AboutScreen()),
  );
}

void main() {
  testWidgets('shows version, build, package and licenses', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppInfo(
          appName: 'Spotilark',
          version: '1.0.0',
          buildNumber: '1',
          packageName: 'com.spotilark.app',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Version 1.0.0 (1)'), findsOneWidget);
    expect(find.text('1.0.0'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('com.spotilark.app'), findsOneWidget);

    await _scrollToLicenses(tester);
    expect(find.text('Open-source licenses'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('degrades to placeholders without package info', (tester) async {
    await tester.pumpWidget(_host(null));
    await tester.pumpAndSettle();

    expect(find.text('Version —'), findsOneWidget);

    await _scrollToLicenses(tester);
    expect(find.text('Open-source licenses'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows What\'s new section with at least one changelog bullet', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AppInfo(
          appName: 'Spotilark',
          version: '1.1.1',
          buildNumber: '2003',
          packageName: 'com.spotilark.app',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll to the "What's new" section
    await tester.scrollUntilVisible(
      find.text("What's new"),
      300,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();

    // Verify the section header and at least one bullet from the latest release
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text('v1.1.1'), findsOneWidget);
    expect(find.text('Dec 2026'), findsWidgets);
    // At least one bullet from the latest (1.1.1) entry should be visible.
    expect(
      find.text(
        'Long mixes and narrations (10+ min) no longer jump back to saved '
        'checkpoints — online and offline',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

/// The About page now tells the logo story, so the licenses row sits below the
/// first viewport. Scroll it into the built range before asserting.
Future<void> _scrollToLicenses(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text('Open-source licenses'),
    300,
    scrollable: find.byType(Scrollable),
  );
  await tester.pumpAndSettle();
}
