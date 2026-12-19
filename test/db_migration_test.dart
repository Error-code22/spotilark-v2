import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';

void main() {
  test('schema v7 upgrades in place and moves memberships to entries', () async {
    // Minimal v7-shaped database: tracks + the v5 playlist join table. Drift
    // runs the v8/v9 additive migrations and then the v10 playlist migration.
    final executor = NativeDatabase.memory(
      setup: (raw) {
        raw.execute(
          'CREATE TABLE tracks (id INTEGER NOT NULL PRIMARY KEY, '
          'title TEXT NOT NULL DEFAULT \'\')',
        );
        raw.execute(
          'CREATE TABLE playlists ('
          'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
          'name TEXT NOT NULL, '
          'created_at_ms INTEGER NOT NULL DEFAULT 0, '
          'cover_path TEXT NULL)',
        );
        raw.execute(
          'CREATE TABLE playlist_tracks ('
          'playlist_id INTEGER NOT NULL, '
          'track_id INTEGER NOT NULL, '
          'position INTEGER NOT NULL DEFAULT 0, '
          'PRIMARY KEY (playlist_id, track_id))',
        );
        raw.execute(
          "INSERT INTO playlists (id, name, created_at_ms) "
          "VALUES (1, 'Road trip', 0)",
        );
        raw.execute(
          'INSERT INTO playlist_tracks (playlist_id, track_id, position) '
          'VALUES (1, 1, 0)',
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

    final row =
        await (db.select(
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

    // v10 copies existing memberships into the unified table, preserving the
    // old order, and drops the join table.
    final entry = await db
        .customSelect(
          'SELECT playlist_id, position, source_key, track_id '
          'FROM playlist_entries',
        )
        .getSingle();
    expect(entry.read<int>('playlist_id'), 1);
    expect(entry.read<int>('position'), 0);
    expect(entry.read<String>('source_key'), 'local:1');
    expect(entry.read<int>('track_id'), 1);

    final oldTable = await db
        .customSelect(
          "SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name = 'playlist_tracks'",
        )
        .getSingleOrNull();
    expect(oldTable, isNull);

    final playlist = await db
        .customSelect('SELECT source_url FROM playlists WHERE id = 1')
        .getSingle();
    expect(playlist.readNullable<String>('source_url'), isNull);

    // v14 adds the local feedback outbox table.
    final feedbackTable = await db
        .customSelect(
          "SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name = 'feedback_reports'",
        )
        .getSingleOrNull();
    expect(feedbackTable, isNotNull);
  });
}
