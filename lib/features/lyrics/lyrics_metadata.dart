/// Cleanup helpers for track metadata used in online lyrics queries.
///
/// YouTube-style titles carry noise — `(Official Video)`, `[HD]`, `feat. X`,
/// `- Remastered 2011`, `| Lyric Video` — that makes exact and search queries
/// miss. [cleanLyricsQuery] strips that junk while [LyricsQuery] keeps the
/// cleaned pair together with its provenance.
library;

/// A cleaned (or raw) title/artist pair ready to send to a lyrics source.
class LyricsQuery {
  const LyricsQuery({required this.title, required this.artist});

  final String title;
  final String artist;
}

/// Noise words removed when they appear inside bracketed groups.
const List<String> _noiseWords = <String>[
  'official',
  'video',
  'audio',
  'lyrics',
  'lyric',
  'hd',
  'hq',
  '4k',
  'mv',
  'visualizer',
  'remaster',
  'remastered',
  'live',
  'explicit',
];

/// Trailing `- ...` suffix words.
const List<String> _suffixWords = <String>[
  'remastered',
  'remaster',
  'live',
  'radio edit',
  'radio-edit',
  'explicit',
];

/// Leading connectors for a feat. clause (with or without trailing punctuation).
const List<String> _featLead = <String>['feat', 'ft', 'featuring'];

/// Punctuation stripped from the start/end of a cleaned field.
const String _punctuation = '. ,;:!-—–|/\\\'()"[]{}';

/// Simple, anchored patterns — no backtracking risk on long titles.
final RegExp _bracketedNoise = RegExp(
  r'[\(\[][^\(\]]*\b(?:' +
      _noiseWords.map(_escapeRe).join('|') +
      r')\b[^\(\]]*[\)\]]',
  caseSensitive: false,
);
final RegExp _pipeSegment = RegExp(r'\s*\|.*$');
final RegExp _dashSuffix = RegExp(
  r'\s*-\s*(?:' + _suffixWords.map(_escapeRe).join('|') + r')\b.*$',
  caseSensitive: false,
);
final RegExp _featClause = RegExp(
  r'\s+(?:' + _featLead.map(_escapeRe).join('|') + r')\b.*$',
  caseSensitive: false,
);

/// Escape [value] for use inside a regex (and inside a character class).
///
/// Hand-rolled escaping missed `-`, which then formed a `!`–`—` range inside
/// the punctuation class and swallowed whole field values.
String _escapeRe(String value) =>
    // `RegExp.escape` leaves `-` alone, and a bare `-` inside `[...]` starts a
    // range. Escaping it keeps character classes honest.
    RegExp.escape(value).replaceAll('-', r'\-');

/// Collapse runs of whitespace into single spaces and trim.
String _collapse(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Strip leading/trailing punctuation characters.
String _stripPunctuation(String value) {
  final start = RegExp(r'^[' + _escapeRe(_punctuation) + r']+');
  final end = RegExp(r'[' + _escapeRe(_punctuation) + r']+$');
  return value.replaceFirst(start, '').replaceFirst(end, '').trim();
}

/// Clean a title/artist pair for use in lyrics lookups.
///
/// Removes bracketed noise groups, trailing `feat.`/`ft.`/`featuring`
/// clauses, trailing `| ...` YouTube segments, and trailing `- Remastered ...`
/// / `- Live ...` / `- Radio Edit` style suffixes. Collapses whitespace, trims,
/// and strips leading/trailing punctuation. Never returns an empty title if the
/// input had one; when nothing matches the input is returned unchanged except
/// for whitespace normalisation.
LyricsQuery cleanLyricsQuery(String title, String artist) {
  final cleanedTitle = _cleanField(title, isTitle: true);
  final cleanedArtist = _cleanField(artist, isTitle: false);

  // Never return an empty title if the input had one.
  final finalTitle = cleanedTitle.isNotEmpty ? cleanedTitle : title.trim();
  return LyricsQuery(title: finalTitle, artist: cleanedArtist);
}

String _cleanField(String value, {required bool isTitle}) {
  var result = value;

  // Bracketed noise groups (both (...) and [...]).
  result = result.replaceAll(_bracketedNoise, ' ');

  // Trailing `| ...` YouTube-style segment.
  result = result.replaceFirst(_pipeSegment, '');

  // Trailing `- Remastered ...` / `- Live ...` / `- Radio Edit` suffix.
  result = result.replaceFirst(_dashSuffix, '');

  // Trailing feat. / ft. / featuring clause (and its leading part).
  result = result.replaceFirst(_featClause, '');

  result = _collapse(result);
  result = _stripPunctuation(result);

  return result;
}
