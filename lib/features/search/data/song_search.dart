import '../../../core/db/app_database.dart';

/// M8f — local library search (Lark's head search).
///
/// Matches title, artist, album, folder path and file name. Every
/// whitespace-separated token must appear somewhere (case-insensitive), so
/// "bohemian queen" and "queen bohemian" both match, and a folder name finds
/// every song inside it. A blank query matches nothing: the screen shows its
/// "type to search" state instead of dumping the whole library.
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
        final haystack =
            '${track.title}\n${track.artist}\n${track.album}\n'
                    '${track.folderPath}\n${track.fileName}'
                .toLowerCase();
        return tokens.every(haystack.contains);
      })
      .toList(growable: false);
}
