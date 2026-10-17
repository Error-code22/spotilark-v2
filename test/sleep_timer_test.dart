// M8a — sleep timer (Lark §10): countdown ticks, expiry pause, end-of-track
// advance detection, kv restore/resume.
//
// testWidgets throughout on purpose: the 1s ticker is a real Timer, so
// flutter_test's fake clock (tester.pump) drives it. _tick's math is
// wall-clock-bounded but monotonic (settings_providers.dart) — the fake pump
// fires timers without moving DateTime.now(), and the per-tick -1000ms bound
// keeps assertions deterministic.
//
// TRAP: never pumpAndSettle while a timer is armed — each fake second
// schedules a frame (row countdown), so settle loops until its 10-minute
// timeout. Use fixed pumps; end every test with cancel()/expiry.
import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/settings/data/settings_providers.dart';

/// Records pause() and exposes a broadcast `mediaItemStream` — the only two
/// handler members the timer touches. The noSuchMethod backstop makes any
/// other access loud instead of silently wrong.
class _FakeHandler implements PlaybackHandler {
  bool paused = false;
  final mediaItems = StreamController<MediaItem?>.broadcast();

  @override
  Future<void> pause() async => paused = true;

  @override
  Stream<MediaItem?> get mediaItemStream => mediaItems.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

late AppDatabase db;
late _FakeHandler _handler;
late AppSettingsStore store;

/// Container with the overrides every test needs; self-disposes first
/// (addTearDown is LIFO — before the group tearDown closes db/controller).
ProviderContainer container() {
  final c = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      audioHandlerProvider.overrideWithValue(_handler),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    _handler = _FakeHandler();
    store = AppSettingsStore(db);
  });

  tearDown(() async {
    await _handler.mediaItems.close();
    await db.close();
  });

  testWidgets('arms a 15-min countdown that ticks down every second', (
    tester,
  ) async {
    final c = container();
    c
        .read(sleepTimerProvider.notifier)
        .setDuration(const Duration(minutes: 15));

    var s = c.read(sleepTimerProvider);
    expect(s.active, isTrue);
    expect(s.label, '15:00');
    await tester.pump();
    expect(await store.get('sleep.timer'), contains('"endOfTrack":false'));

    await tester.pump(const Duration(seconds: 1));
    expect(c.read(sleepTimerProvider).label, '14:59');

    await tester.pump(const Duration(seconds: 4));
    expect(c.read(sleepTimerProvider).label, '14:55');

    c.read(sleepTimerProvider.notifier).cancel();
    s = c.read(sleepTimerProvider);
    expect(s.active, isFalse);
    await tester.pump();
    expect(await store.get('sleep.timer'), isNull);
  });

  testWidgets('expiry pauses playback and clears the timer', (tester) async {
    final c = container();
    c
        .read(sleepTimerProvider.notifier)
        .setDuration(const Duration(minutes: 15));

    // Fake clock fires the ticker 900 times; the monotonic bound reaches 0.
    await tester.pump(const Duration(minutes: 15));
    expect(_handler.paused, isTrue);
    expect(c.read(sleepTimerProvider).active, isFalse);

    await tester.pump();
    expect(await store.get('sleep.timer'), isNull);
  });

  testWidgets('end of track pauses when the successor item starts', (
    tester,
  ) async {
    final c = container();
    _handler.mediaItems.add(MediaItem(id: 't1', title: 'One'));
    await tester.pump();

    c.read(sleepTimerProvider.notifier).setEndOfTrack();
    await tester.pump();
    expect(c.read(sleepTimerProvider).endOfTrack, isTrue);
    expect(_handler.paused, isFalse);
    expect(await store.get('sleep.timer'), contains('"endOfTrack":true'));

    // Same id again — nothing ends.
    _handler.mediaItems.add(MediaItem(id: 't1', title: 'One'));
    await tester.pump();
    expect(_handler.paused, isFalse);

    // Successor starts = the watched track ended.
    _handler.mediaItems.add(MediaItem(id: 't2', title: 'Two'));
    await tester.pump();
    expect(_handler.paused, isTrue);
    expect(c.read(sleepTimerProvider).active, isFalse);
  });

  testWidgets('a saved future deadline resumes the countdown at boot', (
    tester,
  ) async {
    final deadline = DateTime.now()
        .add(const Duration(minutes: 40))
        .millisecondsSinceEpoch;
    await store.set(
      'sleep.timer',
      jsonEncode({'deadlineUtcMs': deadline, 'endOfTrack': false}),
    );

    final c = container();
    expect(c.read(sleepTimerProvider).active, isFalse); // restore pending
    await tester.pump();

    final restored = c.read(sleepTimerProvider);
    expect(restored.active, isTrue);
    expect(
      restored.remainingMs,
      inInclusiveRange(39 * 60 * 1000, 40 * 60 * 1000),
    );

    await tester.pump(const Duration(seconds: 1));
    expect(c.read(sleepTimerProvider).remainingMs, restored.remainingMs - 1000);

    c.read(sleepTimerProvider.notifier).cancel();
    await tester.pump();
    expect(await store.get('sleep.timer'), isNull);
  });

  testWidgets('a deadline that passed while away clears silently', (
    tester,
  ) async {
    await store.set(
      'sleep.timer',
      jsonEncode({
        'deadlineUtcMs': DateTime.now().millisecondsSinceEpoch - 1000,
        'endOfTrack': false,
      }),
    );

    final c = container();
    c.read(sleepTimerProvider);
    await tester.pump();
    expect(c.read(sleepTimerProvider).active, isFalse);
    expect(await store.get('sleep.timer'), isNull);
  });

  testWidgets('a saved end-of-track flag re-arms at boot', (tester) async {
    await store.set(
      'sleep.timer',
      jsonEncode({'deadlineUtcMs': null, 'endOfTrack': true}),
    );

    final c = container();
    c.read(sleepTimerProvider);
    await tester.pump();
    expect(c.read(sleepTimerProvider).endOfTrack, isTrue);

    _handler.mediaItems.add(MediaItem(id: 'x', title: 'X'));
    await tester.pump();
    expect(_handler.paused, isFalse); // first item only seeds the transition

    _handler.mediaItems.add(MediaItem(id: 'y', title: 'Y'));
    await tester.pump();
    expect(_handler.paused, isTrue);
    expect(c.read(sleepTimerProvider).active, isFalse);
  });
}
