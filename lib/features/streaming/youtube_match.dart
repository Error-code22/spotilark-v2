/// Picks the YouTube search result that actually matches a recognized song.
///
/// "Play the first result" is unsafe: YouTube happily returns unrelated
/// popular videos when it has no good match (searching an obscure track can
/// return a completely different artist). This pure matcher only accepts a
/// result whose title contains the song title and whose text mentions the
/// artist. When nothing qualifies, the caller reports "not found" instead of
/// playing the wrong song.
library;

import 'online_search.dart';

/// Words that carry no identity in a title/artist comparison.
const _stopwords = <String>{
  'the', 'a', 'an', 'and', 'or', 'of', 'to', 'in', 'on', 'for', 'with',
  'feat', 'ft', 'featuring', 'official', 'video', 'audio', 'lyrics',
  'lyric', 'full', 'song', 'music', 'remaster', 'remastered', 'version',
  'visualizer', 'visualiser', 'hd', 'hq', '4k', 'explicit', 'clean',
};

/// Drops guest credits so "Song (feat. Guest)" still matches "Song".
///
/// Shazam includes featured artists in the title, while the matching YouTube
/// video often does not. Comparing the full token list would then reject the
/// right video (or accept nothing at all).
String _stripCredits(String value) {
  var cleaned = value.replaceAll(
    RegExp(
      r'[\(\[]\s*(?:feat|ft|featuring|with)\.?\s[^\)\]]*[\)\]]',
      caseSensitive: false,
    ),
    ' ',
  );
  cleaned = cleaned.replaceAll(
    RegExp(r'\s+(?:feat|ft|featuring)\.?\s+.*$', caseSensitive: false),
    ' ',
  );
  return cleaned;
}

List<String> _tokens(String value) {
  return _stripCredits(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(' ')
      .where((token) => token.length > 1 && !_stopwords.contains(token))
      .toList();
}

/// The best result for [artist]/[title], or null when none is a real match.
///
/// A result qualifies only when its title contains the song title (at least
/// 60% of the significant title words, or the single word when the title is
/// one word) and its title or uploader mentions the artist.
OnlineTrack? bestYouTubeMatch(
  List<OnlineTrack> results, {
  required String artist,
  required String title,
}) {
  final titleTokens = _tokens(title);
  final artistTokens = _tokens(artist);
  if (titleTokens.isEmpty) return null;

  OnlineTrack? best;
  var bestScore = 0.0;

  for (final track in results) {
    final haystack = _tokens('${track.title} ${track.uploader}').toSet();
    final titleHits = titleTokens.where(haystack.contains).length;
    final artistHits = artistTokens.where(haystack.contains).length;

    final titleCoverage = titleHits / titleTokens.length;
    final titleOk = titleTokens.length == 1
        ? titleHits == 1
        : titleCoverage >= 0.6;
    final artistOk = artistTokens.isEmpty || artistHits >= 1;
    if (!titleOk || !artistOk) continue;

    final artistCoverage = artistTokens.isEmpty
        ? 1.0
        : artistHits / artistTokens.length;
    final score = titleCoverage * 0.7 + artistCoverage * 0.3;
    if (score > bestScore) {
      bestScore = score;
      best = track;
    }
  }

  return best;
}
