/// LRC parsing — the offline lyrics core (Screen-Spec §6.1: Lark's
/// `LpLyricsDetailView`/`LpLyricsPlayerView` render synced lines; this file
/// turns a `.lrc` file's text into those lines).
///
/// Format coverage:
/// - Timestamps `[mm:ss]`, `[mm:ss.x]` (deci-seconds), `[mm:ss.xx]` (centi),
///   `[mm:ss.xxx]` (milli). A line may carry several timestamps — each gets
///   its own [LrcLine] with the same text.
/// - Metadata tags `[ti:…]` `[ar:…]` `[al:…]` `[length:…]` etc. are skipped.
/// - `[offset:±ms]` shifts every line (`timeMs + offset`: positive = lyrics
///   shown later — the de-facto player convention).
/// - No timestamped lines at all → plain-lyrics fallback ([LrcDocument] with
///   `isSynced == false`): a static list, no highlight or seek, mirroring
///   Lark's non-synced `view_txt_lyrics` view.
library;

/// One word inside a line, when the source carries Enhanced LRC tags
/// (`[00:27.40]<00:27.40>I <00:27.55>been`). Empty for ordinary LRC.
class LyricWord {
  const LyricWord({
    required this.timeMs,
    required this.endMs,
    required this.text,
  });

  final int timeMs;

  /// The next word's start, or a short estimate for the last word. Only used
  /// for word-level highlighting; start is what drives the karaoke sweep.
  final int endMs;

  final String text;

  @override
  String toString() => 'LyricWord(${timeMs}ms-$endMs, "$text")';
}

/// One timed lyric line.
class LrcLine {
  const LrcLine({
    required this.timeMs,
    required this.text,
    this.words = const [],
  });

  final int timeMs;
  final String text;

  /// Word timings from Enhanced LRC, sorted by start. Empty for line-synced
  /// and plain documents.
  final List<LyricWord> words;

  bool get hasWords => words.isNotEmpty;

  @override
  String toString() => 'LrcLine(${timeMs}ms, "$text")';
}

/// Parsed lyrics: either synced (timestamped lines, sorted) or plain text.
class LrcDocument {
  const LrcDocument.synced(this.lines, {this.offsetMs = 0})
    : plainLines = const [],
      isSynced = true;

  const LrcDocument.plain(this.plainLines)
    : lines = const [],
      isSynced = false,
      offsetMs = 0;

  /// Timed lines, sorted ascending. Empty for plain documents.
  final List<LrcLine> lines;

  /// Raw text lines. Empty for synced documents.
  final List<String> plainLines;

  final bool isSynced;

  /// True when at least one line carries word timings (Enhanced LRC/TTML).
  bool get isWordByWord => lines.any((line) => line.words.isNotEmpty);

  bool get isEmpty => isSynced ? lines.isEmpty : plainLines.isEmpty;

  /// The `[offset:±ms]` value, if the file carried one (already applied to
  /// [lines]; exposed for the editor UI later).
  final int offsetMs;
}

class LrcParser {
  /// `[mm:ss]`, `[mm:ss.x]`, `[mm:ss.xx]`, `[mm:ss.xxx]` — digits validated
  /// loosely (1–3 minute digits, 1–2 second digits) to tolerate odd files.
  static final RegExp _timestamp = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );

  /// `[offset:±123]` (case-insensitive key, optional sign).
  static final RegExp _offsetTag = RegExp(
    r'^\[offset:\s*([+-]?\d+)\s*\]$',
    caseSensitive: false,
  );

  /// Any other `[key:value]` tag on its own line — metadata, skipped.
  static final RegExp _metaTag = RegExp(r'^\[[a-zA-Z][a-zA-Z0-9_]*:.*\]$');

  /// Enhanced LRC word tag: `<mm:ss.xx>`. Same time grammar as [_timestamp].
  static final RegExp _wordTag = RegExp(
    r'<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>',
  );

  /// Parses [raw] LRC text into a document.
  ///
  /// Synced output is sorted by time (stable for equal timestamps). Untimed
  /// non-metadata, non-empty lines are kept as the plain fallback only when
  /// the file has no timestamped lines at all — mixed files follow the timed
  /// part, like every mainstream player.
  static LrcDocument parse(String raw) {
    var offsetMs = 0;
    final lines = <LrcLine>[];
    final plain = <String>[];

    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final offsetMatch = _offsetTag.firstMatch(line);
      if (offsetMatch != null) {
        offsetMs = int.tryParse(offsetMatch.group(1)!) ?? 0;
        continue;
      }

      final matches = _timestamp.allMatches(line).toList();
      if (matches.isEmpty) {
        // Metadata tags ([ti:…] etc.) are not lyric content.
        if (!_metaTag.hasMatch(line)) plain.add(line);
        continue;
      }

      final rawText = line.substring(matches.last.end).trim();
      if (rawText.isEmpty) continue;
      final (text, words) = _splitWords(rawText, offsetMs);
      if (text.isEmpty) continue;
      for (final m in matches) {
        lines.add(
          LrcLine(timeMs: _timeMs(m, offsetMs), text: text, words: words),
        );
      }
    }

    if (lines.isEmpty && plain.isNotEmpty) {
      return LrcDocument.plain(List.unmodifiable(plain));
    }
    lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return LrcDocument.synced(List.unmodifiable(lines), offsetMs: offsetMs);
  }

  /// `[mm:ss.fraction]` → milliseconds. Fraction digit count picks the unit:
  /// 1 digit = tenths, 2 = centis, 3 = millis.
  static int _timeMs(RegExpMatch m, int offsetMs) {
    final minutes = int.parse(m.group(1)!);
    final seconds = int.parse(m.group(2)!);
    final fraction = m.group(3);
    var ms = 0;
    if (fraction != null && fraction.isNotEmpty) {
      final value = int.parse(fraction);
      switch (fraction.length) {
        case 1:
          ms = value * 100;
        case 2:
          ms = value * 10;
        default:
          ms = value;
      }
    }
    return minutes * 60000 + seconds * 1000 + ms + offsetMs;
  }

  /// Splits `<mm:ss.xx>word` runs into [LyricWord]s and the display text
  /// without tags. A tag with no following text is ignored, which is common at
  /// the end of a line.
  static (String, List<LyricWord>) _splitWords(String raw, int offsetMs) {
    final matches = _wordTag.allMatches(raw).toList(growable: false);
    if (matches.isEmpty) return (raw, const []);

    final words = <LyricWord>[];
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final start = _timeMs(match, offsetMs);
      final nextStart = i + 1 < matches.length
          ? _timeMs(matches[i + 1], offsetMs)
          : start + 700;
      final textEnd = i + 1 < matches.length
          ? matches[i + 1].start
          : raw.length;
      final word = raw.substring(match.end, textEnd).trim();
      if (word.isEmpty) continue;
      words.add(
        LyricWord(
          timeMs: start,
          endMs: nextStart > start ? nextStart : start + 700,
          text: word,
        ),
      );
    }

    final text = raw
        .replaceAll(_wordTag, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return (text, List.unmodifiable(words));
  }

  /// Index of the last line whose timestamp is <= [positionMs], or -1 when
  /// before the first line (binary search — lyrics pages carry hundreds of
  /// lines and this runs at 4 Hz).
  static int activeIndexFor(List<LrcLine> lines, int positionMs) {
    var lo = 0;
    var hi = lines.length - 1;
    var result = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].timeMs <= positionMs) {
        result = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return result;
  }
}
