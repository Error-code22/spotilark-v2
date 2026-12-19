/// Unit tests for room clock offset estimation and drift decisions.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/room_clock.dart';

void main() {
  group('RoomClockOffset', () {
    test('estimate is null with no samples', () {
      final clock = RoomClockOffset();
      expect(clock.estimate, isNull);
      expect(clock.samples, isEmpty);
    });

    test('computes offset from one ping/pong exchange', () {
      // Guest sends ping at guest-clock 1000, receives pong at guest-clock 1100.
      // Host stamped serverTimeMs 2000 when building the pong.
      // rtt = 100, offset = 2000 - (1000 + 50) = 950.
      final clock = RoomClockOffset();
      clock.sample(sentAtMs: 1000, pongServerTimeMs: 2000, receivedAtMs: 1100);
      final estimate = clock.estimate;
      expect(estimate, isNotNull);
      expect(estimate!.offsetMs, 950);
      expect(estimate.rttMs, 100);
    });

    test('ignores negative RTT samples', () {
      final clock = RoomClockOffset();
      clock.sample(sentAtMs: 1100, pongServerTimeMs: 2000, receivedAtMs: 1000);
      expect(clock.estimate, isNull);
    });

    test('keeps lowest-RTT sample of the last 5', () {
      final clock = RoomClockOffset();
      // Add 6 samples with decreasing RTT; the 6th (lowest RTT) wins,
      // and the worst (highest RTT) is dropped when over 5.
      clock.sample(
        sentAtMs: 1000,
        pongServerTimeMs: 2000,
        receivedAtMs: 1200,
      ); // rtt 200, offset 900
      clock.sample(
        sentAtMs: 1000,
        pongServerTimeMs: 2000,
        receivedAtMs: 1150,
      ); // rtt 150, offset 925
      clock.sample(
        sentAtMs: 1000,
        pongServerTimeMs: 2000,
        receivedAtMs: 1100,
      ); // rtt 100, offset 950
      clock.sample(
        sentAtMs: 1000,
        pongServerTimeMs: 2000,
        receivedAtMs: 1080,
      ); // rtt 80,  offset 960
      clock.sample(
        sentAtMs: 1000,
        pongServerTimeMs: 2000,
        receivedAtMs: 1060,
      ); // rtt 60,  offset 970
      clock.sample(
        sentAtMs: 1000,
        pongServerTimeMs: 2000,
        receivedAtMs: 1040,
      ); // rtt 40,  offset 980

      expect(clock.samples.length, 5);
      // Best (lowest RTT) is first.
      expect(clock.samples.first.rttMs, 40);
      expect(clock.estimate!.offsetMs, 980);
      expect(clock.estimate!.rttMs, 40);
    });
  });

  group('RoomDrift', () {
    late List<int> nowMs;
    late RoomDrift drift;

    setUp(() {
      nowMs = [1_700_000_000_000];
      drift = RoomDrift(
        offsetMs: () => 0, // guest and host clocks aligned
        now: () => DateTime.fromMillisecondsSinceEpoch(nowMs.first),
      );
    });

    RoomStateSnapshot playingSnapshot({
      int seq = 1,
      int serverTimeMs = 0,
      int positionMs = 10000,
    }) {
      return RoomStateSnapshot(
        roomId: 'room-1',
        seq: seq,
        serverTimeMs: serverTimeMs,
        playing: true,
        positionMs: positionMs,
        durationMs: 214000,
      );
    }

    RoomStateSnapshot pausedSnapshot({
      int seq = 1,
      int serverTimeMs = 0,
      int positionMs = 10000,
    }) {
      return RoomStateSnapshot(
        roomId: 'room-1',
        seq: seq,
        serverTimeMs: serverTimeMs,
        playing: false,
        positionMs: positionMs,
        durationMs: 214000,
      );
    }

    test('target position while playing advances with guest clock', () {
      // positionMs=10000 at serverTimeMs=0, offset=0. At nowMs=5000:
      // target = 10000 + (5000 - 0) = 15000.
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      final target = drift.targetPositionMs(snapshot, 5000);
      expect(target, 15000);
    });

    test('target position while paused stays at positionMs', () {
      final snapshot = pausedSnapshot(positionMs: 10000);
      final target = drift.targetPositionMs(snapshot, 50000);
      expect(target, 10000);
    });

    test('target position accounts for clock offset', () {
      final offsetDrift = RoomDrift(
        offsetMs: () => 1000, // host is 1s ahead
        now: () => DateTime.fromMillisecondsSinceEpoch(nowMs.first),
      );
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      // hostNow = 5000 + 1000 = 6000; target = 10000 + (6000 - 0) = 16000.
      final target = offsetDrift.targetPositionMs(snapshot, 5000);
      expect(target, 16000);
    });

    test('no seek when within playing threshold (750 ms)', () {
      // target = 10000 + (0 - 0) = 10000 at nowMs=0; actual = 10000, drift 0.
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      final result = drift.decide(snapshot, 10000, 0);
      expect(result.decision, RoomDriftDecision.none);
    });

    test('seek when drift exceeds 750 ms while playing', () {
      // At nowMs=0, target = 10000. actual = 11000, drift = 1000 > 750.
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      final result = drift.decide(snapshot, 11000, 0);
      expect(result.decision, RoomDriftDecision.seek);
      expect(result.targetMs, 10000);
      expect(result.driftMs, 1000);
    });

    test('seek when behind by more than 750 ms while playing', () {
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      final result = drift.decide(snapshot, 9000, 0);
      expect(result.decision, RoomDriftDecision.seek);
      expect(result.driftMs, 1000);
    });

    test('no seek when within paused threshold (250 ms)', () {
      final snapshot = pausedSnapshot(positionMs: 10000);
      final result = drift.decide(snapshot, 10200, 0);
      expect(result.decision, RoomDriftDecision.none);
    });

    test('seek when drift exceeds 250 ms while paused', () {
      final snapshot = pausedSnapshot(positionMs: 10000);
      final result = drift.decide(snapshot, 10300, 0);
      expect(result.decision, RoomDriftDecision.seek);
      expect(result.driftMs, 300);
    });

    test('no seek-thrash: minimum 1.5 s between seeks', () {
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      // First seek at nowMs=0: drift 2000 > 750, seek allowed.
      final r1 = drift.decide(snapshot, 12000, 0);
      expect(r1.decision, RoomDriftDecision.seek);

      // Immediately again at nowMs=0 (no time passed): still throttled.
      final r2 = drift.decide(snapshot, 12000, 0);
      expect(r2.decision, RoomDriftDecision.none);

      // Advance 1.4 s: still under 1.5 s, throttled.
      nowMs[0] += 1400;
      final r3 = drift.decide(snapshot, 12000, 1400);
      expect(r3.decision, RoomDriftDecision.none);

      // Advance 1.6 s total: over 1.5 s, seek allowed again.
      nowMs[0] += 200;
      // target at nowMs=1600 is 10000+1600=11600; actual 9000 => drift 2600.
      final r4 = drift.decide(snapshot, 9000, 1600);
      expect(r4.decision, RoomDriftDecision.seek);
    });

    test('markSeek and resetSeek control the interval', () {
      final snapshot = playingSnapshot(serverTimeMs: 0, positionMs: 10000);
      final r1 = drift.decide(snapshot, 12000, 0);
      expect(r1.decision, RoomDriftDecision.seek);

      // Manually mark a seek just now; next decide is throttled.
      drift.markSeek();
      final r2 = drift.decide(snapshot, 12000, 0);
      expect(r2.decision, RoomDriftDecision.none);

      // resetSeek clears it.
      drift.resetSeek();
      final r3 = drift.decide(snapshot, 12000, 0);
      expect(r3.decision, RoomDriftDecision.seek);
    });

    test('stale seq does not affect drift decision (pure per-frame)', () {
      // Each decide is independent; seq isn't used in the math.
      final s1 = playingSnapshot(seq: 1, serverTimeMs: 0, positionMs: 10000);
      final s2 = playingSnapshot(seq: 100, serverTimeMs: 0, positionMs: 10000);
      final r1 = drift.decide(s1, 12000, 0);
      drift.resetSeek();
      final r2 = drift.decide(s2, 12000, 0);
      expect(r1.decision, RoomDriftDecision.seek);
      expect(r2.decision, RoomDriftDecision.seek);
      expect(r1.targetMs, r2.targetMs);
    });
  });
}
