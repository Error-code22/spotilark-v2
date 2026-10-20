import '../../../core/db/app_database.dart';

/// M8f — local library search (Lark's head search: title / artist / album).
///
/// Every whitespace-separated token must appear somewhere in the track's
/// title, artist or album (case-insensitive), so "bohemian queen" and
/// "queen bohemian" both match. A blank query matches nothing: the screen
/// shows its "type to search" state instead of dumping the whole library.
List<Track> searchSongs(List<Track> tracks, String query) {
  final tokens = query
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  if (tokens.isEmpty) return const [];

  return tracks
      .where((track) {
        final haystack = '${track.title}\n${track.artist}\n${track.album}'
            .toLowerCase();
        return tokens.every(haystack.contains);
      })
      .toList(growable: false);
}
