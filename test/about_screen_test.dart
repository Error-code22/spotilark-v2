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
    expect(find.text('Open-source licenses'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('degrades to placeholders without package info', (tester) async {
    await tester.pumpWidget(_host(null));
    await tester.pumpAndSettle();

    expect(find.text('Version —'), findsOneWidget);
    expect(find.text('Open-source licenses'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
