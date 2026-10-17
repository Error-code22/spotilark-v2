// M5 test — LRC parsing: timestamp variants, multi-timestamp lines, offset,
// metadata handling, sort order, plain fallback, and the active-line binary
// search that drives the synced scroll.
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/lyrics/lrc_parser.dart';

void main() {
  group('LrcParser.parse — synced timestamps', () {
    test('parses [mm:ss] (no fraction)', () {
      final doc = LrcParser.parse('[00:12]hello');
      expect(doc.isSynced, isTrue);
      expect(doc.lines.single.timeMs, 12000);
      expect(doc.lines.single.text, 'hello');
    });

    test('parses [mm:ss.x] tenths', () {
      expect(LrcParser.parse('[00:01.5]a').lines.single.timeMs, 1500);
    });

    test('parses [mm:ss.xx] centis', () {
      expect(LrcParser.parse('[00:01.25]a').lines.single.timeMs, 1250);
    });

    test('parses [mm:ss.xxx] millis', () {
      expect(LrcParser.parse('[00:01.250]a').lines.single.timeMs, 1250);
    });

    test('parses mm:ss over 59 seconds and multi-minute stamps', () {
      expect(LrcParser.parse('[01:05]a').lines.single.timeMs, 65000);
      expect(LrcParser.parse('[02:00.500]b').lines.single.timeMs, 120500);
    });

    test('one line with multiple timestamps expands to one line each',
        () {
      final doc = LrcParser.parse('[00:10][01:20]chorus');
      expect(doc.lines, hasLength(2));
      expect(doc.lines[0].timeMs, 10000);
      expect(doc.lines[1].timeMs, 80000);
      expect(doc.lines.every((l) => l.text == 'chorus'), isTrue);
    });

    test('lines are sorted by time regardless of file order', () {
      final doc = LrcParser.parse('[00:30]third\n[00:10]first\n[00:20]second');
      expect(doc.lines.map((l) => l.text), ['first', 'second', 'third']);
    });

    test('offset applies to every line (positive shifts later)', () {
      final doc = LrcParser.parse('[offset:+500]\n[00:10]a\n[00:20]b');
      expect(doc.lines[0].timeMs, 10500);
      expect(doc.lines[1].timeMs, 20500);
      expect(doc.offsetMs, 500);
    });

    test('negative offset shifts earlier', () {
      final doc = LrcParser.parse('[offset:-300]\n[00:10]a');
      expect(doc.lines[0].timeMs, 9700);
    });

    test('metadata tags are skipped, not rendered as lyric text', () {
      final doc = LrcParser.parse(
          '[ti:Song]\n[ar:Artist]\n[al:Album]\n[by:tool]\n[00:10]real');
      expect(doc.lines.single.text, 'real');
      expect(
          doc.lines.any((l) =>
              l.text.contains('ti:') ||
              l.text.contains('ar:') ||
              l.text.contains('al:')),
          isFalse);
    });

    test('blank lines and whitespace-only lines are ignored', () {
      final doc = LrcParser.parse('[00:10]a\n\n   \n[00:20]b');
      expect(doc.lines, hasLength(2));
    });

    test('timestamped line with empty text is dropped', () {
      final doc = LrcParser.parse('[00:10]\n[00:20]b');
      expect(doc.lines.single.text, 'b');
    });
  });

  group('LrcParser.parse — plain fallback', () {
    test('no timestamps at all → plain document', () {
      final doc = LrcParser.parse('just some\ntext lines\nhere');
      expect(doc.isSynced, isFalse);
      expect(doc.plainLines, ['just some', 'text lines', 'here']);
      expect(doc.isEmpty, isFalse);
    });

    test('metadata-only file with no timestamps → empty plain doc', () {
      final doc = LrcParser.parse('[ti:Song]\n[ar:Artist]');
      expect(doc.plainLines, isEmpty);
      expect(doc.isEmpty, isTrue);
    });

    test('empty string → empty (synced, no lines)', () {
      final doc = LrcParser.parse('');
      expect(doc.isEmpty, isTrue);
    });
  });

  group('LrcParser.activeIndexFor', () {
    final lines = [
      LrcLine(timeMs: 10000, text: 'a'),
      LrcLine(timeMs: 20000, text: 'b'),
      LrcLine(timeMs: 30000, text: 'c'),
    ];

    test('before the first line → -1', () {
      expect(LrcParser.activeIndexFor(lines, 0), -1);
      expect(LrcParser.activeIndexFor(lines, 9999), -1);
    });

    test('exactly on a line → that line', () {
      expect(LrcParser.activeIndexFor(lines, 20000), 1);
    });

    test('between lines → the earlier (last passed) line', () {
      expect(LrcParser.activeIndexFor(lines, 25000), 1);
    });

    test('after the last line → last index', () {
      expect(LrcParser.activeIndexFor(lines, 999999), 2);
    });

    test('empty list → -1', () {
      expect(LrcParser.activeIndexFor(const [], 1000), -1);
    });
  });
}
