import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// The single [AppDatabase] instance for the whole app.
///
/// KeptAlive so the connection isn't reopened on every provider rebuild.
/// Screens never construct their own database — they watch/override this
/// (PLAN.md §3.1: screens never touch the database directly).
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = createDatabase();
  ref.onDispose(db.close);
  return db;
});
