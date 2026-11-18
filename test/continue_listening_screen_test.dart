import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/continue_listening_screen.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

import 'support/fake_library_scanner.dart';

/// The Continue listening surface reads real drift checkpoints and renders a
/// progress row. Playback itself is stubbed, matching the other widget tests.
void main() {
  testWidgets('shows a long-form checkpoint with progress and remaining time', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('spotilark/media_store'),
      (call) async => null,
    );

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.applyScan([
      TracksCompanion.insert(
        id: const Value(1),
        title: 'The Old Hollow',
        artist: const Value('Dark Somnium'),
        durationMs: Value(const Duration(minutes: 90).inMilliseconds),
        folderPath: const Value('/audio'),
        fileName: const Value('hollow.mp3'),
      ),
    ]);
    await db.saveResumePosition(1, const Duration(minutes: 30).inMilliseconds);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // The scanner is the platform seam: injecting it keeps the test
          // hermetic on every platform (no real music folder is walked).
          libraryScannerProvider.overrideWithValue(FakeLibraryScanner()),
          mediaItemProvider.overrideWith(
            (ref) => Stream<MediaItem?>.value(null),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream<PlaybackState>.value(PlaybackState()),
          ),
        ],
        child: const MaterialApp(home: ContinueListeningScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Continue listening'), findsOneWidget);
    expect(find.text('1 in progress'), findsOneWidget);
    expect(find.text('The Old Hollow'), findsOneWidget);
    expect(find.text('1 h left'), findsOneWidget);
    expect(find.text('Play all'), findsOneWidget);

    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(progress.value, closeTo(1 / 3, 0.001));

    await _closeDb(tester, db);
  });

  testWidgets('empty state explains which tracks are saved', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // The scanner is the platform seam: injecting it keeps the test
          // hermetic on every platform (no real music folder is walked).
          libraryScannerProvider.overrideWithValue(FakeLibraryScanner()),
          mediaItemProvider.overrideWith(
            (ref) => Stream<MediaItem?>.value(null),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream<PlaybackState>.value(PlaybackState()),
          ),
        ],
        child: const MaterialApp(home: ContinueListeningScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nothing to continue'), findsOneWidget);
    expect(find.textContaining('longer than 10 minutes'), findsOneWidget);

    await _closeDb(tester, db);
  });
}

/// Unmount, then close with fake time advanced (drift stream-query timers).
Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}
