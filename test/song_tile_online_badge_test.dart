// Verifies the "online" cloud badge on SongTile rows.
//
// SongTile watches coverShapeProvider, which restores its setting from the
// database during build, so databaseProvider is overridden with an in-memory
// drift database — the same pattern as test/widget_test.dart.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/presentation/widgets/song_tile.dart';

Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox()); // unmount → cancel listeners
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  testWidgets('online SongTile shows the cloud badge on its cover art', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: Scaffold(
            body: SongTile(
              title: 'T',
              artist: 'A',
              durationMs: 60000,
              online: true,
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);

    await _closeDb(tester, db);
  });

  testWidgets('SongTile without online flag shows no cloud badge', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: Scaffold(
            body: SongTile(
              title: 'T',
              artist: 'A',
              durationMs: 60000,
              online: false,
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.cloud_outlined), findsNothing);

    await _closeDb(tester, db);
  });
}
