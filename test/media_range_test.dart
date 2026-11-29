/// Tests for Range header parsing per §5.4 of M12.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/data/media_stream_handler.dart';

void main() {
  group('parseRangeHeader', () {
    // Helper to test a valid range
    void testValid(
      String header,
      int size,
      int expectedStart,
      int expectedEndExclusive,
    ) {
      test('valid: $header on size=$size', () {
        final result = parseRangeHeader(header, size);
        expect(result, isNotNull);
        expect(result!.start, equals(expectedStart));
        expect(result.endExclusive, equals(expectedEndExclusive));
      });
    }

    // Helper to test a 416 (unsatisfiable/malformed)
    void test416(String header, int size) {
      test('416: $header on size=$size', () {
        expect(
          () => parseRangeHeader(header, size),
          throwsA(isA<RangeNotSatisfiable>()),
        );
      });
    }

    // §5.4 table rows
    testValid('bytes=0-', 1000, 0, 1000);
    testValid('bytes=100-199', 1000, 100, 200);
    testValid('bytes=-500', 1000, 500, 1000);
    testValid('bytes=0-0', 1000, 0, 1);
    testValid('bytes=990-', 1000, 990, 1000); // <size-10>-
    testValid('bytes=0-999999999', 1000, 0, 1000); // clamped to EOF
    testValid(
      'bytes=-999999999',
      1000,
      0,
      1000,
    ); // suffix larger than file = whole file

    // Error cases from §5.4
    test416('bytes=999999999-', 1000); // start beyond EOF
    test416('bytes=5-2', 1000); // start > end
    test416('items=0-5', 1000); // wrong unit
    test416('bytes=abc', 1000); // non-numeric
    test416('bytes=0-1,4-5', 1000); // multi-range

    // Any range on 0-byte file → 416
    test416('bytes=0-', 0);
    test416('bytes=-500', 0);
    test416('bytes=0-0', 0);

    // Additional edge cases
    test('null header returns null (caller answers 200)', () {
      expect(parseRangeHeader(null, 1000), isNull);
    });

    test('empty header returns null', () {
      expect(parseRangeHeader('', 1000), isNull);
    });

    test('whitespace-only header returns null', () {
      expect(parseRangeHeader('   ', 1000), isNull);
    });

    test('case-insensitive BYTES=0-1 treated like bytes', () {
      final result = parseRangeHeader('BYTES=0-1', 1000);
      expect(result, isNotNull);
      expect(result!.start, equals(0));
      expect(result.endExclusive, equals(2));
    });

    test('whitespace around header is trimmed', () {
      final result = parseRangeHeader('  bytes=100-199  ', 1000);
      expect(result, isNotNull);
      expect(result!.start, equals(100));
      expect(result.endExclusive, equals(200));
    });

    test('bytes=0- on 1-byte file', () {
      final result = parseRangeHeader('bytes=0-', 1);
      expect(result, isNotNull);
      expect(result!.start, equals(0));
      expect(result.endExclusive, equals(1));
    });

    test('bytes=0-0 on 1-byte file (single byte)', () {
      final result = parseRangeHeader('bytes=0-0', 1);
      expect(result, isNotNull);
      expect(result!.start, equals(0));
      expect(result.endExclusive, equals(1));
    });

    test('bytes=-1 on 1-byte file (suffix 1)', () {
      final result = parseRangeHeader('bytes=-1', 1);
      expect(result, isNotNull);
      expect(result!.start, equals(0));
      expect(result.endExclusive, equals(1));
    });

    test('bytes=1- on 1-byte file (start at EOF → 416)', () {
      expect(
        () => parseRangeHeader('bytes=1-', 1),
        throwsA(isA<RangeNotSatisfiable>()),
      );
    });

    test('bytes=-2 on 1-byte file (suffix larger than file → whole file)', () {
      final result = parseRangeHeader('bytes=-2', 1);
      expect(result, isNotNull);
      expect(result!.start, equals(0));
      expect(result.endExclusive, equals(1));
    });
  });
}
