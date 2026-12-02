/// Riverpod wiring for Memories ("On this day").
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';

/// Queries play history for "On this day" — tracks played on this month/day
/// in any previous year.
final memoriesProvider =
    FutureProvider<List<PlayOnThisDayRow>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getPlaysOnThisDay();
});

/// Whether there is any "On this day" history to show.
final hasMemoriesProvider = Provider<bool>((ref) {
  final async = ref.watch(memoriesProvider);
  return async.value?.isNotEmpty ?? false;
});
