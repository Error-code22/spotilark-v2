// M11 R5 — recognition history repository tests.
// Fresh in-memory DB per test; covers schema, CRUD, prune, order, clear, key lookup.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/identify/data/recognition_history.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async => db.close());

  RecognitionRecord makeRecord({
    int? id,
    String shazamKey = 'key',
    String title = 'Title',
    String artist = 'Artist',
    String album = 'Album',
    String? artworkUrl,
    double score = 0.9,
    int? matchedTrackId,
    String deviceLabel = 'device',
    int clipMs = 6000,
    int? createdAtMs,
  }) {
    return RecognitionRecord(
      id: id,
      shazamKey: shazamKey,
      title: title,
      artist: artist,
      album: album,
      artworkUrl: artworkUrl,
      score: score,
      matchedTrackId: matchedTrackId,
      deviceLabel: deviceLabel,
      clipMs: clipMs,
      createdAtMs: createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  group('recognitions table', () {
    test('fresh DB creates the table', () async {
      final tables = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'recognitions'",
          )
          .getSingleOrNull();
      expect(tables, isNotNull);
    });

    test('fresh DB creates the created_at_ms index', () async {
      final index = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name = 'idx_recognitions_created_at_ms_desc'",
          )
          .getSingleOrNull();
      expect(index, isNotNull);
    });

    test(
      'insert/list round-trip preserves every field including nulls',
      () async {
        final record = makeRecord(
          shazamKey: 'shazam-123',
          title: 'Song Title',
          artist: 'Artist Name',
          album: 'Album Name',
          artworkUrl: 'https://example.com/art.jpg',
          score: 0.94,
          matchedTrackId: 42,
          deviceLabel: 'Pixel 8',
          clipMs: 6200,
          createdAtMs: 1_700_000_000_000,
        );

        final id = await db.insertRecognition(record);
        expect(id, greaterThan(0));

        final list = await db.listRecognitions();
        expect(list, hasLength(1));

        final saved = list.first;
        expect(saved.id, id);
        expect(saved.shazamKey, 'shazam-123');
        expect(saved.title, 'Song Title');
        expect(saved.artist, 'Artist Name');
        expect(saved.album, 'Album Name');
        expect(saved.artworkUrl, 'https://example.com/art.jpg');
        expect(saved.score, 0.94);
        expect(saved.matchedTrackId, 42);
        expect(saved.deviceLabel, 'Pixel 8');
        expect(saved.clipMs, 6200);
        expect(saved.createdAtMs, 1_700_000_000_000);
      },
    );

    test('null artworkUrl and matchedTrackId round-trip correctly', () async {
      final record = makeRecord(artworkUrl: null, matchedTrackId: null);

      final id = await db.insertRecognition(record);
      final list = await db.listRecognitions();
      expect(list, hasLength(1));
      expect(list.first.artworkUrl, isNull);
      expect(list.first.matchedTrackId, isNull);
      expect(list.first.id, id);
    });

    test('prune: insert 101 rows keeps newest 100, oldest is gone', () async {
      final baseTime = 1_700_000_000_000;
      for (var i = 0; i < 101; i++) {
        await db.insertRecognition(
          makeRecord(shazamKey: 'key-$i', createdAtMs: baseTime + i * 1000),
        );
      }

      final list = await db.listRecognitions(limit: 200);
      expect(list, hasLength(100));

      // The oldest (key-0) should be pruned; newest is key-100.
      final keys = list.map((r) => r.shazamKey).toList();
      expect(keys.first, 'key-100');
      expect(keys.last, 'key-1');
      expect(keys, isNot(contains('key-0')));

      // The 101st insert still returned a valid id.
      final lastId = await db.insertRecognition(
        makeRecord(shazamKey: 'key-101', createdAtMs: baseTime + 101 * 1000),
      );
      expect(lastId, greaterThan(0));

      // Count stays at 100.
      final list2 = await db.listRecognitions(limit: 200);
      expect(list2, hasLength(100));
    });

    test(
      'order: newest createdAtMs first; equal timestamps tie-break by id DESC',
      () async {
        final baseTime = 1_700_000_000_000;
        // Insert three with same timestamp, different ids (auto-increment ensures id order).
        await db.insertRecognition(
          makeRecord(shazamKey: 'a', createdAtMs: baseTime),
        );
        await db.insertRecognition(
          makeRecord(shazamKey: 'b', createdAtMs: baseTime),
        );
        await db.insertRecognition(
          makeRecord(shazamKey: 'c', createdAtMs: baseTime),
        );

        final list = await db.listRecognitions();
        expect(list, hasLength(3));
        // Highest id (last inserted) comes first for equal timestamps.
        expect(list[0].shazamKey, 'c');
        expect(list[1].shazamKey, 'b');
        expect(list[2].shazamKey, 'a');

        // Now insert one with a newer timestamp — it should be first.
        await db.insertRecognition(
          makeRecord(shazamKey: 'd', createdAtMs: baseTime + 1000),
        );
        final list2 = await db.listRecognitions();
        expect(list2.first.shazamKey, 'd');
        expect(list2[1].shazamKey, 'c');
      },
    );

    test(
      'clearRecognitions empties table, resets sequence, other tables untouched',
      () async {
        // Insert some recognitions.
        for (var i = 0; i < 5; i++) {
          await db.insertRecognition(makeRecord(shazamKey: 'key-$i'));
        }
        expect((await db.listRecognitions()), hasLength(5));

        // Also insert a track to verify other tables are untouched.
        await db
            .into(db.tracks)
            .insert(
              TracksCompanion.insert(id: const Value(999), title: 'Test Track'),
            );

        await db.clearRecognitions();

        // Recognitions table is empty.
        expect((await db.listRecognitions()), isEmpty);

        // Next insert gets id = 1 (sequence reset).
        final newId = await db.insertRecognition(
          makeRecord(shazamKey: 'fresh'),
        );
        expect(newId, 1);

        // Tracks table still has our row.
        final track = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(999))).getSingleOrNull();
        expect(track, isNotNull);
        expect(track!.title, 'Test Track');
      },
    );

    test(
      'latestRecognitionForKey returns newest match, null for unknown/empty key',
      () async {
        final baseTime = 1_700_000_000_000;
        await db.insertRecognition(
          makeRecord(shazamKey: 'same', createdAtMs: baseTime),
        );
        await db.insertRecognition(
          makeRecord(shazamKey: 'same', createdAtMs: baseTime + 1000),
        );
        await db.insertRecognition(
          makeRecord(shazamKey: 'other', createdAtMs: baseTime),
        );

        final latest = await db.latestRecognitionForKey('same');
        expect(latest, isNotNull);
        expect(latest!.shazamKey, 'same');
        expect(latest.createdAtMs, baseTime + 1000); // newest of the two

        final other = await db.latestRecognitionForKey('other');
        expect(other, isNotNull);
        expect(other!.shazamKey, 'other');

        // Unknown key returns null.
        expect(await db.latestRecognitionForKey('unknown'), isNull);

        // Empty key returns null.
        expect(await db.latestRecognitionForKey(''), isNull);
      },
    );
  });
}
