/// Tests for [PhoneMediaServer].
///
/// Binds to 127.0.0.1, serves a temp file, asserts 200 with bytes and 206
/// for `Range: bytes=2-4`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/data/phone_media_server.dart';

void main() {
  group('PhoneMediaServer', () {
    late PhoneMediaServer server;
    late File tempFile;
    late Directory tempDir;
    const fileContent = '0123456789'; // 10 bytes

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('phone_media_server_test');
      tempFile = File('${tempDir.path}/test_track.mp3');
      await tempFile.writeAsString(fileContent);

      // Bind to loopback for tests
      server = PhoneMediaServer(bindAddress: InternetAddress.loopbackIPv4);
    });

    tearDown(() async {
      await server.stop();
      await tempDir.delete(recursive: true);
    });

    test('serveFile starts server and returns a valid URL', () async {
      final served = await server.serveFile(tempFile);

      expect(served.url.scheme, 'http');
      expect(served.url.host, '127.0.0.1');
      expect(served.url.port, greaterThan(0));
      expect(served.url.path, startsWith('/p/'));
      expect(served.token, isNotEmpty);
      expect(served.token.length, 32); // 16 bytes = 32 hex chars
      expect(served.fileName, 'test_track.mp3');
    });

    test('GET /p/<token>/<name> returns 200 with full file content', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      final response = await request.close();

      expect(response.statusCode, HttpStatus.ok);
      expect(response.headers.value(HttpHeaders.contentTypeHeader), 'audio/mpeg');
      expect(response.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      expect(response.headers.value(HttpHeaders.contentLengthHeader), '10');
      expect(response.headers.value(HttpHeaders.cacheControlHeader), 'no-store');

      await response.drain();
    });

    test('serves filenames with spaces, % and unicode (no double encoding)',
        () async {
      final tricky = File('${tempDir.path}/My 100% Song (remix) – ü.mp3');
      await tricky.writeAsString(fileContent);

      final served = await server.serveFile(tricky);

      // Round-trip the URL the way the PC's HTTP client will.
      final client = HttpClient();
      addTearDown(() => client.close());
      final response = await (await client.getUrl(served.url)).close();
      expect(response.statusCode, HttpStatus.ok);
      expect(await response.fold<List<int>>(<int>[], (a, b) => a..addAll(b)),
          fileContent.codeUnits);
    }, skip: false);

    test('GET returns correct bytes', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      final response = await request.close();

      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }

      expect(bytes, equals(fileContent.codeUnits));
    });

    test('HEAD returns headers only, no body', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.headUrl(served.url);
      final response = await request.close();

      expect(response.statusCode, HttpStatus.ok);
      expect(response.headers.value(HttpHeaders.contentLengthHeader), '10');

      // HEAD should have no body
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }
      expect(bytes, isEmpty);
    });

    test('Range: bytes=2-4 returns 206 with correct slice', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=2-4');
      final response = await request.close();

      expect(response.statusCode, HttpStatus.partialContent);
      expect(response.headers.value(HttpHeaders.contentRangeHeader), 'bytes 2-4/10');
      expect(response.headers.value(HttpHeaders.contentLengthHeader), '3');

      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }

      // bytes 2-4 of '0123456789' are '234'
      expect(bytes, equals('234'.codeUnits));
    });

    test('Range: bytes=0- returns 206 with full file from start', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
      final response = await request.close();

      expect(response.statusCode, HttpStatus.partialContent);
      expect(response.headers.value(HttpHeaders.contentRangeHeader), 'bytes 0-9/10');
      expect(response.headers.value(HttpHeaders.contentLengthHeader), '10');
    });

    test('Range: bytes=-3 returns 206 with last 3 bytes', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=-3');
      final response = await request.close();

      expect(response.statusCode, HttpStatus.partialContent);
      expect(response.headers.value(HttpHeaders.contentRangeHeader), 'bytes 7-9/10');
      expect(response.headers.value(HttpHeaders.contentLengthHeader), '3');

      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }
      expect(bytes, equals('789'.codeUnits));
    });

    test('invalid Range (start >= size) returns 416', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=10-');
      final response = await request.close();

      expect(response.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      expect(response.headers.value(HttpHeaders.contentRangeHeader), 'bytes */10');
    });

    test('invalid Range (start > end) returns 416', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=5-2');
      final response = await request.close();

      expect(response.statusCode, HttpStatus.requestedRangeNotSatisfiable);
    });

    test('multi-range returns 416', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.getUrl(served.url);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1,3-4');
      final response = await request.close();

      expect(response.statusCode, HttpStatus.requestedRangeNotSatisfiable);
    });

    test('unknown token returns 404', () async {
      await server.serveFile(tempFile); // start server

      final client = HttpClient();
      addTearDown(() => client.close());

      // Use a fake token
      final fakeUrl = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port!,
        path: '/p/${'0' * 32}/test_track.mp3',
      );

      final request = await client.getUrl(fakeUrl);
      final response = await request.close();

      expect(response.statusCode, HttpStatus.notFound);
    });

    test('token with wrong filename returns 404', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      // Same token, different filename
      final wrongUrl = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port!,
        path: '/p/${served.token}/other_file.mp3',
      );

      final request = await client.getUrl(wrongUrl);
      final response = await request.close();

      expect(response.statusCode, HttpStatus.notFound);
    });

    test('POST returns 405 Method Not Allowed', () async {
      final served = await server.serveFile(tempFile);

      final client = HttpClient();
      addTearDown(() => client.close());

      final request = await client.openUrl('POST', served.url);
      final response = await request.close();

      expect(response.statusCode, HttpStatus.methodNotAllowed);
      expect(response.headers.value(HttpHeaders.allowHeader), 'GET, HEAD');
    });

    test('stop closes server and clears tokens', () async {
      final served = await server.serveFile(tempFile);

      await server.stop();

      expect(server.port, isNull);
      expect(server.lanIp, isNull);

      // Server should be closed; connection refused
      final client = HttpClient();
      addTearDown(() => client.close());

      // getUrl may throw if connection fails immediately
      await expectLater(
        () async => (await client.getUrl(served.url)).close(),
        throwsA(isA<SocketException>()),
      );
    });

    test('serveFile twice for different files keeps both tokens (LRU)', () async {
      final file2 = File('${tempDir.path}/test_track2.mp3');
      await file2.writeAsString('abcdefghij'); // 10 bytes

      final served1 = await server.serveFile(tempFile);
      final served2 = await server.serveFile(file2);

      expect(served1.token, isNot(equals(served2.token)));

      // Both should work
      final client = HttpClient();
      addTearDown(() => client.close());

      for (final served in [served1, served2]) {
        final request = await client.getUrl(served.url);
        final response = await request.close();
        expect(response.statusCode, HttpStatus.ok);
        await response.drain();
      }
    });

    test('eviction: more than 8 files drops oldest', () async {
      final servedList = <ServedFile>[];
      for (int i = 0; i < 10; i++) {
        final f = File('${tempDir.path}/track$i.mp3');
        await f.writeAsString('x' * 10);
        servedList.add(await server.serveFile(f));
      }

      final client = HttpClient();
      addTearDown(() => client.close());

      // First 2 should be evicted (404), last 8 should work (200)
      for (int i = 0; i < 10; i++) {
        final request = await client.getUrl(servedList[i].url);
        final response = await request.close();
        if (i < 2) {
          expect(response.statusCode, HttpStatus.notFound, reason: 'track$i should be evicted');
        } else {
          expect(response.statusCode, HttpStatus.ok, reason: 'track$i should be available');
        }
        await response.drain();
      }
    });

    test('Content-Type by extension', () async {
      const extensions = [
        ('test.mp3', 'audio/mpeg'),
        ('test.m4a', 'audio/mp4'),
        ('test.aac', 'audio/aac'),
        ('test.flac', 'audio/flac'),
        ('test.ogg', 'audio/ogg'),
        ('test.opus', 'audio/ogg'),
        ('test.wav', 'audio/wav'),
        ('test.wma', 'audio/x-ms-wma'),
        ('test.unknown', 'application/octet-stream'),
      ];

      for (final (ext, expectedType) in extensions) {
        final f = File('${tempDir.path}/$ext');
        await f.writeAsString('x' * 10);
        final served = await server.serveFile(f);

        final client = HttpClient();
        addTearDown(() => client.close());

        final request = await client.getUrl(served.url);
        final response = await request.close();
        expect(
          response.headers.value(HttpHeaders.contentTypeHeader),
          expectedType,
          reason: 'extension $ext',
        );
        await response.drain();
      }
    });
  });
}