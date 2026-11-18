import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:spotilark/features/streaming/yt_dlp_binary.dart';

void main() {
  late Directory temp;
  late Directory appData;
  late Directory appDir;
  late Directory pathDir;

  Directory touch(Directory parent, String name) {
    final file = File(p.join(parent.path, name));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('stub');
    return parent;
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('yt_dlp_binary_test');
    appData = Directory(p.join(temp.path, 'appdata'))..createSync();
    appDir = Directory(p.join(temp.path, 'program'))..createSync();
    pathDir = Directory(p.join(temp.path, 'path'))..createSync();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  YtDlpBinaryLocator locator({
    Map<String, String> environment = const {},
    String operatingSystem = 'windows',
  }) {
    return YtDlpBinaryLocator(
      appDataDirectory: appData.path,
      applicationDirectory: appDir.path,
      environment: environment,
      operatingSystem: operatingSystem,
    );
  }

  test('returns null when nothing is installed anywhere', () {
    expect(locator().locate(), isNull);
  });

  test('managed download beats a bundled copy and PATH', () {
    touch(Directory(p.join(appData.path, 'tools')), 'yt-dlp.exe');
    touch(Directory(p.join(appDir.path, 'tools')), 'yt-dlp.exe');
    touch(pathDir, 'yt-dlp.exe');

    final found = locator(environment: {'Path': pathDir.path}).locate();

    expect(found, isNotNull);
    expect(found!.source, YtDlpSource.managed);
    expect(found.path, p.join(appData.path, 'tools', 'yt-dlp.exe'));
  });

  test('bundled copy beats PATH', () {
    touch(Directory(p.join(appDir.path, 'tools')), 'yt-dlp.exe');
    touch(pathDir, 'yt-dlp.exe');

    final found = locator(environment: {'Path': pathDir.path}).locate();

    expect(found!.source, YtDlpSource.application);
  });

  test('environment variable wins over the managed download', () {
    final custom = Directory(p.join(temp.path, 'custom'))..createSync();
    touch(custom, 'yt-dlp.exe');
    touch(Directory(p.join(appData.path, 'tools')), 'yt-dlp.exe');

    final found = locator(
      environment: {'SPOTILARK_YTDLP': p.join(custom.path, 'yt-dlp.exe')},
    ).locate();

    expect(found!.source, YtDlpSource.environment);
    expect(found.path, p.join(custom.path, 'yt-dlp.exe'));
  });

  test('explicit override wins over everything', () {
    final custom = Directory(p.join(temp.path, 'custom'))..createSync();
    touch(custom, 'yt-dlp.exe');
    touch(Directory(p.join(appData.path, 'tools')), 'yt-dlp.exe');

    final found = locator(
      environment: {
        'SPOTILARK_YTDLP': p.join(appData.path, 'tools', 'yt-dlp.exe'),
      },
    ).locate(overridePath: p.join(custom.path, 'yt-dlp.exe'));

    expect(found!.source, YtDlpSource.override);
  });

  test('a stale override falls through to the next candidate', () {
    touch(Directory(p.join(appData.path, 'tools')), 'yt-dlp.exe');

    final found = locator().locate(
      overridePath: p.join(temp.path, 'gone', 'yt-dlp.exe'),
    );

    expect(found!.source, YtDlpSource.managed);
  });

  test('quoted override paths are unwrapped', () {
    final custom = Directory(p.join(temp.path, 'custom'))..createSync();
    touch(custom, 'yt-dlp.exe');

    final found = locator().locate(
      overridePath: '"${p.join(custom.path, 'yt-dlp.exe')}"',
    );

    expect(found!.source, YtDlpSource.override);
  });

  test('PATH lookup is case-insensitive and skips empty segments', () {
    touch(pathDir, 'yt-dlp.exe');

    final found = locator(environment: {'PATH': ';${pathDir.path};'}).locate();

    expect(found!.source, YtDlpSource.systemPath);
  });

  test('unix looks for the bare binary name', () {
    touch(Directory(p.join(appData.path, 'tools')), 'yt-dlp');

    final found = locator(operatingSystem: 'linux').locate();

    expect(found!.source, YtDlpSource.managed);
    expect(found.path, endsWith('yt-dlp'));
  });

  test('a directory with the binary name is not accepted', () {
    Directory(p.join(appData.path, 'tools')).createSync(recursive: true);
    Directory(p.join(appData.path, 'tools', 'yt-dlp.exe')).createSync();

    expect(locator().locate(), isNull);
  });

  group('probeYtDlpVersion', () {
    test('returns the first line of --version', () async {
      final version = await probeYtDlpVersion(
        'yt-dlp',
        runner: (_, args) async {
          expect(args, const ['--version']);
          return ProcessResult(1, 0, '2026.11.18\n', '');
        },
      );

      expect(version, '2026.11.18');
    });

    test('returns null on a non-zero exit', () async {
      final version = await probeYtDlpVersion(
        'yt-dlp',
        runner: (_, _) async => ProcessResult(1, 2, '', 'boom'),
      );

      expect(version, isNull);
    });

    test('returns null when the process cannot start', () async {
      final version = await probeYtDlpVersion(
        'yt-dlp',
        runner: (_, _) async => throw const ProcessException('yt-dlp', []),
      );

      expect(version, isNull);
    });
  });
}
