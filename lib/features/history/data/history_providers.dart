/// Riverpod wiring for local play history (Stats screen).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';

/// Time range for the Stats screen.
enum StatsRange {
  /// Last 7 days (week).
  week,

  /// Last 30 days (month).
  month,

  /// Last 365 days (year).
  year,
}

/// Converts [StatsRange] to (sinceMs, dayBuckets) for [AppDatabase.listenStats].
(int sinceMs, int dayBuckets) _rangeParams(StatsRange range) {
  final nowMs = DateTime.now().millisecondsSinceEpoch;
  switch (range) {
    case StatsRange.week:
      return (nowMs - 7 * 86400000, 7);
    case StatsRange.month:
      return (nowMs - 30 * 86400000, 30);
    case StatsRange.year:
      return (nowMs - 365 * 86400000, 365);
  }
}

/// Recent plays (newest 12) for the Stats screen header / recent list.
final recentPlaysProvider = FutureProvider<List<RecentPlayRow>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.recentPlays(limit: 12);
});

/// Aggregate listening stats for a time range (week/month/year).
final listenStatsProvider = FutureProvider.family<ListenStats, StatsRange>((
  ref,
  range,
) async {
  final db = ref.watch(databaseProvider);
  final (sinceMs, dayBuckets) = _rangeParams(range);
  return db.listenStats(sinceMs: sinceMs, dayBuckets: dayBuckets);
});

/// Consecutive local calendar days with ≥1 play, ending today or yesterday.
final listeningStreakProvider = FutureProvider<int>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.listeningStreak();
});

/// Total number of play_history rows (visible tracks only).
final historyCountProvider = FutureProvider<int>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.historyCount();
});
