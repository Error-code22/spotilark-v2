/// Riverpod wiring for bug reports and feature requests.
///
/// Every report is written to the local Drift outbox first, then uploaded to
/// Supabase. If the upload fails (offline, missing migration, etc.) the row
/// stays `pending` and is retried on app start, periodically while the app is
/// open, when the feedback screen opens, and via the Retry button.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/app_config.dart';
import '../../../core/db/database_provider.dart';
import 'feedback_gateway.dart';
import 'feedback_models.dart';
import 'feedback_repository.dart';

final feedbackRepositoryProvider = Provider<FeedbackRepository>((ref) {
  return FeedbackRepository(ref.watch(databaseProvider));
});

final feedbackRemoteProvider = Provider<FeedbackRemote>((ref) {
  String url;
  String anonKey;
  try {
    url = AppConfig.supabaseUrl.trim();
    anonKey = AppConfig.supabaseAnonKey.trim();
  } catch (_) {
    // dotenv is not loaded (tests, stripped build).
    return const DisabledFeedbackRemote();
  }
  if (url.isEmpty || anonKey.isEmpty || !url.startsWith('http')) {
    return const DisabledFeedbackRemote();
  }
  final remote = SupabaseFeedbackRemote(supabaseUrl: url, anonKey: anonKey);
  ref.onDispose(remote.dispose);
  return remote;
});

class FeedbackState {
  const FeedbackState({
    this.pending = const [],
    this.syncing = false,
    this.submitting = false,
  });

  final List<FeedbackReport> pending;
  final bool syncing;
  final bool submitting;

  int get pendingCount => pending.length;

  FeedbackState copyWith({
    List<FeedbackReport>? pending,
    bool? syncing,
    bool? submitting,
  }) {
    return FeedbackState(
      pending: pending ?? this.pending,
      syncing: syncing ?? this.syncing,
      submitting: submitting ?? this.submitting,
    );
  }
}

class FeedbackController extends Notifier<FeedbackState> {
  bool _syncRunning = false;

  @override
  FeedbackState build() => const FeedbackState();

  Future<void> refresh() async {
    try {
      final pending = await ref.read(feedbackRepositoryProvider).pending();
      if (!ref.mounted) return;
      state = state.copyWith(pending: pending);
    } catch (_) {
      // The outbox is a convenience status; never crash the screen on a read.
    }
  }

  /// Saves the report locally, then tries to upload it immediately.
  ///
  /// Always returns an outcome (never throws for upload failures): `sent` when
  /// Supabase accepted it, `queued` when it remains in the local outbox.
  Future<FeedbackSubmitOutcome> submit({
    required FeedbackKind kind,
    required String title,
    required String details,
    String? contact,
    required String appVersion,
    required String buildNumber,
    required String platform,
    required List<String> imagePaths,
  }) async {
    if (state.submitting) {
      throw const FeedbackException('A feedback report is already being sent.');
    }
    state = state.copyWith(submitting: true);

    final repo = ref.read(feedbackRepositoryProvider);
    try {
      final trimmedContact = contact?.trim();
      final report = await repo.enqueue(
        clientId: newFeedbackClientId(),
        kind: kind,
        title: title.trim(),
        details: details.trim(),
        contact: (trimmedContact == null || trimmedContact.isEmpty)
            ? null
            : trimmedContact,
        appVersion: appVersion,
        buildNumber: buildNumber,
        platform: platform,
        imagePaths: List<String>.from(imagePaths),
        createdAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
      );
      await refresh();

      try {
        await _deliver(report);
        return FeedbackSubmitOutcome(
          status: FeedbackSubmitStatus.sent,
          report: report,
          message: 'Thanks! Your feedback was sent.',
        );
      } catch (error) {
        final reason = _messageFor(error);
        try {
          await repo.markFailed(report.id, reason);
        } catch (_) {
          // Keep the pending row even if the diagnostic update fails.
        }
        return FeedbackSubmitOutcome(
          status: FeedbackSubmitStatus.queued,
          report: report,
          message: _queuedMessage(reason),
        );
      }
    } finally {
      if (ref.mounted) {
        state = state.copyWith(submitting: false);
        await refresh();
      }
    }
  }

  /// Uploads every pending report, oldest first. Safe to call repeatedly.
  Future<void> syncPending() async {
    if (_syncRunning) return;
    final remote = ref.read(feedbackRemoteProvider);
    if (!remote.isConfigured) {
      await refresh();
      return;
    }
    _syncRunning = true;
    if (ref.mounted) state = state.copyWith(syncing: true);
    try {
      final repo = ref.read(feedbackRepositoryProvider);
      final pending = await repo.pending();
      for (final report in pending) {
        try {
          await _deliver(report);
        } on FeedbackException catch (error) {
          await repo.markFailed(report.id, error.message);
        } catch (error) {
          await repo.markFailed(report.id, _messageFor(error));
        }
      }
    } catch (_) {
      // Database trouble must not surface from a silent background retry.
    } finally {
      _syncRunning = false;
      if (ref.mounted) {
        state = state.copyWith(syncing: false);
        await refresh();
      }
    }
  }

  Future<void> _deliver(FeedbackReport report) async {
    final remote = ref.read(feedbackRemoteProvider);
    if (!remote.isConfigured) {
      throw const FeedbackException(
        'Feedback upload is not configured in this build.',
      );
    }
    final images = <File>[];
    for (final path in report.imagePaths) {
      final file = File(path);
      if (await file.exists()) images.add(file);
    }
    await remote.submit(report, images);
    await ref.read(feedbackRepositoryProvider).markSynced(report.id);
    for (final path in report.imagePaths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Server has the copy; a leftover temp image is harmless.
      }
    }
  }

  String _queuedMessage(String reason) {
    if (reason.toLowerCase().contains('not configured')) {
      return 'Saved on this device. It will be sent as soon as feedback '
          'upload is available.';
    }
    return 'Saved on this device. It will be sent automatically when you are '
        'online.';
  }

  String _messageFor(Object error) {
    if (error is FeedbackException) return error.message;
    return 'The feedback service returned an unexpected error.';
  }
}

final feedbackControllerProvider =
    NotifierProvider<FeedbackController, FeedbackState>(FeedbackController.new);

/// Background sender: first attempt shortly after startup, then every couple
/// of minutes while the app is open. Watch this once from the app root.
final autoFeedbackSyncProvider = Provider<void>((ref) {
  void run() {
    if (!ref.mounted) return;
    unawaited(ref.read(feedbackControllerProvider.notifier).syncPending());
  }

  final first = Timer(const Duration(seconds: 8), run);
  final periodic = Timer.periodic(const Duration(minutes: 2), (_) => run());
  ref.onDispose(() {
    first.cancel();
    periodic.cancel();
  });
});
