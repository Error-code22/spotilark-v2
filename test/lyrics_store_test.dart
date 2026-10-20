import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/lyrics/lyrics_store.dart';

void main() {
  test('user lyrics round-trip through the SQLite lyrics table', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.applyScan([
      TracksCompanion.insert(id: const Value(1), title: 'Song'),
    ]);
    final store = LyricsStore(db);

    expect(await store.read(1), isNull);
    expect(
      await store.write(
        trackId: 1,
        content: '[00:10.00]first line',
        source: 'user',
      ),
      isTrue,
    );
    expect(await store.read(1), '[00:10.00]first line');

    final row = await (db.select(
      db.trackLyrics,
    )..where((t) => t.trackId.equals(1))).getSingleOrNull();
    expect(row?.source, 'user');

    // Empty text is the editor's "clear" action, not an empty stored document.
    expect(await store.write(trackId: 1, content: '   '), isTrue);
    expect(await store.read(1), isNull);
  });

  test('writing lyrics for a missing track is refused, not thrown', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LyricsStore(db);

    expect(
      await store.write(trackId: 999, content: '[00:01.00]orphan'),
      isFalse,
    );
    expect(await store.read(999), isNull);
  });
}
