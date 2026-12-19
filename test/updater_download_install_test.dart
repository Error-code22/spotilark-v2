import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/features/updater/data/release_downloader.dart';
import 'package:spotilark/features/updater/data/update_installer.dart';
import 'package:spotilark/features/updater/data/update_models.dart';

AppRelease _sampleRelease() => AppRelease(
  tagName: 'v1.2.0+3',
  version: const ReleaseVersion(major: 1, minor: 2, patch: 0, build: 3),
  title: 'Spotilark 1.2.0',
  notes: '',
  releasePageUrl: 'https://github.com/Error-code22/spotilark-v2/releases',
  assets: const [],
);

ReleaseAsset _asset(
  String name, {
  String? sha256,
  int size = 0,
  String browserUrl = 'https://github.test/public/app.bin',
  String apiUrl = 'https://api.github.test/assets/1',
}) => ReleaseAsset(
  name: name,
  browserDownloadUrl: browserUrl,
  apiUrl: apiUrl,
  size: size,
  sha256: sha256,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReleaseDownloader', () {
    late Directory dir;
    const payload = 'spotilark-update-bytes';

    setUp(() {
      dir = Directory.systemTemp.createTempSync('spotilark_updater_dl_');
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('downloads to disk, reports progress and verifies the digest', () async {
      final bytes = List<int>.generate(600 * 1024, (i) => i % 251);
      final digest = sha256.convert(bytes).toString();
      final mock = MockClient((_) async => http.Response.bytes(bytes, 200));
      final progress = <(int, int?)>[];

      final result = await ReleaseDownloader(client: mock).download(
        release: _sampleRelease(),
        asset: _asset(
          'Spotilark-1.2.0-setup.exe',
          sha256: digest,
          size: bytes.length,
        ),
        targetDir: dir,
        onProgress: (received, total) => progress.add((received, total)),
      );

      expect(result.filePath, p.join(dir.path, 'Spotilark-1.2.0-setup.exe'));
      expect(File(result.filePath).readAsBytesSync(), bytes);
      expect(result.bytes, bytes.length);
      expect(result.sha256, digest);
      expect(progress, isNotEmpty);
      expect(progress.last, (bytes.length, bytes.length));
      expect(dir.listSync().whereType<File>().single.path, result.filePath);
    });

    test('uses browser URL without token and API URL with bearer token', () async {
      final seen = <http.BaseRequest>[];
      final mock = MockClient((request) async {
        seen.add(request);
        return http.Response(payload, 200);
      });
      final asset = _asset('app.bin');

      await ReleaseDownloader(client: mock).download(
        release: _sampleRelease(),
        asset: asset,
        targetDir: dir,
      );
      await ReleaseDownloader(client: mock, token: 'tok').download(
        release: _sampleRelease(),
        asset: asset,
        targetDir: dir,
      );

      expect(seen[0].url.toString(), asset.browserDownloadUrl);
      expect(seen[0].headers['Authorization'], isNull);
      expect(seen[1].url.toString(), asset.apiUrl);
      expect(seen[1].headers['Authorization'], 'Bearer tok');
      expect(seen[1].headers['Accept'], 'application/octet-stream');
    });

    test('rejects a checksum mismatch and removes the partial file', () async {
      final mock = MockClient((_) async => http.Response(payload, 200));
      await expectLater(
        ReleaseDownloader(client: mock).download(
          release: _sampleRelease(),
          asset: _asset('app.apk', sha256: '0' * 64, size: payload.length),
          targetDir: dir,
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('SHA-256'),
          ),
        ),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('rejects an incomplete download and removes the partial file', () async {
      final mock = MockClient((_) async => http.Response(payload, 200));
      await expectLater(
        ReleaseDownloader(client: mock).download(
          release: _sampleRelease(),
          asset: _asset('app.apk', size: payload.length + 10),
          targetDir: dir,
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('incomplete'),
          ),
        ),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('reports HTTP errors without leaving files behind', () async {
      final mock = MockClient((_) async => http.Response('nope', 500));
      await expectLater(
        ReleaseDownloader(client: mock).download(
          release: _sampleRelease(),
          asset: _asset('app.apk'),
          targetDir: dir,
        ),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            contains('HTTP 500'),
          ),
        ),
      );
      expect(dir.listSync(), isEmpty);
    });
  });

  group('UpdateInstaller', () {
    final release = _sampleRelease();
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('spotilark_updater_install_');
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('Windows launches the installer then exits the app', () async {
      final file = File(p.join(dir.path, 'Spotilark-setup.exe'))
        ..writeAsStringSync('stub');
      String? launched;
      int? exitCode;
      final installer = UpdateInstaller(
        platform: UpdatePlatform.windows,
        launchWindowsInstaller: (path) async => launched = path,
        exitApp: (code) async => exitCode = code,
        exitDelay: Duration.zero,
      );

      final result = await installer.install(
        filePath: file.path,
        release: release,
      );

      expect(result.status, UpdateInstallStatus.started);
      expect(launched, file.path);
      expect(exitCode, 0);
    });

    test('Windows fails cleanly when the installer file is missing', () async {
      var launched = false;
      final installer = UpdateInstaller(
        platform: UpdatePlatform.windows,
        launchWindowsInstaller: (_) async => launched = true,
        exitApp: (_) async {},
        exitDelay: Duration.zero,
      );
      final result = await installer.install(
        filePath: p.join(dir.path, 'missing.exe'),
        release: release,
      );
      expect(result.status, UpdateInstallStatus.failed);
      expect(result.message, contains('missing'));
      expect(launched, isFalse);
    });

    test('Android opens the package installer channel and maps replies', () async {
      const channel = MethodChannel('spotilark/updater');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      Object? reply = 'started';
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (reply is Exception) throw reply;
        return reply;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final installer = UpdateInstaller(
        platform: UpdatePlatform.android,
        channel: channel,
      );
      final apk = File(p.join(dir.path, 'app.apk'))..writeAsStringSync('apk');

      final started = await installer.install(
        filePath: apk.path,
        release: release,
      );
      expect(started.status, UpdateInstallStatus.started);
      expect(calls.single.method, 'installApk');
      expect((calls.single.arguments as Map)['path'], apk.path);

      reply = 'permission';
      final permission = await installer.install(
        filePath: apk.path,
        release: release,
      );
      expect(permission.status, UpdateInstallStatus.permissionRequired);
      expect(permission.message, contains('Settings'));

      reply = PlatformException(code: 'updater_error', message: 'boom');
      final failed = await installer.install(
        filePath: apk.path,
        release: release,
      );
      expect(failed.status, UpdateInstallStatus.failed);
      expect(failed.message, 'boom');

      reply = 'unexpected';
      final unknown = await installer.install(
        filePath: apk.path,
        release: release,
      );
      expect(unknown.status, UpdateInstallStatus.failed);
    });

    test('unsupported platforms refuse automatic install', () async {
      final installer = UpdateInstaller(platform: UpdatePlatform.unsupported);
      final result = await installer.install(
        filePath: p.join(dir.path, 'app.apk'),
        release: release,
      );
      expect(result.status, UpdateInstallStatus.unsupported);
      expect(result.message, contains('Windows and Android'));
    });
  });
}
