import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/resume_policy.dart';
import 'package:spotilark/core/db/app_database.dart';

/// Schema v9 long-form resume: checkpoints are only stored for audio over ten
/// minutes, clear near the boundaries, and feed the Continue listening list
/// without leaking videos or hidden rows.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  TracksCompanion track(
    int id, {
    Duration duration = const Duration(minutes: 90),
    bool video = false,
    bool hidden = false,
    bool userHidden = false,
  }) {
    return TracksCompanion.insert(
      id: Value(id),
      title: 'Track $id',
      durationMs: Value(duration.inMilliseconds),
      isVideo: Value(video),
      isHidden: Value(hidden),
      isUserHidden: Value(userHidden),
      folderPath: const Value('/audio'),
      fileName: Value('$id.mp3'),
    );
  }

  test('resume policy treats only long-form audio as resumable', () {
    expect(ResumePolicy.isLongForm(const Duration(minutes: 9)), isFalse);
    expect(ResumePolicy.isLongForm(const Duration(minutes: 10)), isTrue);

    const duration = Duration(minutes: 60);
    expect(
      ResumePolicy.canResume(
        position: const Duration(seconds: 29),
        duration: duration,
      ),
      isFalse,
    );
    expect(
      ResumePolicy.canResume(
        position: const Duration(seconds: 30),
        duration: duration,
      ),
      isTrue,
    );
    expect(
      ResumePolicy.canResume(
        position: const Duration(minutes: 59, seconds: 30),
        duration: duration,
      ),
      isFalse,
    );
    expect(
      ResumePolicy.canResume(
        position: const Duration(minutes: 59, seconds: 29),
        duration: duration,
      ),
      isTrue,
    );
  });

  test('stores and reads a checkpoint for a long narration', () async {
    await db.applyScan([track(1)]);
    const position = Duration(hours: 1, minutes: 12);

    await db.saveResumePosition(1, position.inMilliseconds);

    expect(await db.readResumePosition(1), position);
    final rows = await db.select(db.resumePositions).get();
    expect(rows.single.trackId, 1);
    expect(rows.single.positionMs, position.inMilliseconds);
    expect(rows.single.updatedAtMs, greaterThan(0));
  });

  test('short and video rows never get a checkpoint', () async {
    await db.applyScan([
      track(1, duration: const Duration(minutes: 5)),
      track(2, video: true),
    ]);

    await db.saveResumePosition(1, const Duration(minutes: 2).inMilliseconds);
    await db.saveResumePosition(2, const Duration(minutes: 40).inMilliseconds);

    expect(await db.readResumePosition(1), isNull);
    expect(await db.readResumePosition(2), isNull);
    expect(await db.select(db.resumePositions).get(), isEmpty);
  });

  test('boundaries clear the saved checkpoint', () async {
    await db.applyScan([track(1, duration: const Duration(minutes: 20))]);

    await db.saveResumePosition(1, const Duration(minutes: 10).inMilliseconds);
    expect(await db.readResumePosition(1), const Duration(minutes: 10));

    // Too close to the start.
    await db.saveResumePosition(1, const Duration(seconds: 20).inMilliseconds);
    expect(await db.readResumePosition(1), isNull);
    expect(await db.select(db.resumePositions).get(), isEmpty);

    // Too close to the end (exactly the 30-second guard).
    await db.saveResumePosition(
      1,
      const Duration(minutes: 19, seconds: 30).inMilliseconds,
    );
    expect(await db.readResumePosition(1), isNull);
    expect(await db.select(db.resumePositions).get(), isEmpty);
  });

  test('Continue listening is newest-first and filters hidden/video', () async {
    await db.applyScan([
      track(1),
      track(2),
      track(3, duration: const Duration(minutes: 5)),
      track(4, video: true),
      track(5, hidden: true),
      track(6, userHidden: true),
    ]);

    await db.saveResumePosition(1, const Duration(minutes: 20).inMilliseconds);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await db.saveResumePosition(2, const Duration(minutes: 15).inMilliseconds);
    await db.saveResumePosition(3, const Duration(minutes: 2).inMilliseconds);
    await db.saveResumePosition(4, const Duration(minutes: 20).inMilliseconds);
    await db.saveResumePosition(5, const Duration(minutes: 20).inMilliseconds);
    await db.saveResumePosition(6, const Duration(minutes: 20).inMilliseconds);

    final entries = await db.watchContinueListening().first;
    expect(entries.map((e) => e.track.id), [2, 1]);
    expect(
      entries.first.positionMs,
      const Duration(minutes: 15).inMilliseconds,
    );
  });

  test('clearing a checkpoint removes the Continue row', () async {
    await db.applyScan([track(1)]);
    await db.saveResumePosition(1, const Duration(minutes: 30).inMilliseconds);
    expect((await db.watchContinueListening().first), hasLength(1));

    await db.clearResumePosition(1);

    expect(await db.watchContinueListening().first, isEmpty);
    expect(await db.readResumePosition(1), isNull);
  });

  test('rescans preserve checkpoints', () async {
    await db.applyScan([track(1)]);
    await db.saveResumePosition(1, const Duration(minutes: 30).inMilliseconds);

    await db.applyScan([track(1)]);

    expect(await db.readResumePosition(1), const Duration(minutes: 30));
  });
}
