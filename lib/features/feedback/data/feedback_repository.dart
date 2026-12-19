/// Local outbox for feedback reports.
library;

import 'package:drift/drift.dart';

import '../../../core/db/app_database.dart';
import 'feedback_models.dart';

class FeedbackRepository {
  FeedbackRepository(this._db);

  final AppDatabase _db;

  /// Saves a report locally before any network attempt.
  Future<FeedbackReport> enqueue({
    required String clientId,
    required FeedbackKind kind,
    required String title,
    required String details,
    required String? contact,
    required String appVersion,
    required String buildNumber,
    required String platform,
    required List<String> imagePaths,
    required int createdAtMs,
  }) async {
    final id = await _db
        .into(_db.feedbackReports)
        .insert(
          FeedbackReportsCompanion.insert(
            clientId: clientId,
            kind: kind.wireValue,
            title: Value(title),
            details: details,
            contact: Value(contact),
            appVersion: Value(appVersion),
            buildNumber: Value(buildNumber),
            platform: Value(platform),
            imagePaths: Value(encodeImagePaths(imagePaths)),
            status: const Value(FeedbackReport.pendingStatus),
            createdAtMs: createdAtMs,
          ),
        );
    final row = await (_db.select(
      _db.feedbackReports,
    )..where((t) => t.id.equals(id))).getSingle();
    return FeedbackReport.fromRow(row);
  }

  /// Oldest first, so reports upload in the order the user sent them.
  Future<List<FeedbackReport>> pending() async {
    final rows =
        await (_db.select(_db.feedbackReports)
              ..where((t) => t.status.equals(FeedbackReport.pendingStatus))
              ..orderBy([
                (t) => OrderingTerm(expression: t.createdAtMs),
                (t) => OrderingTerm(expression: t.id),
              ]))
            .get();
    return rows.map(FeedbackReport.fromRow).toList(growable: false);
  }

  Future<List<FeedbackReport>> recent({int limit = 25}) async {
    final rows =
        await (_db.select(_db.feedbackReports)
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.createdAtMs,
                  mode: OrderingMode.desc,
                ),
                (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
              ])
              ..limit(limit))
            .get();
    return rows.map(FeedbackReport.fromRow).toList(growable: false);
  }

  Future<void> markSynced(int id, {DateTime? at}) async {
    final clock = (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.feedbackReports)..where((t) => t.id.equals(id)))
        .write(
          FeedbackReportsCompanion(
            status: const Value(FeedbackReport.syncedStatus),
            syncedAtMs: Value(clock),
            lastError: const Value<String?>(null),
          ),
        );
  }

  Future<void> markFailed(int id, String error) async {
    await (_db.update(_db.feedbackReports)..where((t) => t.id.equals(id)))
        .write(
          FeedbackReportsCompanion(
            lastError: Value(_shorten(error)),
          ),
        );
  }

  Future<void> delete(int id) async {
    await (_db.delete(_db.feedbackReports)..where((t) => t.id.equals(id))).go();
  }

  String _shorten(String text) {
    final trimmed = text.trim();
    if (trimmed.length <= 500) return trimmed;
    return '${trimmed.substring(0, 497)}...';
  }
}
