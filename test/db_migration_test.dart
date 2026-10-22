import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';

void main() {
  test('schema v7 upgrades in place, adding lyrics and resume', () async {
    // Minimal v7-shaped database: the real app already has tracks; this test
    // only needs the foreign-key target plus the old user_version so drift
    // runs the additive v8 + v9 migrations.
    final executor = NativeDatabase.memory(
      setup: (raw) {
        raw.execute(
          'CREATE TABLE tracks (id INTEGER NOT NULL PRIMARY KEY, '
          'title TEXT NOT NULL DEFAULT \'\')',
        );
        raw.execute('PRAGMA user_version = 7');
      },
    );
    final db = AppDatabase.forTesting(executor);
    addTearDown(db.close);

    await db
        .into(db.tracks)
        .insert(TracksCompanion.insert(id: const Value(1), title: 'Song'));
    await db
        .into(db.trackLyrics)
        .insert(
          TrackLyricsCompanion.insert(
            trackId: const Value(1),
            content: '[00:01.00]after upgrade',
          ),
        );

    final row = await (db.select(
      db.trackLyrics,
    )..where((l) => l.trackId.equals(1))).getSingle();
    expect(row.content, '[00:01.00]after upgrade');

    // v9 creates the resume table additively. The full read/write behaviour is
    // covered against a current schema in resume_playback_test.dart.
    final resumeTable = await db
        .customSelect(
          "SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name = 'resume_positions'",
        )
        .getSingleOrNull();
    expect(resumeTable, isNotNull);
  });
}
