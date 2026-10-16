// M0 smoke test — verifies the app boots and the library screen renders.
// Replaced by real feature tests as milestones land (PLAN.md §5).
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/presentation/library_screen.dart';

void main() {
  testWidgets('Library screen renders M0 foundation', (tester) async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: LibraryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Spotilark'), findsOneWidget);
    expect(find.text('M0 — Foundation'), findsOneWidget);

    // Scoped-rebuild demo: tapping increments only the counter.
    await tester.tap(find.text('Tap'));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    await db.close();
  });
}
