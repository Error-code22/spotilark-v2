import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/platform/file_channel.dart';
import 'package:spotilark/core/platform/system_providers.dart';
import 'package:spotilark/core/theme/app_theme.dart';
import 'package:spotilark/features/feedback/data/feedback_gateway.dart';
import 'package:spotilark/features/feedback/data/feedback_models.dart';
import 'package:spotilark/features/feedback/data/feedback_providers.dart';
import 'package:spotilark/features/feedback/data/feedback_repository.dart';
import 'package:spotilark/features/feedback/presentation/feedback_screen.dart';
import 'package:spotilark/features/settings/data/settings_providers.dart';
import 'package:spotilark/features/settings/presentation/widgets/settings_section_grid.dart';

final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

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

class _FakeFileChannel extends FileChannel {
  _FakeFileChannel(this._queue);

  final List<String?> _queue;
  int calls = 0;

  @override
  Future<String?> pickFeedbackImageCopy() async {
    calls++;
    if (_queue.isEmpty) return null;
    return _queue.removeAt(0);
  }
}

const _info = AppInfo(
  appName: 'Spotilark',
  version: '1.1.0',
  buildNumber: '2',
  packageName: 'com.spotilark.app',
);

Future<void> _pumpFeedback(
  WidgetTester tester, {
  required AppDatabase db,
  required _FakeRemote remote,
  required _FakeFileChannel channel,
}) async {
  tester.view.physicalSize = const Size(900, 1900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        feedbackRemoteProvider.overrideWithValue(remote),
        fileChannelProvider.overrideWithValue(channel),
        appInfoProvider.overrideWith((ref) async => _info),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const FeedbackScreen(),
      ),
    ),
  );
  await _settle(tester);
}

Directory _tempDir() {
  final dir = Directory.systemTemp.createTempSync('spotilark-feedback-ui-');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// Drives real async work (file length/delete, Drift) alongside fake-async
/// frames. `pumpAndSettle` would spin forever while a progress indicator is
/// visible waiting on dart:io.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 60));
  }
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  test('settings grid exposes the feedback section', () {
    expect(
      kSettingsSections.any(
        (s) =>
            s.id == 'feedback' &&
            s.route == '/settings/feedback' &&
            s.title == 'Feedback',
      ),
      isTrue,
    );
  });

  testWidgets('validates empty details and switches kind', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final remote = _FakeRemote();
    await _pumpFeedback(
      tester,
      db: db,
      remote: remote,
      channel: _FakeFileChannel(const []),
    );

    expect(find.text('Bug report'), findsOneWidget);
    expect(find.text('Feature request'), findsOneWidget);
    expect(find.text('What happened?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('feedback-submit')));
    await tester.pump();
    expect(find.text('Please describe what happened.'), findsOneWidget);
    expect(remote.submitted, isEmpty);

    await tester.tap(find.byKey(const ValueKey('feedback-kind-feature')));
    await tester.pump();
    expect(find.text('What would you like?'), findsOneWidget);
    expect(
      find.text('An idea that would make Spotilark better.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('feedback-submit')));
    await tester.pump();
    expect(find.text('Please describe what you would like.'), findsOneWidget);
  });

  testWidgets('submits a feature request with a screenshot', (tester) async {
    final dir = _tempDir();
    final image = File(p.join(dir.path, 'shot.png'))
      ..writeAsBytesSync(_onePixelPng);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final remote = _FakeRemote();
    final channel = _FakeFileChannel([image.path]);
    await _pumpFeedback(tester, db: db, remote: remote, channel: channel);

    await tester.tap(find.byKey(const ValueKey('feedback-kind-feature')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('feedback-title-field')),
      'Add synced lyrics',
    );
    await tester.enterText(
      find.byKey(const ValueKey('feedback-details-field')),
      'I want lyrics that follow the song.',
    );
    await tester.tap(find.byKey(const ValueKey('feedback-add-image')));
    await _settle(tester);
    expect(find.text('1/4'), findsOneWidget);
    expect(find.byKey(const ValueKey('feedback-thumb-0')), findsOneWidget);
    expect(channel.calls, 1);

    await tester.enterText(
      find.byKey(const ValueKey('feedback-contact-field')),
      'me@example.com',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('feedback-submit')));
    await tester.tap(find.byKey(const ValueKey('feedback-submit')));
    await _settle(tester);

    expect(remote.submitted, hasLength(1));
    final report = remote.submitted.single;
    expect(report.kind, FeedbackKind.feature);
    expect(report.title, 'Add synced lyrics');
    expect(report.details, 'I want lyrics that follow the song.');
    expect(report.contact, 'me@example.com');
    expect(report.appVersion, '1.1.0');
    expect(report.buildNumber, '2');
    expect(report.platform, Platform.operatingSystem);
    expect(report.imagePaths, [image.path]);
    expect(remote.uploadedImages.single.single.path, image.path);

    expect(find.text('Thanks! Your feedback was sent.'), findsOneWidget);
    expect(find.text('Waiting to send'), findsNothing);
    expect(image.existsSync(), isFalse);
    expect(find.text('0/4'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('feedback-title-field')))
          .controller!
          .text,
      isEmpty,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('feedback-details-field')),
          )
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets('queues offline reports, shows the pending card and retries', (
    tester,
  ) async {
    final dir = _tempDir();
    final image = File(p.join(dir.path, 'offline.png'))
      ..writeAsBytesSync(_onePixelPng);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final remote = _FakeRemote()..failuresRemaining = 1;
    final channel = _FakeFileChannel([image.path]);
    await _pumpFeedback(tester, db: db, remote: remote, channel: channel);

    await tester.enterText(
      find.byKey(const ValueKey('feedback-title-field')),
      'Offline title',
    );
    await tester.enterText(
      find.byKey(const ValueKey('feedback-details-field')),
      'Offline bug details',
    );
    await tester.tap(find.byKey(const ValueKey('feedback-add-image')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('feedback-submit')));
    await tester.tap(find.byKey(const ValueKey('feedback-submit')));
    await _settle(tester);

    expect(
      find.text(
        'Saved on this device. It will be sent automatically when you are '
        'online.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('feedback-pending-queue')), findsOneWidget);
    expect(find.text('Waiting to send'), findsOneWidget);
    expect(find.text('Offline title'), findsOneWidget);
    expect(
      find.textContaining('Last attempt: Could not reach'),
      findsOneWidget,
    );
    expect(find.text('1 screenshot'), findsOneWidget);
    expect(remote.submitted, isEmpty);
    expect(image.existsSync(), isTrue);
    expect(find.text('0/4'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('feedback-retry')));
    await tester.tap(find.byKey(const ValueKey('feedback-retry')));
    await _settle(tester);

    expect(remote.submitted, hasLength(1));
    expect(remote.submitted.single.title, 'Offline title');
    expect(find.byKey(const ValueKey('feedback-pending-queue')), findsNothing);
    expect(find.text('Waiting to send'), findsNothing);
    expect(image.existsSync(), isFalse);
  });

  testWidgets('adds up to four screenshots and removes one', (tester) async {
    final dir = _tempDir();
    final files = <File>[];
    for (var i = 0; i < 4; i++) {
      final file = File(p.join(dir.path, 'shot_$i.png'))
        ..writeAsBytesSync(_onePixelPng);
      files.add(file);
    }
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final remote = _FakeRemote();
    final channel = _FakeFileChannel(files.map((f) => f.path).toList());
    await _pumpFeedback(tester, db: db, remote: remote, channel: channel);

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const ValueKey('feedback-add-image')));
      await _settle(tester);
    }
    expect(find.text('4/4'), findsOneWidget);
    expect(find.text('Maximum 4 screenshots'), findsOneWidget);
    expect(find.text('Add another screenshot'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('feedback-add-image')));
    await _settle(tester);
    expect(channel.calls, 4);

    await tester.tap(find.byKey(const ValueKey('feedback-remove-image-1')));
    await _settle(tester);
    expect(find.text('3/4'), findsOneWidget);
    expect(files[1].existsSync(), isFalse);
    expect(files[0].existsSync(), isTrue);
    expect(find.byKey(const ValueKey('feedback-thumb-3')), findsNothing);
  });

  testWidgets('syncs an existing pending report when the screen opens', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await FeedbackRepository(db).enqueue(
      clientId: newFeedbackClientId(),
      kind: FeedbackKind.bug,
      title: 'Old report',
      details: 'Saved before the app closed.',
      contact: null,
      appVersion: '1.1.0',
      buildNumber: '2',
      platform: 'android',
      imagePaths: const [],
      createdAtMs: DateTime.utc(2026, 12, 18, 9).millisecondsSinceEpoch,
    );
    final remote = _FakeRemote()..failuresRemaining = 1;
    await _pumpFeedback(
      tester,
      db: db,
      remote: remote,
      channel: _FakeFileChannel(const []),
    );

    expect(find.byKey(const ValueKey('feedback-pending-queue')), findsOneWidget);
    expect(find.text('Old report'), findsOneWidget);
    expect(find.text('Saved before the app closed.'), findsOneWidget);
    expect(remote.submitted, isEmpty);

    await tester.ensureVisible(find.byKey(const ValueKey('feedback-retry')));
    await tester.tap(find.byKey(const ValueKey('feedback-retry')));
    await _settle(tester);

    expect(remote.submitted, hasLength(1));
    expect(remote.submitted.single.title, 'Old report');
    expect(find.text('Waiting to send'), findsNothing);
  });
}
