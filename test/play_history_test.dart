// Play history tests for the Stats screen — verifies schema, writes, queries,
// streak logic, and that deleted/hidden tracks are excluded.
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';

TracksCompanion _track({
  required int id,
  required String title,
  required String artist,
  int durationMs = 100000,
  String album = '',
  int? albumId,
  bool isDeleted = false,
  bool isHidden = false,
  bool isUserHidden = false,
  bool isVideo = false,
}) =>
    TracksCompanion.insert(
      id: Value(id),
      title: title,
      artist: Value(artist),
      durationMs: Value(durationMs),
      album: Value(album),
      albumId: albumId != null ? Value(albumId) : const Value.absent(),
      isDeleted: Value(isDeleted),
      isHidden: Value(isHidden),
      isUserHidden: Value(isUserHidden),
      isVideo: Value(isVideo),
    );

PlayHistoryCompanion _playHistory({
  required int trackId,
  required int playedAtMs,
  int listenedMs = 0,
}) =>
    PlayHistoryCompanion.insert(
      trackId: trackId,
      playedAtMs: playedAtMs,
      listenedMs: Value(listenedMs),
    );

void main() {
  group('PlayHistory schema v13', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('recordPlay inserts row with context fields (all optional)', () async {
      // Insert a track first (FK target).
      await db.into(db.tracks).insert(_track(id: 1, title: 'Test Song', artist: 'Test Artist', album: 'Test Album', durationMs: 180000));

      // Call with all context params.
      await db.recordPlay(
        1,
        ctxKind: 'playlist',
        ctxId: 'pl_123',
        ctxTitle: 'My Playlist',
        ctxThumb: 'thumb_url',
      );

      // Call with no context params (defaults).
      await db.recordPlay(1);

      final rows = await db.select(db.playHistory).get();
      expect(rows.length, 2);

      final withCtx = rows.firstWhere((r) => r.ctxKind == 'playlist');
      expect(withCtx.ctxKind, 'playlist');
      expect(withCtx.ctxId, 'pl_123');
      expect(withCtx.ctxTitle, 'My Playlist');
      expect(withCtx.ctxThumb, 'thumb_url');

      final withoutCtx = rows.firstWhere((r) => r.ctxKind == '');
      expect(withoutCtx.ctxKind, '');
      expect(withoutCtx.ctxId, '');
      expect(withoutCtx.ctxTitle, '');
      expect(withoutCtx.ctxThumb, '');
    });

    test('recordPlay round-trips track metadata via join', () async {
      await db.into(db.tracks).insert(_track(id: 2, title: 'Roundtrip', artist: 'Artist X', album: 'Album Y', durationMs: 200000));
      await db.recordPlay(2, ctxKind: 'album', ctxId: 'alb_1');

      final row = await (db.select(db.playHistory)
            ..where((ph) => ph.trackId.equals(2))
            ..limit(1))
          .getSingle();
      expect(row.trackId, 2);
      expect(row.ctxKind, 'album');
      expect(row.ctxId, 'alb_1');
    });
  });

  group('recordListened accumulates into play_history with cap', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('adds delta to newest play_history row', () async {
      await db.into(db.tracks).insert(_track(id: 10, title: 'Song A', artist: 'Artist A', durationMs: 100000));
      await db.recordPlay(10);

      // First listen chunk: 30s
      await db.recordListened(10, 30000);
      // Second listen chunk: 20s
      await db.recordListened(10, 20000);

      final history = await db.select(db.playHistory).getSingle();
      expect(history.listenedMs, 50000); // 30s + 20s

      // Track total also updated
      final track = await db.select(db.tracks).getSingle();
      expect(track.listenedMs, 50000);
    });

    test('respects duration cap (never exceeds track.durationMs)', () async {
      await db.into(db.tracks).insert(_track(id: 11, title: 'Short Song', artist: 'Artist B', durationMs: 60000));
      await db.recordPlay(11);

      // Listen for more than the track duration
      await db.recordListened(11, 90000); // 90s > 60s cap

      final history = await db.select(db.playHistory).getSingle();
      expect(history.listenedMs, 60000); // capped at duration
    });

    test('caps at 6 hours when durationMs is 0', () async {
      await db.into(db.tracks).insert(_track(id: 12, title: 'Unknown Duration', artist: 'Artist C', durationMs: 0));
      await db.recordPlay(12);

      // Listen for 7 hours
      await db.recordListened(12, 7 * 3600000);

      final history = await db.select(db.playHistory).getSingle();
      expect(history.listenedMs, 6 * 3600000); // capped at 6 hours
    });

    test('only updates the newest play_history row for that track', () async {
      await db.into(db.tracks).insert(_track(id: 13, title: 'Multi Play', artist: 'Artist D', durationMs: 300000));
      // First play
      await db.recordPlay(13);
      // Wait a bit to ensure different playedAtMs
      await Future.delayed(const Duration(milliseconds: 10));
      // Second play
      await db.recordPlay(13);

      // Listen should only affect the newest (second) row
      await db.recordListened(13, 50000);

      final rows = await (db.select(db.playHistory)
            ..where((ph) => ph.trackId.equals(13))
            ..orderBy([(ph) => OrderingTerm.desc(ph.playedAtMs)]))
          .get();

      expect(rows.length, 2);
      expect(rows[0].listenedMs, 50000); // newest got the delta
      expect(rows[1].listenedMs, 0); // oldest unchanged
    });

    test('negative/zero delta is ignored', () async {
      await db.into(db.tracks).insert(_track(id: 14, title: 'No Delta', artist: 'Artist E', durationMs: 100000));
      await db.recordPlay(14);
      await db.recordListened(14, 0);
      await db.recordListened(14, -1000);

      final history = await db.select(db.playHistory).getSingle();
      expect(history.listenedMs, 0);
    });

    test('never throws — wrapped in try/catch', () async {
      // No track inserted, FK would fail — but recordListened must not throw.
      await expectLater(db.recordListened(999, 10000), completes);
    });
  });

  group('recentPlays', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('returns newest first, respects limit', () async {
      for (var i = 1; i <= 5; i++) {
        await db.into(db.tracks).insert(_track(id: i, title: 'Song $i', artist: 'Artist $i', durationMs: 100000));
        await db.recordPlay(i);
        await Future.delayed(const Duration(milliseconds: 5));
      }

      final recent = await db.recentPlays(limit: 3);
      expect(recent.length, 3);
      // Newest first: song 5, 4, 3
      expect(recent[0].trackId, 5);
      expect(recent[1].trackId, 4);
      expect(recent[2].trackId, 3);
    });

    test('excludes deleted, user-hidden, and video tracks (per getPlaysOnThisDay)', () async {
      // Visible audio track
      await db.into(db.tracks).insert(_track(id: 1, title: 'Visible', artist: 'Artist', durationMs: 100000));
      // Deleted
      await db.into(db.tracks).insert(_track(id: 2, title: 'Deleted', artist: 'Artist', durationMs: 100000, isDeleted: true));
      // Scanner hidden (NOT excluded per getPlaysOnThisDay)
      await db.into(db.tracks).insert(_track(id: 3, title: 'Hidden', artist: 'Artist', durationMs: 100000, isHidden: true));
      // User hidden
      await db.into(db.tracks).insert(_track(id: 4, title: 'UserHidden', artist: 'Artist', durationMs: 100000, isUserHidden: true));
      // Video
      await db.into(db.tracks).insert(_track(id: 5, title: 'Video', artist: 'Artist', durationMs: 100000, isVideo: true));

      for (var i = 1; i <= 5; i++) {
        await db.recordPlay(i);
      }

      // getPlaysOnThisDay only filters: is_deleted, is_video, is_user_hidden
      // So hidden (scanner) tracks ARE included, user-hidden are NOT.
      final recent = await db.recentPlays(limit: 10);
      expect(recent.length, 2); // visible + scanner-hidden
      expect(recent.map((r) => r.trackId).toSet(), {1, 3});
    });

    test('includes ctx fields in result', () async {
      await db.into(db.tracks).insert(_track(id: 1, title: 'Ctx Song', artist: 'Ctx Artist', durationMs: 100000));
      await db.recordPlay(1, ctxKind: 'search', ctxId: 'query_1', ctxTitle: 'Search Results', ctxThumb: 'thumb');

      final recent = await db.recentPlays(limit: 1);
      expect(recent.length, 1);
      expect(recent[0].ctxKind, 'search');
      expect(recent[0].ctxId, 'query_1');
      expect(recent[0].ctxTitle, 'Search Results');
      expect(recent[0].ctxThumb, 'thumb');
    });
  });

  group('listenStats', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('computes plays, listenedSeconds, distinctSongs, distinctArtists', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      // Track 1: played twice, 50s listened total
      await db.into(db.tracks).insert(_track(id: 1, title: 'Song One', artist: 'Artist A', durationMs: 180000));
      await db.recordPlay(1);
      await db.recordListened(1, 30000);
      await db.recordPlay(1);
      await db.recordListened(1, 20000);

      // Track 2: played once, 0 listened (skipped)
      await db.into(db.tracks).insert(_track(id: 2, title: 'Song Two', artist: 'Artist B', durationMs: 200000));
      await db.recordPlay(2);
      // No recordListened — skipped

      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      expect(stats.plays, 3);
      expect(stats.listenedSeconds, 50); // 50s actually listened
      expect(stats.distinctSongs, 2);
      expect(stats.distinctArtists, 2);
    });

    test('topSongs ordered by plays desc, then seconds desc', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      await db.into(db.tracks).insert(_track(id: 1, title: 'A', artist: 'Art', durationMs: 100000));
      await db.into(db.tracks).insert(_track(id: 2, title: 'B', artist: 'Art', durationMs: 100000));
      await db.into(db.tracks).insert(_track(id: 3, title: 'C', artist: 'Art', durationMs: 100000));

      // Song 1: 3 plays, 60s
      await db.recordPlay(1); await db.recordListened(1, 20000);
      await db.recordPlay(1); await db.recordListened(1, 20000);
      await db.recordPlay(1); await db.recordListened(1, 20000);

      // Song 2: 2 plays, 90s (more seconds but fewer plays)
      await db.recordPlay(2); await db.recordListened(2, 45000);
      await db.recordPlay(2); await db.recordListened(2, 45000);

      // Song 3: 1 play, 10s
      await db.recordPlay(3); await db.recordListened(3, 10000);

      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      expect(stats.topSongs.length, 3);
      expect(stats.topSongs[0].trackId, 1);
      expect(stats.topSongs[0].plays, 3);
      expect(stats.topSongs[1].trackId, 2);
      expect(stats.topSongs[1].plays, 2);
      expect(stats.topSongs[2].trackId, 3);
      expect(stats.topSongs[2].plays, 1);
    });

    test('topSongs seconds: uses listened_ms when >0, else falls back to plays*duration', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      // Track with listened_ms > 0
      await db.into(db.tracks).insert(_track(id: 1, title: 'Listened', artist: 'A', durationMs: 300000));
      await db.recordPlay(1);
      await db.recordListened(1, 50000); // 50s listened

      // Track with listened_ms == 0 (skipped) — duration 180s
      await db.into(db.tracks).insert(_track(id: 2, title: 'Skipped', artist: 'A', durationMs: 180000));
      await db.recordPlay(2);
      // No recordListened

      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      final listenedSong = stats.topSongs.firstWhere((s) => s.trackId == 1);
      final skippedSong = stats.topSongs.firstWhere((s) => s.trackId == 2);

      expect(listenedSong.seconds, 50); // actual listened
      expect(skippedSong.seconds, 180); // fallback: 1 play * 180s duration
    });

    test('topArtists includes representative albumId/trackId', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      await db.into(db.tracks).insert(_track(id: 1, title: 'S1', artist: 'Artist X', albumId: 100, durationMs: 100000));
      await db.recordPlay(1);

      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      expect(stats.topArtists.length, 1);
      expect(stats.topArtists[0].artist, 'Artist X');
      expect(stats.topArtists[0].albumId, 100);
      expect(stats.topArtists[0].trackId, 1);
    });

    test('byDaySeconds length equals dayBuckets, index 0 = today', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      await db.into(db.tracks).insert(_track(id: 1, title: 'Today Song', artist: 'A', durationMs: 60000));
      await db.recordPlay(1);
      await db.recordListened(1, 30000);

      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      expect(stats.byDaySeconds.length, 7);
      expect(stats.byDaySeconds[0], 30); // today has 30s
      // Other days should be 0
      for (var i = 1; i < 7; i++) {
        expect(stats.byDaySeconds[i], 0);
      }
    });

    test('byHourSeconds length 24, index = local hour', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      await db.into(db.tracks).insert(_track(id: 1, title: 'Hour Song', artist: 'A', durationMs: 60000));
      await db.recordPlay(1);
      await db.recordListened(1, 45000);

      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      expect(stats.byHourSeconds.length, 24);
      final currentHour = DateTime.now().hour;
      expect(stats.byHourSeconds[currentHour], 45);
    });

    test('excludes deleted, user-hidden, video tracks (per getPlaysOnThisDay)', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;

      await db.into(db.tracks).insert(_track(id: 1, title: 'Good', artist: 'A', durationMs: 100000));
      await db.into(db.tracks).insert(_track(id: 2, title: 'Deleted', artist: 'A', durationMs: 100000, isDeleted: true));
      await db.into(db.tracks).insert(_track(id: 3, title: 'Hidden', artist: 'A', durationMs: 100000, isHidden: true));
      await db.into(db.tracks).insert(_track(id: 4, title: 'UserHidden', artist: 'A', durationMs: 100000, isUserHidden: true));
      await db.into(db.tracks).insert(_track(id: 5, title: 'Video', artist: 'A', durationMs: 100000, isVideo: true));

      for (var i = 1; i <= 5; i++) {
        await db.recordPlay(i);
        await db.recordListened(i, 10000);
      }

      // getPlaysOnThisDay only filters: is_deleted, is_video, is_user_hidden
      // So hidden (scanner) tracks ARE included, user-hidden are NOT.
      final stats = await db.listenStats(sinceMs: weekAgo, dayBuckets: 7);

      expect(stats.plays, 2); // good + scanner-hidden
      expect(stats.distinctSongs, 2);
      expect(stats.distinctArtists, 1);
    });
  });

  group('listeningStreak', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> _playOnDay(int daysAgo, {int trackId = 1}) async {
      final now = DateTime.now();
      final targetDay = DateTime(now.year, now.month, now.day).subtract(Duration(days: daysAgo));
      final ms = targetDay.millisecondsSinceEpoch;

      await db.into(db.tracks).insert(_track(id: trackId, title: 'Song $trackId', artist: 'Artist', durationMs: 100000));
      // Manually insert with specific playedAtMs to simulate historical plays
      await db.into(db.playHistory).insert(_playHistory(trackId: trackId, playedAtMs: ms + 43200000, listenedMs: 30000));
    }

    test('today + yesterday = streak 2', () async {
      await _playOnDay(0, trackId: 1); // today
      await _playOnDay(1, trackId: 2); // yesterday

      final streak = await db.listeningStreak();
      expect(streak, 2);
    });

    test('only yesterday = streak 1 (yesterday-only counts)', () async {
      await _playOnDay(1, trackId: 1); // yesterday only

      final streak = await db.listeningStreak();
      expect(streak, 1);
    });

    test('gap breaks streak', () async {
      await _playOnDay(0, trackId: 1); // today
      await _playOnDay(1, trackId: 2); // yesterday
      await _playOnDay(3, trackId: 3); // 3 days ago (gap at 2 days ago)

      final streak = await db.listeningStreak();
      expect(streak, 2); // today + yesterday only
    });

    test('no plays today or yesterday = 0', () async {
      await _playOnDay(5, trackId: 1); // 5 days ago only

      final streak = await db.listeningStreak();
      expect(streak, 0);
    });

    test('consecutive days back from yesterday', () async {
      await _playOnDay(1, trackId: 1); // yesterday
      await _playOnDay(2, trackId: 2); // 2 days ago
      await _playOnDay(3, trackId: 3); // 3 days ago

      final streak = await db.listeningStreak();
      expect(streak, 3);
    });
  });

  group('historyCount', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('counts only visible tracks (per getPlaysOnThisDay filters)', () async {
      await db.into(db.tracks).insert(_track(id: 1, title: 'Good', artist: 'A', durationMs: 100000));
      await db.into(db.tracks).insert(_track(id: 2, title: 'Deleted', artist: 'A', durationMs: 100000, isDeleted: true));
      await db.into(db.tracks).insert(_track(id: 3, title: 'Hidden', artist: 'A', durationMs: 100000, isHidden: true));
      await db.into(db.tracks).insert(_track(id: 4, title: 'UserHidden', artist: 'A', durationMs: 100000, isUserHidden: true));
      await db.into(db.tracks).insert(_track(id: 5, title: 'Video', artist: 'A', durationMs: 100000, isVideo: true));

      for (var i = 1; i <= 5; i++) {
        await db.recordPlay(i);
      }

      // getPlaysOnThisDay only filters: is_deleted, is_video, is_user_hidden
      // So hidden (scanner) tracks ARE included, user-hidden are NOT.
      final count = await db.historyCount();
      expect(count, 2); // good + scanner-hidden
    });
  });

  group('prunePlayHistory', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('deletes rows older than keepDays', () async {
      await db.into(db.tracks).insert(_track(id: 1, title: 'Old', artist: 'A', durationMs: 100000));
      await db.into(db.tracks).insert(_track(id: 2, title: 'New', artist: 'A', durationMs: 100000));

      final oldMs = DateTime.now().millisecondsSinceEpoch - 800 * 86400000; // 800 days ago
      final newMs = DateTime.now().millisecondsSinceEpoch - 100 * 86400000; // 100 days ago

      await db.into(db.playHistory).insert(_playHistory(trackId: 1, playedAtMs: oldMs, listenedMs: 10000));
      await db.into(db.playHistory).insert(_playHistory(trackId: 2, playedAtMs: newMs, listenedMs: 10000));

      await db.prunePlayHistory(keepDays: 730);

      final remaining = await db.select(db.playHistory).get();
      expect(remaining.length, 1);
      expect(remaining[0].trackId, 2);
    });
  });
}
