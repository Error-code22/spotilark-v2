// TTML is the format Unison/BetterLyrics use for syllable timing. We convert
// it to Enhanced LRC so the existing parser, renderer and SQLite cache stay
// the single path.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/lyrics/ttml_parser.dart';

void main() {
  group('TtmlParser', () {
    test('paragraphs and spans become timed lines with words', () {
      const xml = '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <body dur="3:21.570">
    <div begin="27.395" end="48.621">
      <p begin="27.395" end="28.960" ttm:agent="v1">
        <span begin="27.395" end="27.549">I</span>
        <span begin="27.549" end="27.740">been</span>
        <span begin="27.740" end="28.077">tryna</span>
        <span begin="28.077" end="28.960">call</span>
      </p>
      <p begin="30.189" end="32.529">
        <span begin="30.189" end="30.396">I've</span>
        <span begin="30.396" end="32.529">enough</span>
      </p>
    </div>
  </body>
</tt>''';

      final doc = TtmlParser.parse(xml);

      expect(doc, isNotNull);
      expect(doc!.isSynced, isTrue);
      expect(doc.isWordByWord, isTrue);
      expect(doc.lines, hasLength(2));

      final first = doc.lines.first;
      expect(first.timeMs, 27400);
      expect(first.text, 'I been tryna call');
      expect(first.words.map((w) => w.text), ['I', 'been', 'tryna', 'call']);
      expect(first.words.map((w) => w.timeMs), [27400, 27550, 27740, 28080]);

      expect(doc.lines[1].timeMs, 30190);
      expect(doc.lines[1].text, "I've enough");
    });

    test('accepts plain seconds, mm:ss and hh:mm:ss', () {
      const xml = '''
<tt><body>
  <p begin="0:00:27.395"><span begin="0:00:27.395">a</span></p>
  <p begin="1:00.964"><span begin="1:00.964">b</span></p>
  <p begin="5.5"><span begin="5.5">c</span></p>
</body></tt>''';

      final doc = TtmlParser.parse(xml);

      expect(doc!.lines.map((l) => l.timeMs), [5500, 27400, 60960]);
    });

    test('a paragraph without spans stays line-synced', () {
      final doc = TtmlParser.parse(
        '<tt><body><p begin="1.0">Just a line</p></body></tt>',
      );

      expect(doc!.lines.single.timeMs, 1000);
      expect(doc.lines.single.text, 'Just a line');
      expect(doc.isWordByWord, isFalse);
    });

    test('nested background-vocal spans keep their own timings', () {
      const xml = '''
<tt><body><p begin="2:21.445">
  <span begin="2:21.445">I</span>
  <span ttm:role="x-bg">
    <span begin="2:21.720">(back</span>
    <span begin="2:22.154">vocal)</span>
  </span>
</p></body></tt>''';

      final doc = TtmlParser.parse(xml);

      expect(doc!.lines.single.text, 'I (back vocal)');
      expect(doc.lines.single.words.map((w) => w.timeMs), [
        141450,
        141720,
        142150,
      ]);
    });

    test('decodes entities and collapses whitespace', () {
      final doc = TtmlParser.parse(
        '<tt><body><p begin="1.0">'
        '<span begin="1.0">Rock &amp; roll</span> '
        "<span begin=\"1.5\">don&#39;t</span>"
        '</p></body></tt>',
      );

      expect(doc!.lines.single.text, "Rock & roll don't");
      expect(doc.lines.single.words, hasLength(4));
    });

    test('no timed paragraphs → null', () {
      expect(TtmlParser.parse('<tt><body></body></tt>'), isNull);
      expect(TtmlParser.toEnhancedLrc('not xml at all'), isNull);
    });
  });
}
