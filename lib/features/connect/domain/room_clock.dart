/// Room clock synchronisation and drift decisions.
///
/// The host is the clock: `roomState` carries `positionMs` measured at
/// `serverTimeMs`. A guest estimates the host-guest clock offset from
/// ping/pong and seeks when drift exceeds a threshold, never seek-thrashing.
///
/// Pure Dart: no Flutter, no sockets.
library;

/// A single ping/pong RTT sample used to estimate clock offset.
class PingSample {
  const PingSample({required this.rttMs, required this.offsetMs});
  final int rttMs;
  final int offsetMs;
}

/// Result of applying an offset estimate to a guest-local clock.
class RoomClockEstimate {
  const RoomClockEstimate({required this.offsetMs, required this.rttMs});

  /// Estimated offset: host clock minus guest clock (milliseconds).
  ///
  /// `guestLocalTime + offsetMs ≈ hostClockTime`.
  final int offsetMs;

  /// Round-trip time of the sample that produced this estimate (milliseconds).
  final int rttMs;
}

/// Estimates the host-guest clock offset from ping/pong samples.
///
/// Offset for one exchange:
///   offset = serverTimeMs - (sentAtMs + rttMs / 2)
///
/// Keeps the last 5 samples and reports the lowest-RTT one as the current
/// estimate. Re-estimating every ~5 s keeps up with clock drift without
/// over-pinging.
///
/// Timestamps are supplied by the caller, so this class needs no clock of its
/// own.
class RoomClockOffset {
  RoomClockOffset();

  /// The recorded samples, lowest RTT first (a copy).
  List<PingSample> get samples => List<PingSample>.from(_samples);

  /// Current best estimate, or null when no sample has been recorded.
  RoomClockEstimate? get estimate {
    if (_samples.isEmpty) return null;
    final best = _samples.first;
    return RoomClockEstimate(offsetMs: best.offsetMs, rttMs: best.rttMs);
  }

  /// Feeds one ping/pong exchange.
  ///
  /// [sentAtMs] is the guest's clock (ms since epoch) when the ping was sent.
  /// [pongServerTimeMs] is the host's clock when the pong was built
  /// (`ConnectPong.serverTimeMs`).
  /// [receivedAtMs] is the guest's clock when the pong was received.
  ///
  /// Samples with a negative RTT are ignored.
  void sample({
    required int sentAtMs,
    required int pongServerTimeMs,
    required int receivedAtMs,
  }) {
    final rttMs = receivedAtMs - sentAtMs;
    if (rttMs < 0) return;
    // offset = serverTime - (send + rtt/2)
    final offsetMs = pongServerTimeMs - (sentAtMs + (rttMs / 2).round());
    _addSample(PingSample(rttMs: rttMs, offsetMs: offsetMs));
  }

  void _addSample(PingSample sample) {
    _samples.add(sample);
    _samples.sort((a, b) => a.rttMs.compareTo(b.rttMs));
    if (_samples.length > 5) {
      _samples.removeLast();
    }
  }

  final List<PingSample> _samples = <PingSample>[];
}

/// Decision about whether the guest should correct its playhead.
enum RoomDriftDecision {
  /// No seek needed; keep following.
  none,

  /// Seek to [targetMs] to catch up with the host.
  seek,
}

/// The result of a drift check.
class RoomDriftResult {
  const RoomDriftResult({
    required this.decision,
    required this.targetMs,
    required this.driftMs,
  });
  final RoomDriftDecision decision;

  /// Target playhead position (guest-local ms).
  final int targetMs;

  /// Absolute drift from the target (milliseconds).
  final int driftMs;
}

/// Computes the host's target playhead at a given guest-local time and decides
/// whether a corrective seek is needed.
///
/// While playing: `target = positionMs + ((nowMs + offsetMs) - serverTimeMs)`.
/// While paused: `target = positionMs` (no drift).
///
/// Seek when `|actual - target|` exceeds 750 ms while playing or 250 ms while
/// paused, and at least 1.5 s has elapsed since the last corrective seek.
class RoomDrift {
  /// Threshold while playing before a corrective seek.
  static const Duration playingThreshold = Duration(milliseconds: 750);

  /// Threshold while paused before a corrective seek.
  static const Duration pausedThreshold = Duration(milliseconds: 250);

  /// Minimum time between corrective seeks to avoid seek-thrash.
  static const Duration minSeekInterval = Duration(milliseconds: 1500);

  RoomDrift({required this._offsetMs, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final int Function() _offsetMs;
  final DateTime Function() _now;
  DateTime? _lastSeekAt;

  /// Target playhead position (guest-local ms) at [nowMs] given [snapshot].
  int targetPositionMs(RoomStateSnapshot snapshot, int nowMs) {
    if (!snapshot.playing) return snapshot.positionMs;
    final hostNow = nowMs + _offsetMs();
    return snapshot.positionMs + (hostNow - snapshot.serverTimeMs);
  }

  /// Whether a corrective seek is warranted now.
  ///
  /// [snapshot] is the most recent applied room snapshot.
  /// [actualMs] is the guest's actual playhead (guest-local ms).
  /// [nowMs] is the guest's local clock (ms since epoch).
  ///
  /// Returns a [RoomDriftResult]. When [decision] is [RoomDriftDecision.seek]
  /// the caller should seek to [targetMs] and call [markSeek].
  RoomDriftResult decide(RoomStateSnapshot snapshot, int actualMs, int nowMs) {
    final target = targetPositionMs(snapshot, nowMs);
    final drift = (actualMs - target).abs();
    final threshold = snapshot.playing
        ? playingThreshold.inMilliseconds
        : pausedThreshold.inMilliseconds;
    final canSeek =
        _lastSeekAt == null ||
        _now().difference(_lastSeekAt!) >= minSeekInterval;

    if (drift > threshold && canSeek) {
      _lastSeekAt = _now();
      return RoomDriftResult(
        decision: RoomDriftDecision.seek,
        targetMs: target,
        driftMs: drift,
      );
    }
    return RoomDriftResult(
      decision: RoomDriftDecision.none,
      targetMs: target,
      driftMs: drift,
    );
  }

  /// Records that a corrective seek was issued, enforcing the minimum interval.
  void markSeek() => _lastSeekAt = _now();

  /// Clears the last-seek timestamp (e.g. on a track change).
  void resetSeek() => _lastSeekAt = null;
}

/// A room playback snapshot with the fields needed for drift math.
///
/// This is a thin structural view; the wire frame is [ConnectRoomState] in
/// `connect_protocol.dart`. Keeping it separate lets drift logic stay pure and
/// testable without importing the full protocol message.
class RoomStateSnapshot {
  const RoomStateSnapshot({
    required this.roomId,
    required this.seq,
    required this.serverTimeMs,
    required this.playing,
    required this.positionMs,
    required this.durationMs,
  });

  final String roomId;
  final int seq;
  final int serverTimeMs;
  final bool playing;
  final int positionMs;
  final int durationMs;
}
