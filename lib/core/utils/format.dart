/// Duration formatting shared by the library rows, minibar ring, seek bar and
/// queue (PLAN.md §3: no per-feature duplicates of helpers).
library;

/// `m:ss` — always minutes:seconds, even past an hour (`60:00`, matching the
/// behaviour enshrined by the SongTile tests and Lark's row format).
/// Returns '' for zero/negative durations (empty before the first tick).
String formatDuration(Duration duration) {
  if (duration <= Duration.zero) return '';
  final totalSeconds = duration.inSeconds;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Convenience overload for millisecond sources (drift's `durationMs`).
String formatDurationMs(int millis) => formatDuration(Duration(milliseconds: millis));

/// Transport-clock variant: `0:00` at the start.
///
/// Unlike [formatDuration] (which returns '' for unknown/zero row durations so
/// library rows do not print a fake value), the player always owns a real
/// clock and should show its zero state.
String formatClock(Duration duration) =>
    duration <= Duration.zero ? '0:00' : formatDuration(duration);

/// `h:mm:ss` when >= 1 hour, otherwise `m:ss`. Used by the player's time
/// display so long narrations/videos show hours (e.g. `10:52:26` instead of
/// `652:26`). Returns '' for zero/negative durations.
String formatDurationHms(Duration duration) {
  if (duration <= Duration.zero) return '';
  final totalSeconds = duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// Transport-clock variant with hours: `0:00:00` at the start.
String formatClockHms(Duration duration) =>
    duration <= Duration.zero ? '0:00:00' : formatDurationHms(duration);

/// Human total for group subtitles: "45 min" / "1 h 12 min" / "2 h".
String formatTotalDurationMs(int millis) {
  final minutes = (millis / 60000).round();
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours h' : '$hours h $rest min';
}
