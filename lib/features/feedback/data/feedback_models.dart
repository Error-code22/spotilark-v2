/// Domain models for bug reports and feature requests.
library;

import 'dart:convert';
import 'dart:math';

import '../../../core/db/app_database.dart' show FeedbackReportRow;

enum FeedbackKind {
  bug(
    wireValue: 'bug',
    label: 'Bug report',
    blurb: 'Something is broken or behaves oddly.',
    detailsLabel: 'What happened?',
    detailsHint:
        'Tell us what you did, what you expected, and what happened instead. '
        'Mention the song, screen or file if it matters.',
  ),
  feature(
    wireValue: 'feature',
    label: 'Feature request',
    blurb: 'An idea that would make Spotilark better.',
    detailsLabel: 'What would you like?',
    detailsHint:
        'Describe the feature and how you would use it. Examples help a lot.',
  );

  const FeedbackKind({
    required this.wireValue,
    required this.label,
    required this.blurb,
    required this.detailsLabel,
    required this.detailsHint,
  });

  final String wireValue;
  final String label;
  final String blurb;
  final String detailsLabel;
  final String detailsHint;

  static FeedbackKind fromWire(String? value) {
    return value == feature.wireValue ? feature : bug;
  }
}

class FeedbackReport {
  const FeedbackReport({
    required this.id,
    required this.clientId,
    required this.kind,
    required this.title,
    required this.details,
    required this.contact,
    required this.appVersion,
    required this.buildNumber,
    required this.platform,
    required this.imagePaths,
    required this.status,
    required this.createdAtMs,
    required this.syncedAtMs,
    required this.lastError,
  });

  factory FeedbackReport.fromRow(FeedbackReportRow row) {
    return FeedbackReport(
      id: row.id,
      clientId: row.clientId,
      kind: FeedbackKind.fromWire(row.kind),
      title: row.title,
      details: row.details,
      contact: row.contact,
      appVersion: row.appVersion,
      buildNumber: row.buildNumber,
      platform: row.platform,
      imagePaths: decodeImagePaths(row.imagePaths),
      status: row.status,
      createdAtMs: row.createdAtMs,
      syncedAtMs: row.syncedAtMs,
      lastError: row.lastError,
    );
  }

  final int id;
  final String clientId;
  final FeedbackKind kind;
  final String title;
  final String details;
  final String? contact;
  final String appVersion;
  final String buildNumber;
  final String platform;
  final List<String> imagePaths;
  final String status;
  final int createdAtMs;
  final int? syncedAtMs;
  final String? lastError;

  bool get isSynced => status == syncedStatus;
  bool get isPending => !isSynced;

  static const String pendingStatus = 'pending';
  static const String syncedStatus = 'synced';
}

class FeedbackException implements Exception {
  const FeedbackException(this.message);

  final String message;

  @override
  String toString() => 'FeedbackException: $message';
}

enum FeedbackSubmitStatus { sent, queued }

class FeedbackSubmitOutcome {
  const FeedbackSubmitOutcome({
    required this.status,
    required this.report,
    required this.message,
  });

  final FeedbackSubmitStatus status;
  final FeedbackReport report;
  final String message;

  bool get sent => status == FeedbackSubmitStatus.sent;
}

/// 128-bit random, URL-safe identifier. The same value is the local outbox key
/// and the Supabase `client_id` unique key, so retries can never duplicate a
/// report.
String newFeedbackClientId() {
  final random = Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 16; i++) {
    buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

List<String> decodeImagePaths(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<String>()
        .where((path) => path.trim().isNotEmpty)
        .toList(growable: false);
  } catch (_) {
    return const [];
  }
}

String encodeImagePaths(Iterable<String> paths) =>
    jsonEncode(paths.toList(growable: false));
