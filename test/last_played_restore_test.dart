// Boot-time restore of the last-played song into the paused mini-player.
//
// Uses an in-memory drift database and a fake [PlaybackHandler]; no real
// AudioPlayer/audio_service session is ever constructed.
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/core/audio/track_source.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

class _FakeHandler implements PlaybackHandler {
  _FakeHandler({this.restoreResult = true, this.restoreError});

  bool restoreResult;
  Object? restoreError;
  final restoreCalls = <({List<MediaItem> items, int startIndex})>[];
  int playCalls = 0;
  int setQueueCalls = 0;

  @override
  Future<bool> restorePausedQueue(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    restoreCalls.add((items: items, startIndex: startIndex));
    if (restoreError != null) throw restoreError!;
    return restoreResult;
  }

  @override
  Future<void> play() async {
    playCalls++;
  }

  @override
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    setQueueCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeResolver implements TrackSourceResolver {
  const _FakeResolver();

  @override
  Uri resolve({
    required int id,
    required String folderPath,
    required String fileName,
  }) {
    return Uri.parse('file:///music/$fileName');
  }
}

TracksCompanion _row(
  int id, {
  required int lastPlayedAtMs,
  bool isVideo = false,
  bool isHidden = false,
  bool isHiddenSuppressed = false,
  bool isUserHidden = false,
  bool isDeleted = false,
}) {
  return TracksCompanion.insert(
    id: Value(id),
    title: 'Track $id',
    durationMs: const Value(180000),
    folderPath: const Value('/music'),
    fileName: Value('track$id.mp3'),
    lastPlayedAtMs: Value(lastPlayedAtMs),
    isVideo: Value(isVideo),
    isHidden: Value(isHidden),
    isHiddenSuppressed: Value(isHiddenSuppressed),
    isUserHidden: Value(isUserHidden),
    isDeleted: Value(isDeleted),
  );
}

Future<void> _insertRows(AppDatabase db, List<TracksCompanion> rows) async {
  await db.batch((batch) {
    batch.insertAll(db.tracks, rows);
  });
}

ProviderContainer _container(AppDatabase db, _FakeHandler handler) {
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      audioHandlerProvider.overrideWithValue(handler),
      trackSourceResolverProvider.overrideWithValue(const _FakeResolver()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

int _nowMs() => DateTime.now().millisecondsSinceEpoch;

List<int> _restoredTrackIds(_FakeHandler handler) {
  return handler.restoreCalls.single.items
      .map((item) => item.extras!['trackId'] as int)
      .toList();
}

void main() {
  late AppDatabase db;
  late _FakeHandler handler;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    handler = _FakeHandler();
  });

  tearDown(() => db.close());

  group('shouldRestoreLastPlayed', () {
    const now = 1_800_000_000_000;
    const window = kLastPlayedRestoreWindow;

    test('is true for a fresh timestamp', () {
      expect(
        shouldRestoreLastPlayed(
          lastPlayedAtMs: now - const Duration(hours: 1).inMilliseconds,
          nowMs: now,
        ),
        isTrue,
      );
    });

    test('is true at the exact window boundary', () {
      expect(
        shouldRestoreLastPlayed(
          lastPlayedAtMs: now - window.inMilliseconds,
          nowMs: now,
          window: window,
        ),
        isTrue,
      );
    });

    test('is false one millisecond past the window', () {
      expect(
        shouldRestoreLastPlayed(
          lastPlayedAtMs: now - window.inMilliseconds - 1,
          nowMs: now,
          window: window,
        ),
        isFalse,
      );
    });

    test('is false for zero or negative timestamps', () {
      expect(shouldRestoreLastPlayed(lastPlayedAtMs: 0, nowMs: now), isFalse);
      expect(shouldRestoreLastPlayed(lastPlayedAtMs: -1, nowMs: now), isFalse);
    });

    test('treats a future timestamp as fresh', () {
      expect(
        shouldRestoreLastPlayed(
          lastPlayedAtMs: now + const Duration(days: 1).inMilliseconds,
          nowMs: now,
        ),
        isTrue,
      );
    });

    test('supports a custom window', () {
      expect(
        shouldRestoreLastPlayed(
          lastPlayedAtMs: now - const Duration(minutes: 30).inMilliseconds,
          nowMs: now,
          window: const Duration(minutes: 10),
        ),
        isFalse,
      );
    });
  });

  test(
    'fetchRecentlyPlayed orders visible rows newest first and honours limit',
    () async {
      final now = _nowMs();
      await _insertRows(db, [
        _row(1, lastPlayedAtMs: now - 3000),
        _row(2, lastPlayedAtMs: now - 1000),
        _row(3, lastPlayedAtMs: now - 2000),
      ]);

      final rows = await db.fetchRecentlyPlayed(limit: 2);
      expect(rows.map((t) => t.id).toList(), [2, 3]);

      // The watched feed keeps its existing semantics.
      final watched = await db.watchRecentlyPlayed().first;
      expect(watched.map((t) => t.id).toList(), [2, 3, 1]);
    },
  );

  test(
    'fresh recent history restores most recent first at index 0 without playing',
    () async {
      final now = _nowMs();
      await _insertRows(db, [
        _row(1, lastPlayedAtMs: now - const Duration(hours: 3).inMilliseconds),
        _row(2, lastPlayedAtMs: now - const Duration(hours: 1).inMilliseconds),
        _row(3, lastPlayedAtMs: now - const Duration(hours: 2).inMilliseconds),
      ]);
      final container = _container(db, handler);

      await container.read(lastPlayedRestoreProvider.notifier).restore();

      expect(handler.restoreCalls, hasLength(1));
      expect(_restoredTrackIds(handler), [2, 3, 1]);
      expect(handler.restoreCalls.single.startIndex, 0);
      expect(
        handler.restoreCalls.single.items.first.id,
        'file:///music/track2.mp3',
      );
      expect(container.read(lastPlayedRestoreProvider), isTrue);
      expect(handler.playCalls, 0);
      expect(handler.setQueueCalls, 0);
    },
  );

  test('history older than 7 days does nothing', () async {
    final now = _nowMs();
    await _insertRows(db, [
      _row(
        1,
        lastPlayedAtMs: now - kLastPlayedRestoreWindow.inMilliseconds - 1,
      ),
    ]);
    final container = _container(db, handler);

    await container.read(lastPlayedRestoreProvider.notifier).restore();

    expect(handler.restoreCalls, isEmpty);
    expect(container.read(lastPlayedRestoreProvider), isFalse);
  });

  test('no play history does nothing', () async {
    final container = _container(db, handler);

    await container.read(lastPlayedRestoreProvider.notifier).restore();

    expect(handler.restoreCalls, isEmpty);
    expect(container.read(lastPlayedRestoreProvider), isFalse);
  });

  test('rows with zero lastPlayedAtMs count as no history', () async {
    await _insertRows(db, [_row(1, lastPlayedAtMs: 0)]);
    final container = _container(db, handler);

    await container.read(lastPlayedRestoreProvider.notifier).restore();

    expect(handler.restoreCalls, isEmpty);
    expect(container.read(lastPlayedRestoreProvider), isFalse);
  });

  test('controller restore is one-shot', () async {
    await _insertRows(db, [_row(1, lastPlayedAtMs: _nowMs())]);
    final container = _container(db, handler);
    final notifier = container.read(lastPlayedRestoreProvider.notifier);

    await notifier.restore();
    await notifier.restore();

    expect(handler.restoreCalls, hasLength(1));
  });

  test('hidden, video, user-hidden and deleted rows are excluded', () async {
    final now = _nowMs();
    await _insertRows(db, [
      _row(1, lastPlayedAtMs: now - const Duration(hours: 2).inMilliseconds),
      _row(
        2,
        lastPlayedAtMs: now - const Duration(minutes: 1).inMilliseconds,
        isVideo: true,
      ),
      _row(
        3,
        lastPlayedAtMs: now - const Duration(minutes: 2).inMilliseconds,
        isUserHidden: true,
      ),
      _row(
        4,
        lastPlayedAtMs: now - const Duration(minutes: 3).inMilliseconds,
        isDeleted: true,
      ),
      _row(
        5,
        lastPlayedAtMs: now - const Duration(minutes: 4).inMilliseconds,
        isHidden: true,
      ),
      _row(
        6,
        lastPlayedAtMs: now - const Duration(hours: 1).inMilliseconds,
        isHidden: true,
        isHiddenSuppressed: true,
      ),
    ]);
    final container = _container(db, handler);

    await container.read(lastPlayedRestoreProvider.notifier).restore();

    expect(_restoredTrackIds(handler), [6, 1]);
  });

  test('active session rejection leaves state false', () async {
    handler = _FakeHandler(restoreResult: false);
    await _insertRows(db, [_row(1, lastPlayedAtMs: _nowMs())]);
    final container = _container(db, handler);

    await container.read(lastPlayedRestoreProvider.notifier).restore();

    expect(handler.restoreCalls, hasLength(1));
    expect(container.read(lastPlayedRestoreProvider), isFalse);
  });

  test('handler errors are swallowed and leave state false', () async {
    handler = _FakeHandler(restoreError: StateError('active session'));
    await _insertRows(db, [_row(1, lastPlayedAtMs: _nowMs())]);
    final container = _container(db, handler);

    await container.read(lastPlayedRestoreProvider.notifier).restore();

    expect(handler.restoreCalls, hasLength(1));
    expect(container.read(lastPlayedRestoreProvider), isFalse);
  });
}
