/// Loose matching for catalog search results.
///
/// Catalog APIs return their best guesses even when nothing really matches.
/// These helpers reject hits whose returned release/track/artist metadata
/// clearly belongs to a different work, while accepting minimal payloads
/// without metadata fields.
library;

/// Rejects iTunes hits whose returned metadata clearly belongs to a different
/// release/artist. Minimal responses without metadata fields are accepted.
bool iTunesResultMatches(
  Map<dynamic, dynamic> result, {
  required String query,
  required String? artist,
}) {
  final wanted = _normalize(query);
  final collection = _normalize(result['collectionName'] as String?);
  final track = _normalize(result['trackName'] as String?);
  if (wanted.isNotEmpty && (collection.isNotEmpty || track.isNotEmpty)) {
    final nameMatches =
        _looseMatch(wanted, collection) || _looseMatch(wanted, track);
    if (!nameMatches) return false;
  }

  final wantedArtist = _normalize(artist);
  final gotArtist = _normalize(result['artistName'] as String?);
  const placeholderArtists = {
    '',
    'unknown',
    'unknown artist',
    '<unknown>',
    'various artists',
  };
  if (gotArtist.isNotEmpty && !placeholderArtists.contains(wantedArtist)) {
    if (!_looseMatch(wantedArtist, gotArtist)) return false;
  }
  return true;
}

/// Lowercase alphanumerics with collapsed spaces.
String _normalize(String? value) {
  final raw = (value ?? '').toLowerCase();
  return raw.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}

/// True when one normalized string contains the other or the smaller side
/// shares most of its words with the larger side (e.g. "Jazz" vs
/// "Jazz (Deluxe Edition)" or "Queen" vs "Queen & Adam Lambert").
bool _looseMatch(String a, String b) {
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b || a.contains(b) || b.contains(a)) return true;
  final wa = a.split(' ').where((w) => w.length > 1).toSet();
  final wb = b.split(' ').where((w) => w.length > 1).toSet();
  if (wa.isEmpty || wb.isEmpty) return false;
  final shared = wa.intersection(wb).length;
  final smaller = wa.length < wb.length ? wa.length : wb.length;
  return shared / smaller >= 0.6;
}
