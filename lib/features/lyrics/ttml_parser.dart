/// TTML → Enhanced LRC.
///
/// Unison (and the BetterLyrics TTML endpoint) return timed XML with
/// syllable-level `<span begin="27.395">` tags. The rest of the app already
/// speaks LRC, so this converts instead of adding a second runtime model:
/// one parser, one renderer, and the stored SQLite text stays re-readable.
library;

import 'lrc_parser.dart';

class TtmlParser {
  static final RegExp _pTag = RegExp(
    r'<p\b([^>]*)>(.*?)</p>',
    dotAll: true,
    caseSensitive: false,
  );

  static final RegExp _token = RegExp(
    r'<span\b([^>]*)>|</span>|<br\s*/?>|([^<]+)',
    caseSensitive: false,
  );

  static final RegExp _attr = RegExp(
    r'''([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
  );

  /// Convenience for callers that only need the document.
  static LrcDocument? parse(String xml) {
    final lrc = toEnhancedLrc(xml);
    if (lrc == null) return null;
    final doc = LrcParser.parse(lrc);
    return doc.isEmpty ? null : doc;
  }

  /// Converts the first timed `<p>` block set into Enhanced LRC text, or null
  /// when the document has no parseable lines.
  static String? toEnhancedLrc(String xml) {
    final out = <String>[];

    for (final p in _pTag.allMatches(xml)) {
      final attrs = p.group(1) ?? '';
      final inner = p.group(2) ?? '';
      var lineMs = _timeMs(_attrValue(attrs, 'begin'));
      int? currentMs = lineMs;
      final words = <(int, String)>[];

      // A paragraph with no spans is line-synced, even though its text would
      // tokenise like a single word.
      if (!RegExp(r'<span\b', caseSensitive: false).hasMatch(inner)) {
        final text = _cleanText(inner);
        if (text.isEmpty) continue;
        out.add('[${_stamp(lineMs ?? 0)}]$text');
        continue;
      }

      for (final token in _token.allMatches(inner)) {
        final open = token.group(1);
        if (open != null) {
          final begin = _timeMs(_attrValue(open, 'begin'));
          if (begin != null) currentMs = begin;
          lineMs ??= currentMs;
          continue;
        }

        final text = token.group(2);
        if (text == null) continue; // closing tag or <br/>
        for (final piece in text.split(RegExp(r'\s+'))) {
          final clean = _cleanText(piece);
          if (clean.isEmpty) continue;
          words.add((currentMs ?? lineMs ?? 0, clean));
        }
      }

      // No span timings: keep the whole paragraph as one line.
      if (words.isEmpty) {
        final text = _cleanText(inner);
        if (text.isEmpty) continue;
        final start = lineMs ?? 0;
        out.add('[${_stamp(start)}]$text');
        continue;
      }

      final start = lineMs ?? words.first.$1;
      final buffer = StringBuffer('[${_stamp(start)}]');
      for (final (ms, word) in words) {
        buffer.write('<${_stamp(ms)}>$word ');
      }
      out.add(buffer.toString().trimRight());
    }

    return out.isEmpty ? null : out.join('\n');
  }

  static String? _attrValue(String attrs, String name) {
    for (final match in _attr.allMatches(attrs)) {
      if (match.group(1)!.toLowerCase() == name.toLowerCase()) {
        return match.group(2) ?? match.group(3);
      }
    }
    return null;
  }

  /// Accepts `27.395`, `0:27.395`, `00:27.395` and `0:00:27.395`.
  static int? _timeMs(String? raw) {
    if (raw == null) return null;
    final value = raw.trim();
    if (value.isEmpty) return null;

    final parts = value.split(':');
    double? seconds;
    if (parts.length == 1) {
      seconds = double.tryParse(parts.first);
    } else if (parts.length == 2) {
      final minutes = double.tryParse(parts[0]);
      final rest = double.tryParse(parts[1]);
      if (minutes != null && rest != null) seconds = minutes * 60 + rest;
    } else if (parts.length == 3) {
      final hours = double.tryParse(parts[0]);
      final minutes = double.tryParse(parts[1]);
      final rest = double.tryParse(parts[2]);
      if (hours != null && minutes != null && rest != null) {
        seconds = hours * 3600 + minutes * 60 + rest;
      }
    }

    if (seconds == null || seconds < 0) return null;
    return (seconds * 1000).round();
  }

  static String _stamp(int ms) {
    final totalCs = (ms / 10).round();
    final minutes = totalCs ~/ 6000;
    final seconds = (totalCs % 6000) ~/ 100;
    final centis = totalCs % 100;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${centis.toString().padLeft(2, '0')}';
  }

  static String _cleanText(String raw) {
    final withoutTags = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    return _decodeEntities(withoutTags).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _decodeEntities(String text) {
    return text.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (
      match,
    ) {
      final entity = match.group(1)!;
      if (entity.startsWith('#x') || entity.startsWith('#X')) {
        final code = int.tryParse(entity.substring(2), radix: 16);
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      if (entity.startsWith('#')) {
        final code = int.tryParse(entity.substring(1));
        return code == null ? match.group(0)! : String.fromCharCode(code);
      }
      return switch (entity) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        'nbsp' => ' ',
        _ => match.group(0)!,
      };
    });
  }
}
