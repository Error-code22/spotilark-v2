import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/feedback/data/feedback_gateway.dart';
import 'package:spotilark/features/feedback/data/feedback_models.dart';
import 'package:spotilark/features/feedback/data/feedback_providers.dart';
import 'package:spotilark/features/feedback/data/feedback_repository.dart';

class _FakeRemote implements FeedbackRemote {
  @override
  bool isConfigured = true;

  final List<FeedbackReport> submitted = [];
  final List<List<File>> uploadedImages = [];
  int failuresRemaining = 0;
  String failureMessage =
      'Could not reach the feedback service. Check your connection.';

  @override
  Future<void> submit(FeedbackReport report, List<File> images) async {
    if (failuresRemaining > 0) {
      failuresRemaining--;
      throw FeedbackException(failureMessage);
    }
    submitted.add(report);
    uploadedImages.add(List<File>.of(images));
  }
}

FeedbackReport _report({
  int id = 1,
  String clientId = '0123456789abcdef0123456789abcdef',
  FeedbackKind kind = FeedbackKind.bug,
  String title = 'Crash',
  String details = 'It crashed',
  String? contact,
  List<String> imagePaths = const [],
}) {
  return FeedbackReport(
    id: id,
    clientId: clientId,
    kind: kind,
    title: title,
    details: details,
    contact: contact,
    appVersion: '1.1.0',
    buildNumber: '2',
    platform: 'android',
    imagePaths: imagePaths,
    status: FeedbackReport.pendingStatus,
    createdAtMs: 1766000000000,
    syncedAtMs: null,
    lastError: null,
  );
}

void main() {
  test('FeedbackKind maps wire values and image path JSON round-trips', () {
    expect(FeedbackKind.fromWire('bug'), FeedbackKind.bug);
    expect(FeedbackKind.fromWire('feature'), FeedbackKind.feature);
    expect(FeedbackKind.fromWire('anything else'), FeedbackKind.bug);
    expect(FeedbackKind.fromWire(null), FeedbackKind.bug);

    final paths = ['/a/1.png', '/a/2.jpg'];
    expect(decodeImagePaths(encodeImagePaths(paths)), paths);
    expect(decodeImagePaths(null), isEmpty);
    expect(decodeImagePaths(''), isEmpty);
    expect(decodeImagePaths('not json'), isEmpty);
    expect(decodeImagePaths('{"a": 1}'), isEmpty);
    expect(decodeImagePaths('["ok", 3, ""]'), ['ok']);
  });

  test('newFeedbackClientId is a 32-char unique hex id', () {
    final a = newFeedbackClientId();
    final b = newFeedbackClientId();
    expect(a, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(a, isNot(b));
  });

  test('repository enqueues, lists, marks synced/failed and deletes', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = FeedbackRepository(db);

    final first = await repo.enqueue(
      clientId: newFeedbackClientId(),
      kind: FeedbackKind.bug,
      title: 'Crash',
      details: 'It crashed',
      contact: null,
      appVersion: '1.1.0',
      buildNumber: '2',
      platform: 'android',
      imagePaths: ['/tmp/a.png'],
      createdAtMs: 1000,
    );
    final second = await repo.enqueue(
      clientId: newFeedbackClientId(),
      kind: FeedbackKind.feature,
      title: '',
      details: 'Please add this',
      contact: 'me@example.com',
      appVersion: '1.1.0',
      buildNumber: '2',
      platform: 'android',
      imagePaths: const [],
      createdAtMs: 2000,
    );

    expect(
      (await repo.pending()).map((r) => r.clientId),
      [first.clientId, second.clientId],
    );
    expect((await repo.recent()).first.clientId, second.clientId);
    expect(first.imagePaths, ['/tmp/a.png']);
    expect(second.contact, 'me@example.com');

    await repo.markFailed(first.id, 'offline');
    expect((await repo.pending()).first.lastError, 'offline');

    final syncedAt = DateTime.utc(2026, 12, 18, 12);
    await repo.markSynced(first.id, at: syncedAt);
    final pending = await repo.pending();
    expect(pending.map((r) => r.clientId), [second.clientId]);
    final synced = (await repo.recent()).firstWhere((r) => r.id == first.id);
    expect(synced.isSynced, isTrue);
    expect(synced.isPending, isFalse);
    expect(synced.syncedAtMs, syncedAt.millisecondsSinceEpoch);
    expect(synced.lastError, isNull);

    await repo.delete(second.id);
    expect(await repo.pending(), isEmpty);
  });

  test('controller queues offline reports and syncs them later', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final tempDir = await Directory.systemTemp.createTemp(
      'spotilark-feedback-test-',
    );
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
    final image = File(p.join(tempDir.path, 'shot.png'));
    await image.writeAsBytes([1, 2, 3, 4]);

    final remote = _FakeRemote()..failuresRemaining = 1;
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        feedbackRemoteProvider.overrideWithValue(remote),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(feedbackControllerProvider.notifier);

    final outcome = await controller.submit(
      kind: FeedbackKind.feature,
      title: 'Add lyrics',
      details: 'Show synced lyrics',
      contact: ' me@example.com ',
      appVersion: '1.1.0',
      buildNumber: '2',
      platform: 'android',
      imagePaths: [image.path],
    );
    expect(outcome.status, FeedbackSubmitStatus.queued);
    expect(outcome.message, contains('Saved on this device'));
    expect(remote.submitted, isEmpty);
    expect(await image.exists(), isTrue);

    final stateAfterFail = container.read(feedbackControllerProvider);
    expect(stateAfterFail.pending, hasLength(1));
    expect(stateAfterFail.pending.single.title, 'Add lyrics');
    expect(stateAfterFail.pending.single.imagePaths, [image.path]);
    expect(stateAfterFail.pending.single.lastError, contains('Could not reach'));
    expect(stateAfterFail.submitting, isFalse);

    await controller.syncPending();
    expect(remote.submitted, hasLength(1));
    expect(remote.submitted.single.kind, FeedbackKind.feature);
    expect(remote.submitted.single.contact, 'me@example.com');
    expect(remote.uploadedImages.single, hasLength(1));
    expect(await image.exists(), isFalse);
    expect(container.read(feedbackControllerProvider).pending, isEmpty);
    expect((await FeedbackRepository(db).recent()).single.isSynced, isTrue);
  });

  test('controller sends immediately when online and trims fields', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final remote = _FakeRemote();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        feedbackRemoteProvider.overrideWithValue(remote),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(feedbackControllerProvider.notifier);

    final outcome = await controller.submit(
      kind: FeedbackKind.bug,
      title: '  Crash on launch  ',
      details: '  It crashed immediately.  ',
      contact: '   ',
      appVersion: '1.1.0',
      buildNumber: '2',
      platform: 'android',
      imagePaths: const [],
    );
    expect(outcome.sent, isTrue);
    expect(outcome.message, 'Thanks! Your feedback was sent.');
    expect(remote.submitted.single.title, 'Crash on launch');
    expect(remote.submitted.single.details, 'It crashed immediately.');
    expect(remote.submitted.single.contact, isNull);
    expect(remote.submitted.single.appVersion, '1.1.0');
    expect(remote.submitted.single.buildNumber, '2');
    expect(remote.submitted.single.platform, 'android');
    expect(remote.submitted.single.imagePaths, isEmpty);
    expect(container.read(feedbackControllerProvider).pending, isEmpty);
    expect(container.read(feedbackControllerProvider).submitting, isFalse);
    final row = (await FeedbackRepository(db).recent()).single;
    expect(row.isSynced, isTrue);
  });

  test('disabled remote keeps reports queued with a clear message', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        feedbackRemoteProvider.overrideWithValue(
          const DisabledFeedbackRemote(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(feedbackControllerProvider.notifier);

    final outcome = await controller.submit(
      kind: FeedbackKind.bug,
      title: '',
      details: 'Something broke',
      contact: null,
      appVersion: '1.1.0',
      buildNumber: '2',
      platform: 'android',
      imagePaths: const [],
    );
    expect(outcome.status, FeedbackSubmitStatus.queued);
    expect(outcome.message, contains('as soon as feedback upload is available'));
    final pendingBefore = container.read(feedbackControllerProvider).pending;
    expect(pendingBefore, hasLength(1));
    expect(pendingBefore.single.lastError, contains('not configured'));

    // syncPending is a no-op without a configured remote; the row stays.
    await controller.syncPending();
    expect(container.read(feedbackControllerProvider).pending, hasLength(1));
  });

  test('failed submit does not leave the controller stuck in submitting', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final remote = _FakeRemote()..failuresRemaining = 1;
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        feedbackRemoteProvider.overrideWithValue(remote),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
    final controller = container.read(feedbackControllerProvider.notifier);

    final first = await controller.submit(
      kind: FeedbackKind.bug,
      title: '',
      details: 'First try',
      contact: null,
      appVersion: '',
      buildNumber: '',
      platform: 'android',
      imagePaths: const [],
    );
    expect(first.status, FeedbackSubmitStatus.queued);
    final second = await controller.submit(
      kind: FeedbackKind.bug,
      title: '',
      details: 'Second try',
      contact: null,
      appVersion: '',
      buildNumber: '',
      platform: 'android',
      imagePaths: const [],
    );
    expect(second.status, FeedbackSubmitStatus.sent);
    expect(remote.submitted, hasLength(1));
  });

  test('FeedbackReport.isSynced reflects status correctly', () {
    expect(_report().isPending, isTrue);
    expect(_report().isSynced, isFalse);
  });
}
