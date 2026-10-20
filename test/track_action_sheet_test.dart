import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/presentation/widgets/track_action_sheet.dart';

/// The action sheet keeps optimistic local like state, so toggling updates the
/// open sheet immediately instead of showing a stale snapshot until reopened.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  testWidgets('like action updates in place and can be toggled back', (
    tester,
  ) async {
    await db.applyScan([
      TracksCompanion.insert(
        id: const Value(1),
        title: 'One',
        artist: const Value('Artist'),
        durationMs: const Value(30000),
      ),
    ]);
    final track = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(1))).getSingle();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Center(
                child: ElevatedButton(
                  onPressed: () => showTrackActionSheet(context, ref, track),
                  child: const Text('Open actions'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open actions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Add to Liked'), findsOneWidget);

    await tester.tap(find.text('Add to Liked'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Remove from Liked'), findsOneWidget);
    expect(
      (await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(1))).getSingle()).isFavorite,
      isTrue,
    );

    await tester.tap(find.byIcon(Icons.favorite).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Add to Liked'), findsOneWidget);
    expect(
      (await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(1))).getSingle()).isFavorite,
      isFalse,
    );

    await tester.pumpWidget(const SizedBox());
  });
}
