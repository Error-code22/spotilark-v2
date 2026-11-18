/// Stable ids for library rows that have no platform id.
///
/// Android uses the MediaStore `_ID`. A file on disk has no such id, so we
/// derive one from its absolute path: the same file keeps the same id
/// across rescans and across restarts, which is what the `tracks` table
/// (and every favourite, play count and resume point) needs.
///
/// The hash is FNV-1a (64-bit) masked to 53 bits, so the value survives a
/// JSON round-trip and JavaScript number formatting untouched.
library;

/// Id for one file on disk, derived from its absolute path.
int pathTrackId(String absolutePath) => _fnv1a(absolutePath);

/// Id for one album.
///
/// The key is `"<albumArtist>\u0000<album>"`, so the same album name under
/// different artists stays two albums, and the same album split across two
/// folders stays one.
int albumKeyId(String albumArtist, String album) {
  return _fnv1a('$albumArtist\u0000$album');
}

int _fnv1a(String value) {
  const offsetBasis = 0xcbf29ce484222325; // 14695981039346656037
  const prime = 0x100000001b3; // 1099511628211
  const mask64 = 0x7FFFFFFFFFFFFFFF;
  const mask53 = 0x1FFFFFFFFFFFFF; // 2^53 - 1

  var hash = offsetBasis;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * prime) & mask64;
  }
  return hash & mask53;
}
