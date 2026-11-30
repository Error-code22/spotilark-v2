/// Tests for resolveHelperScript.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/features/connect/data/helper_locator.dart';

void main() {
  group('resolveHelperScript', () {
    late Directory tempDir;
    late String originalExe;
    late String originalCwd;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('spotilark_helper_test_');
      originalExe = Platform.resolvedExecutable;
      originalCwd = Directory.current.path;
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    test('exe-dir hit', () async {
      // Create a fake executable directory structure
      final exeDir = p.join(tempDir.path, 'bin');
      await Directory(exeDir).create(recursive: true);
      final exePath = p.join(exeDir, 'spotilark');
      await File(exePath).create();

      // Create tools/shazamio_helper.py next to the executable
      final toolsDir = p.join(exeDir, 'tools');
      await Directory(toolsDir).create();
      final helperPath = p.join(toolsDir, 'shazamio_helper.py');
      await File(helperPath).writeAsString('# helper script');

      // The function uses Platform.resolvedExecutable which we can't easily mock.
      // Instead, we test the logic by calling with explicit paths.
      final result = resolveHelperScript(
        executablePath: exePath,
        workingDirectory: tempDir.path,
      );

      expect(result, equals(helperPath));
    });

    test('parent-walk hit (up to 4 parents)', () async {
      // Create a deep directory structure: /a/b/c/d/e (working dir)
      // Helper is at /a/tools/shazamio_helper.py (4 levels up from e)
      final base = p.join(tempDir.path, 'a');
      final toolsDir = p.join(base, 'tools');
      await Directory(toolsDir).create(recursive: true);
      final helperPath = p.join(toolsDir, 'shazamio_helper.py');
      await File(helperPath).writeAsString('# helper script');

      // Working directory is /a/b/c/d/e
      final wd = p.join(base, 'b', 'c', 'd', 'e');
      await Directory(wd).create(recursive: true);

      final exePath = p.join(wd, 'spotilark');
      await File(exePath).create();

      final result = resolveHelperScript(
        executablePath: exePath,
        workingDirectory: wd,
      );

      expect(result, equals(helperPath));
    });

    test('parent-walk stops at 4 parents', () async {
      // Create helper at /a/tools/... (5 levels up from working dir)
      final base = p.join(tempDir.path, 'a');
      final toolsDir = p.join(base, 'tools');
      await Directory(toolsDir).create(recursive: true);
      final helperPath = p.join(toolsDir, 'shazamio_helper.py');
      await File(helperPath).writeAsString('# helper script');

      // Working directory is /a/b/c/d/e/f (5 levels down)
      final wd = p.join(base, 'b', 'c', 'd', 'e', 'f');
      await Directory(wd).create(recursive: true);

      final exePath = p.join(wd, 'spotilark');
      await File(exePath).create();

      final result = resolveHelperScript(
        executablePath: exePath,
        workingDirectory: wd,
      );

      // Should not find it (only walks 4 parents)
      expect(result, isNull);
    });

    test('cwd hit', () async {
      // Helper in cwd/tools/
      final toolsDir = p.join(tempDir.path, 'tools');
      await Directory(toolsDir).create();
      final helperPath = p.join(toolsDir, 'shazamio_helper.py');
      await File(helperPath).writeAsString('# helper script');

      final exePath = p.join(tempDir.path, 'bin', 'spotilark');
      await Directory(p.dirname(exePath)).create(recursive: true);
      await File(exePath).create();

      final result = resolveHelperScript(
        executablePath: exePath,
        workingDirectory: tempDir.path,
      );

      expect(result, equals(helperPath));
    });

    test('missing → null', () async {
      final exePath = p.join(tempDir.path, 'bin', 'spotilark');
      await Directory(p.dirname(exePath)).create(recursive: true);
      await File(exePath).create();

      final result = resolveHelperScript(
        executablePath: exePath,
        workingDirectory: tempDir.path,
      );

      expect(result, isNull);
    });
  });
}
