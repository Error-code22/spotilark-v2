import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/presentation/duplicate_finder_screen.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  Future<void> open(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: DuplicateFinderScreen()),
      ),
    );
    // The library stream needs a frame with fake time to emit.
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 10));
    final closing = db.close();
    await tester.pump(const Duration(milliseconds: 10));
    await closing;
  }

  Future<void> seedDuplicates() => db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Midnight City',
      artist: const Value('M83'),
      durationMs: const Value(243000),
      bitrate: const Value(320),
      sizeBytes: const Value(9000000),
      folderPath: const Value('/music'),
      fileName: const Value('midnight.mp3'),
    ),
    TracksCompanion.insert(
      id: const Value(2),
      title: 'Midnight City',
      artist: const Value('M83'),
      durationMs: const Value(243400),
      bitrate: const Value(128),
      sizeBytes: const Value(4000000),
      folderPath: const Value('/downloads'),
      fileName: const Value('midnight-copy.mp3'),
    ),
  ]);

  testWidgets('shows the group and hides the copy after confirming', (
    tester,
  ) async {
    await seedDuplicates();
    await open(tester);

    expect(find.text('Midnight City'), findsOneWidget);
    expect(find.text('2 copies'), findsOneWidget);
    expect(find.text('Keep 1, remove 1 copy'), findsOneWidget);

    await tester.tap(find.text('Keep 1, remove 1 copy'));
    await tester.pumpAndSettle();

    expect(find.text('Remove 1 copy?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pump(const Duration(milliseconds: 20));

    // The hidden row disappears from the library and the screen falls back to
    // the empty state.
    expect(find.text('No duplicates found'), findsOneWidget);

    // A drift watch() cannot be awaited inside a widget test (it needs fake
    // time to emit); query the rows directly instead.
    final rows = await db.select(db.tracks).get();
    expect(rows.firstWhere((row) => row.id == 2).isUserHidden, isTrue);
    expect(rows.firstWhere((row) => row.id == 1).isUserHidden, isFalse);

    await close(tester);
  });
}
