// M11 R5 — local recognition history model and repository.
// No audio bytes, no fingerprints, no network anywhere.

library;

/// Immutable record of a successful Shazam identification.
///
/// Stored in the `recognitions` table (schema v11). The table is pruned to the
/// newest 100 rows on every insert. `id` is the SQLite rowid (AUTOINCREMENT),
/// `createdAtMs` is the epoch-ms timestamp when the recognition was saved.
class RecognitionRecord {
  const RecognitionRecord({
    this.id,
    this.shazamKey = '',
    required this.title,
    this.artist = '',
    this.album = '',
    this.artworkUrl,
    this.score = 0.0,
    this.matchedTrackId,
    this.deviceLabel = '',
    this.clipMs = 0,
    required this.createdAtMs,
  });

  /// SQLite rowid (AUTOINCREMENT). Null for a record not yet inserted.
  final int? id;

  /// Shazam track key used to correlate results and cache lookups.
  final String shazamKey;

  /// Track title (never null/empty for a valid Shazam result).
  final String title;

  /// Artist name (may be empty if Shazam didn't return one).
  final String artist;

  /// Album name (may be empty).
  final String album;

  /// Artwork image URL, or null when Shazam didn't provide one.
  final String? artworkUrl;

  /// Match confidence score (0.0–1.0).
  final double score;

  /// Local library track id if this recognition matched a track in the user's
  /// library. Null when not matched or not yet validated.
  final int? matchedTrackId;

  /// Human-readable label of the device that performed the recognition
  /// (e.g. "Pixel 8", "Living Room PC").
  final String deviceLabel;

  /// Duration of the captured audio clip in milliseconds.
  final int clipMs;

  /// Epoch milliseconds when this recognition was persisted.
  final int createdAtMs;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RecognitionRecord &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          shazamKey == other.shazamKey &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          artworkUrl == other.artworkUrl &&
          score == other.score &&
          matchedTrackId == other.matchedTrackId &&
          deviceLabel == other.deviceLabel &&
          clipMs == other.clipMs &&
          createdAtMs == other.createdAtMs;

  @override
  int get hashCode => Object.hash(
    id,
    shazamKey,
    title,
    artist,
    album,
    artworkUrl,
    score,
    matchedTrackId,
    deviceLabel,
    clipMs,
    createdAtMs,
  );

  @override
  String toString() =>
      'RecognitionRecord(id: $id, key: $shazamKey, title: $title, '
      'artist: $artist, score: $score, createdAtMs: $createdAtMs)';
}
