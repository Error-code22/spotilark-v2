/// Eligibility rules for catalog cover-art lookups.
///
/// MediaStore leaves untagged audio (voice notes, game clips, downloads) with
/// placeholder album/artist tags or a shared `album_id` of 0. Looking those
/// rows up in MusicBrainz/iTunes by title returns an unrelated catalog image,
/// which then appears as a "gallery photo" cover on a voice recording. Only
/// rows with real metadata are worth an online lookup; invalid album ids are
/// never used as cache keys.
library;

const _placeholderAlbums = {
  '',
  'unknown',
  '<unknown>',
  'unknown album',
  'unknown artist',
  'null',
  'none',
  'n/a',
  'no album',
  'untitled',
  'recordings',
  'recording',
  'voice recordings',
  'voice recording',
  'voice notes',
  'voice memo',
  'voice memos',
  'sound recordings',
  'audio recordings',
  'my recordings',
  'recorded',
  'microphone',
  'audio',
};

const _placeholderTitles = {
  '',
  'unknown',
  '<unknown>',
  'unknown title',
  'unknown track',
  'untitled',
  'null',
  'none',
  'audio',
  'track',
  'recording',
};

/// Generated recorder names: "Recording 3", "New recording 5", "Voice 001",
/// "Voice Memo 2", "recording_20261219_123456", "Audio 1", plain digits.
final _generatedRecordingTitle = RegExp(
  r'^(new\s+)?(voice|audio|sound|recording|record|memo|clip|track|mic|dictaphone)'
  r'(\s*(note|memo|recording|clip|file|message|notes))?'
  r'([\s\-_#.:]*\d+)*$',
  caseSensitive: false,
);

/// True when the album/title metadata is specific enough for an online
/// catalog lookup. Ignores [albumId]; see [isEligibleCoverArtJob].
bool isUsableCoverArtMetadata({
  required String album,
  required String? artist,
  required String? title,
}) {
  final albumNorm = album.trim().toLowerCase();
  if (!_placeholderAlbums.contains(albumNorm)) return true;

  // Placeholder album: allow the song-title fallback only for a real title.
  final titleNorm = (title ?? '').trim().toLowerCase();
  if (_placeholderTitles.contains(titleNorm)) return false;
  if (_generatedRecordingTitle.hasMatch(titleNorm)) return false;
  if (RegExp(r'^\d+$').hasMatch(titleNorm)) return false;
  return true;
}

/// True when [albumId]/[album]/[artist]/[title] are specific enough that a
/// catalog lookup will not attach a random cover to an untagged recording.
bool isEligibleCoverArtJob({
  required int albumId,
  required String album,
  required String? artist,
  required String? title,
}) {
  if (albumId <= 0) return false;
  return isUsableCoverArtMetadata(album: album, artist: artist, title: title);
}
