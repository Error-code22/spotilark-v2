import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:spotilark/features/downloads/data/download_engine.dart';
import 'package:spotilark/features/streaming/js_runtime.dart';
import 'package:spotilark/features/streaming/quickjs_downloader.dart';

void main() {
  group('JsRuntime', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('js_runtime_test');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('prefers QuickJS in the tools folder', () async {
      final qjs = File(
        p.join(temp.path, Platform.isWindows ? 'qjs.exe' : 'qjs'),
      );
      await qjs.writeAsBytes([0]);

      final runtime = JsRuntime(toolsDirectory: temp.path, environment: {});
      expect(runtime.args(), ['--js-runtimes', 'quickjs:${qjs.path}']);
    });

    test('returns empty when no runtime is available', () {
      final runtime = JsRuntime(toolsDirectory: temp.path, environment: {});
      expect(runtime.args(), isEmpty);
    });

    test('falls back to node on PATH', () async {
      final bin = Directory(p.join(temp.path, 'bin'))..createSync();
      final node = File(
        p.join(bin.path, Platform.isWindows ? 'node.exe' : 'node'),
      )..writeAsBytesSync([0]);

      final runtime = JsRuntime(
        toolsDirectory: p.join(temp.path, 'tools'),
        environment: {'PATH': bin.path},
      );
      expect(runtime.args(), ['--js-runtimes', 'node:${node.path}']);
    });

    test('SPOTILARK_QJS overrides the tools folder', () async {
      final qjs = File(
        p.join(temp.path, 'custom-qjs${Platform.isWindows ? '.exe' : ''}'),
      )..writeAsBytesSync([0]);

      final runtime = JsRuntime(
        toolsDirectory: temp.path,
        environment: {JsRuntime.overrideKey: qjs.path},
      );
      expect(runtime.args(), ['--js-runtimes', 'quickjs:${qjs.path}']);
    });
  });

  group('QuickJsDownloader', () {
    late http.Client client;

    setUp(() => client = http.Client());
    tearDown(() => client.close());

    test('maps supported platforms to the pinned assets', () {
      const cases = {
        ('windows', 'x64'): ('qjs-windows-x86_64.exe', 'qjs.exe'),
        ('linux', 'x64'): ('qjs-linux-x86_64', 'qjs'),
        ('linux', 'arm64'): ('qjs-linux-aarch64', 'qjs'),
        ('macos', 'x64'): ('qjs-darwin-x86_64', 'qjs'),
        ('macos', 'arm64'): ('qjs-darwin-arm64', 'qjs'),
      };

      for (final entry in cases.entries) {
        final downloader = QuickJsDownloader(
          client: client,
          operatingSystem: entry.key.$1,
          architecture: entry.key.$2,
        );
        expect(downloader.assetName, entry.value.$1);
        expect(downloader.executableName, entry.value.$2);
      }
    });

    test('refuses a platform with no build', () async {
      final downloader = QuickJsDownloader(
        client: client,
        operatingSystem: 'linux',
        architecture: 'riscv64',
      );
      expect(downloader.assetName, isNull);
      await expectLater(
        downloader.downloadTo(Directory.systemTemp.path),
        throwsA(isA<QuickJsDownloadException>()),
      );
    });
  });

  test('buildDownloadArguments inserts JS-runtime args before -f', () {
    final args = buildDownloadArguments(
      videoId: 'abc123',
      outputTemplate: r'C:\downloads\abc123.%(ext)s',
      jsArgs: ['--js-runtimes', r'quickjs:C:\tools\qjs.exe'],
    );

    expect(
      args,
      containsAllInOrder([
        '--js-runtimes',
        r'quickjs:C:\tools\qjs.exe',
        '-f',
      ]),
    );
  });
}
