// Attribution tests: the audio service only passes a track id, so the play row
// must pick up the origin left by the screen that started the queue.
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/playback/data/play_context.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    PlayContextHolder.reset();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db
        .into(db.tracks)
        .insert(
          TracksCompanion.insert(
            id: const Value(1),
            title: 'Song',
            artist: const Value('Artist'),
            durationMs: const Value(120000),
          ),
        );
  });

  tearDown(() async {
    PlayContextHolder.reset();
    await db.close();
  });

  test(
    'recordPlayWithContext writes the held context onto the play row',
    () async {
      PlayContextHolder.set(
        const PlayContext(
          kind: 'playlist',
          id: '42',
          title: 'Road trip',
          thumb: '/covers/road.jpg',
        ),
      );

      await recordPlayWithContext(db, 1);

      final plays = await db.recentPlays(limit: 5);
      expect(plays, hasLength(1));
      expect(plays.single.ctxKind, 'playlist');
      expect(plays.single.ctxId, '42');
      expect(plays.single.ctxTitle, 'Road trip');
      expect(plays.single.ctxThumb, '/covers/road.jpg');
    },
  );

  test(
    'recordPlayWithContext without a context writes empty strings',
    () async {
      await recordPlayWithContext(db, 1);

      final plays = await db.recentPlays(limit: 5);
      expect(plays.single.ctxKind, '');
      expect(plays.single.ctxId, '');
      expect(plays.single.ctxTitle, '');
      expect(plays.single.ctxThumb, '');
    },
  );

  test('a later play never reuses the previous origin', () async {
    PlayContextHolder.set(const PlayContext(kind: 'album', title: 'First'));
    await recordPlayWithContext(db, 1);

    PlayContextHolder.set(null);
    await recordPlayWithContext(db, 1);

    final plays = await db.recentPlays(limit: 5);
    expect(plays[0].ctxKind, '');
    expect(plays[1].ctxKind, 'album');
    expect(plays[1].ctxTitle, 'First');
  });
}
