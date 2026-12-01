/// Integration tests for serveMedia using a real HTTP server.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/data/media_stream_handler.dart';

void main() {
  group('contentTypeForPath', () {
    test('mp3 → audio/mpeg', () {
      expect(contentTypeForPath('track.mp3'), equals('audio/mpeg'));
      expect(contentTypeForPath('track.MP3'), equals('audio/mpeg'));
    });
    test('m4a/mp4 → audio/mp4', () {
      expect(contentTypeForPath('track.m4a'), equals('audio/mp4'));
      expect(contentTypeForPath('track.mp4'), equals('audio/mp4'));
    });
    test('aac → audio/aac', () {
      expect(contentTypeForPath('track.aac'), equals('audio/aac'));
    });
    test('flac → audio/flac', () {
      expect(contentTypeForPath('track.flac'), equals('audio/flac'));
    });
    test('ogg/opus → audio/ogg', () {
      expect(contentTypeForPath('track.ogg'), equals('audio/ogg'));
      expect(contentTypeForPath('track.opus'), equals('audio/ogg'));
    });
    test('wav → audio/wav', () {
      expect(contentTypeForPath('track.wav'), equals('audio/wav'));
    });
    test('wma → audio/x-ms-wma', () {
      expect(contentTypeForPath('track.wma'), equals('audio/x-ms-wma'));
    });
    test('unknown → application/octet-stream', () {
      expect(
        contentTypeForPath('track.xyz'),
        equals('application/octet-stream'),
      );
      expect(contentTypeForPath('track'), equals('application/octet-stream'));
    });
  });

  group('sanitizeDownloadName', () {
    test('keeps allowed chars', () {
      expect(
        sanitizeDownloadName('hello_world-track.mp3'),
        equals('hello_world-track.mp3'),
      );
    });
    test('replaces disallowed chars with space', () {
      expect(
        sanitizeDownloadName('track@name#.mp3'),
        equals('track name .mp3'),
      );
    });
    test('keeps allowed punctuation and collapses disallowed runs', () {
      expect(
        sanitizeDownloadName('a___b---c   d.mp3'),
        equals('a___b---c d.mp3'),
      );
      expect(sanitizeDownloadName('a@@b##c.mp3'), equals('a b c.mp3'));
    });
    test('trims', () {
      expect(sanitizeDownloadName('  track.mp3  '), equals('track.mp3'));
    });
    test('max 120 chars', () {
      final long = 'a' * 150;
      expect(sanitizeDownloadName(long).length, equals(120));
    });
    test('empty → track', () {
      expect(sanitizeDownloadName(''), equals('track'));
      expect(sanitizeDownloadName('   '), equals('track'));
    });
    test('never a path', () {
      expect(sanitizeDownloadName('../etc/passwd'), equals('.. etc passwd'));
      expect(
        sanitizeDownloadName('folder\\file.mp3'),
        equals('folder file.mp3'),
      );
    });
  });

  group('serveMedia integration', () {
    late HttpServer server;
    late String baseUrl;
    late File tempFile;
    late List<int> fileContent;

    setUpAll(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://${server.address.host}:${server.port}';
      // One listener for the whole group; the handler reads [tempFile] at
      // request time, so each test can swap it.
      server.listen(
        (req) => serveMedia(
          req,
          file: tempFile,
          fileName: 'test_track.mp3',
          download: req.uri.queryParameters['download'] == '1',
        ),
      );
    });

    tearDownAll(() async {
      await server.close(force: true);
    });

    setUp(() {
      fileContent = Uint8List.fromList(List.generate(1000, (i) => i % 256));
      // System temp, not the working tree: a crashed run used to leave an
      // untracked test_temp_*.mp3 in the repo root.
      tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'spotilark_test_${DateTime.now().microsecondsSinceEpoch}.mp3',
      );
      tempFile.writeAsBytesSync(fileContent);
    });

    tearDown(() {
      if (tempFile.existsSync()) {
        tempFile.deleteSync();
      }
    });

    Future<HttpClientResponse> request(
      String path, {
      String method = 'GET',
      Map<String, String> headers = const {},
    }) async {
      final client = HttpClient();
      final uri = Uri.parse('$baseUrl$path');
      final req = await client.openUrl(method, uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      return await req.close();
    }

    test('200 full body, no Range', () async {
      final resp = await request('/media/token/123');
      expect(resp.statusCode, equals(HttpStatus.ok));
      expect(
        resp.headers.value(HttpHeaders.acceptRangesHeader),
        equals('bytes'),
      );
      expect(
        resp.headers.value(HttpHeaders.cacheControlHeader),
        equals('no-store'),
      );
      expect(
        resp.headers.value(HttpHeaders.contentTypeHeader),
        equals('audio/mpeg'),
      );
      expect(
        int.parse(resp.headers.value(HttpHeaders.contentLengthHeader)!),
        equals(fileContent.length),
      );
      final body = await consolidateResponse(resp);
      expect(body, equals(fileContent));
    });

    test('206 valid Range bytes=100-199', () async {
      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=100-199'},
      );
      expect(resp.statusCode, equals(HttpStatus.partialContent));
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes 100-199/1000'),
      );
      expect(
        int.parse(resp.headers.value(HttpHeaders.contentLengthHeader)!),
        equals(100),
      );
      final body = await consolidateResponse(resp);
      expect(body.length, equals(100));
      expect(body, equals(fileContent.sublist(100, 200)));
    });

    test('206 suffix Range bytes=-500', () async {
      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=-500'},
      );
      expect(resp.statusCode, equals(HttpStatus.partialContent));
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes 500-999/1000'),
      );
      expect(
        int.parse(resp.headers.value(HttpHeaders.contentLengthHeader)!),
        equals(500),
      );
      final body = await consolidateResponse(resp);
      expect(body, equals(fileContent.sublist(500, 1000)));
    });

    test('206 open-ended Range bytes=990-', () async {
      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=990-'},
      );
      expect(resp.statusCode, equals(HttpStatus.partialContent));
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes 990-999/1000'),
      );
      expect(
        int.parse(resp.headers.value(HttpHeaders.contentLengthHeader)!),
        equals(10),
      );
      final body = await consolidateResponse(resp);
      expect(body, equals(fileContent.sublist(990, 1000)));
    });

    test('416 Range beyond EOF', () async {
      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=999999999-'},
      );
      expect(resp.statusCode, equals(HttpStatus.requestedRangeNotSatisfiable));
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes */1000'),
      );
      expect(resp.contentLength, equals(0));
      final body = await consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('416 start > end', () async {
      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=5-2'},
      );
      expect(resp.statusCode, equals(HttpStatus.requestedRangeNotSatisfiable));
    });

    test('416 multi-range', () async {
      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=0-1,4-5'},
      );
      expect(resp.statusCode, equals(HttpStatus.requestedRangeNotSatisfiable));
    });

    test('405 for POST', () async {
      final resp = await request('/media/token/123', method: 'POST');
      expect(resp.statusCode, equals(HttpStatus.methodNotAllowed));
      expect(resp.headers.value(HttpHeaders.allowHeader), equals('GET, HEAD'));
    });

    test('HEAD returns headers only, no body', () async {
      final resp = await request('/media/token/123', method: 'HEAD');
      expect(resp.statusCode, equals(HttpStatus.ok));
      expect(
        resp.headers.value(HttpHeaders.contentLengthHeader),
        equals('1000'),
      );
      expect(
        resp.headers.value(HttpHeaders.acceptRangesHeader),
        equals('bytes'),
      );
      final body = await consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('HEAD with valid Range returns 206 headers', () async {
      final resp = await request(
        '/media/token/123',
        method: 'HEAD',
        headers: {HttpHeaders.rangeHeader: 'bytes=100-199'},
      );
      expect(resp.statusCode, equals(HttpStatus.partialContent));
      expect(
        resp.headers.value(HttpHeaders.contentLengthHeader),
        equals('100'),
      );
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes 100-199/1000'),
      );
      final body = await consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('?download=1 adds Content-Disposition', () async {
      final resp = await request('/media/token/123?download=1');
      expect(resp.statusCode, equals(HttpStatus.ok));
      expect(
        resp.headers.value('content-disposition'),
        equals('attachment; filename="test_track.mp3"'),
      );
    });

    test('Range works with ?download=1', () async {
      final resp = await request(
        '/media/token/123?download=1',
        headers: {HttpHeaders.rangeHeader: 'bytes=0-99'},
      );
      expect(resp.statusCode, equals(HttpStatus.partialContent));
      expect(
        resp.headers.value('content-disposition'),
        equals('attachment; filename="test_track.mp3"'),
      );
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes 0-99/1000'),
      );
      final body = await consolidateResponse(resp);
      expect(body.length, equals(100));
    });

    test('416 on empty file', () async {
      final emptyFile = File(
        'empty_${DateTime.now().millisecondsSinceEpoch}.mp3',
      );
      emptyFile.writeAsBytesSync([]);
      addTearDown(() => emptyFile.deleteSync());

      tempFile = emptyFile;

      final resp = await request(
        '/media/token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=0-'},
      );
      expect(resp.statusCode, equals(HttpStatus.requestedRangeNotSatisfiable));
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes */0'),
      );
    });
  });
}

Future<List<int>> consolidateResponse(HttpClientResponse resp) async {
  final chunks = <List<int>>[];
  await for (final chunk in resp) {
    chunks.add(chunk);
  }
  final totalLength = chunks.fold(0, (sum, c) => sum + c.length);
  final result = Uint8List(totalLength);
  var offset = 0;
  for (final chunk in chunks) {
    result.setRange(offset, offset + chunk.length, chunk);
    offset += chunk.length;
  }
  return result;
}
