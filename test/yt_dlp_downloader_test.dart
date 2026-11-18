import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:spotilark/features/streaming/yt_dlp_downloader.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('yt_dlp_downloader_test');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  final binaryBytes = utf8.encode('pretend-this-is-the-yt-dlp-binary');
  final digest = sha256.convert(binaryBytes).toString();

  http.Client clientFor({String? sums, List<int>? bytes, int status = 200}) {
    return MockClient((request) async {
      final asset = request.url.pathSegments.last;
      if (asset == 'SHA2-256SUMS') {
        if (sums == null) return http.Response('', 404);
        return http.Response(sums, 200);
      }
      if (status != 200) return http.Response('nope', status);
      return http.Response.bytes(bytes ?? binaryBytes, 200);
    });
  }

  String sumsFor(String asset, String hash) => '$hash  $asset\n';

  test('installs a verified binary into the target folder', () async {
    final downloader = YtDlpDownloader(
      client: clientFor(sums: sumsFor('yt-dlp.exe', digest)),
      operatingSystem: 'windows',
    );

    final result = await downloader.downloadTo(p.join(temp.path, 'tools'));

    expect(result.path, p.join(temp.path, 'tools', 'yt-dlp.exe'));
    expect(result.sha256, digest);
    expect(result.bytes, binaryBytes.length);
    expect(File(result.path).readAsBytesSync(), binaryBytes);
    // The staged temp file must not survive a successful install.
    expect(File('${result.path}.download').existsSync(), isFalse);
  });

  test('rejects a checksum mismatch and leaves nothing behind', () async {
    final downloader = YtDlpDownloader(
      client: clientFor(sums: sumsFor('yt-dlp.exe', 'a' * 64)),
      operatingSystem: 'windows',
    );

    await expectLater(
      downloader.downloadTo(p.join(temp.path, 'tools')),
      throwsA(isA<YtDlpDownloadException>()),
    );
    expect(Directory(p.join(temp.path, 'tools')).existsSync(), isFalse);
  });

  test('refuses a release with no entry for this asset', () async {
    final downloader = YtDlpDownloader(
      client: clientFor(sums: sumsFor('yt-dlp_macos', digest)),
      operatingSystem: 'windows',
    );

    await expectLater(
      downloader.downloadTo(p.join(temp.path, 'tools')),
      throwsA(isA<YtDlpDownloadException>()),
    );
  });

  test('surfaces a non-200 response', () async {
    final downloader = YtDlpDownloader(
      client: clientFor(sums: sumsFor('yt-dlp.exe', digest), status: 503),
      operatingSystem: 'windows',
    );

    await expectLater(
      downloader.downloadTo(p.join(temp.path, 'tools')),
      throwsA(isA<YtDlpDownloadException>()),
    );
  });

  test('replaces an existing binary', () async {
    final tools = Directory(p.join(temp.path, 'tools'))..createSync();
    final existing = File(p.join(tools.path, 'yt-dlp.exe'))
      ..writeAsStringSync('old');

    final downloader = YtDlpDownloader(
      client: clientFor(sums: sumsFor('yt-dlp.exe', digest)),
      operatingSystem: 'windows',
    );
    final result = await downloader.downloadTo(tools.path);

    expect(existing.readAsBytesSync(), binaryBytes);
    expect(result.path, existing.path);
  });

  group('expectedDigest', () {
    test('tolerates the binary-mode star and extra spaces', () {
      final sums = '${'b' * 64}  *yt-dlp.exe\n';
      expect(YtDlpDownloader.expectedDigest(sums, 'yt-dlp.exe'), 'b' * 64);
    });

    test('matches by file name, not by folder', () {
      final sums = '${'c' * 64}  dist/yt-dlp.exe\n';
      expect(YtDlpDownloader.expectedDigest(sums, 'yt-dlp.exe'), 'c' * 64);
    });

    test('returns null for malformed lines', () {
      expect(
        YtDlpDownloader.expectedDigest('not a checksum line', 'x'),
        isNull,
      );
    });
  });
}
