/// Long-form resume rules shared by the audio engine, the local database and
/// the Continue listening screen.
///
/// Only long tracks get a resume point: restarting a three-minute song from
/// the middle is rarely what a listener wants, while a two-hour narration or
/// podcast episode is unusable without it. The same thresholds live in ONE
/// place so the engine and the database cannot disagree about what counts.
abstract final class ResumePolicy {
  /// Below this, a track is treated as a song, not long-form listening.
  static const Duration minTrackDuration = Duration(minutes: 10);

  /// Ignore the first half-minute — resuming an intro is not useful.
  static const Duration minSavedPosition = Duration(seconds: 30);

  /// Near the end a track counts as finished, so the next play starts over.
  static const Duration endGuard = Duration(seconds: 30);

  static bool isLongForm(Duration? duration) =>
      duration != null && duration >= minTrackDuration;

  /// Whether [position] is a meaningful place to resume inside [duration].
  static bool canResume({
    required Duration position,
    required Duration duration,
  }) {
    if (!isLongForm(duration)) return false;
    if (position < minSavedPosition) return false;
    return position < duration - endGuard;
  }

  /// The position worth persisting, or null when the stored row should be
  /// cleared (too early, too near the end, or not long-form at all).
  static Duration? positionToSave({
    required Duration position,
    required Duration duration,
  }) {
    if (!isLongForm(duration)) return null;
    if (position < minSavedPosition) return null;
    if (position >= duration - endGuard) return null;
    return position;
  }
}
