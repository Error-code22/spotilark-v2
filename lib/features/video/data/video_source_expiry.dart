/// Expiry policy for online video sources.
///
/// Signed YouTube URLs are valid for roughly six hours. The screen mirrors
/// the audio handler's policy: pause shortly before expiry, then re-resolve
/// when the user resumes. Local file paths never expire and pass `null`.
library;

/// Auto-pause this long after the source was resolved, so a signed URL cannot
/// die mid-stream.
const Duration videoAutoPauseAfter = Duration(hours: 5, minutes: 30);

/// A resume at or past this age re-resolves before handing the URL back to
/// the engine.
const Duration videoSourceStaleAfter = Duration(hours: 5, minutes: 45);

/// True when a source resolved at [resolvedAt] is old enough that resuming it
/// as-is may hit an expired URL.
///
/// [resolvedAt] is null for local files, which never go stale.
bool isVideoSourceStale(
  DateTime? resolvedAt, {
  required DateTime now,
  Duration staleAfter = videoSourceStaleAfter,
}) {
  if (resolvedAt == null) return false;
  return !now.isBefore(resolvedAt.add(staleAfter));
}
