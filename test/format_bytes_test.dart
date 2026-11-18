import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/core/utils/format.dart';

void main() {
  group('formatBytes', () {
    test('keeps small values in bytes', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(-5), '0 B');
      expect(formatBytes(940), '940 B');
    });

    test('uses binary units with one decimal under ten', () {
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(3 * 1024 * 1024 + 400 * 1024), '3.4 MB');
    });

    test('drops the decimal once the value is ten or more', () {
      expect(formatBytes(12 * 1024 * 1024), '12 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
    });
  });
}
