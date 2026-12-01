/// Integration tests for MediaRequestRouter using a real HTTP server.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/data/media_request_router.dart';
import 'package:spotilark/features/connect/domain/media_access.dart';

void main() {
  group('MediaRequestRouter integration', () {
    late HttpServer server;
    late String baseUrl;
    late MediaTokenStore tokenStore;
    late Directory tempDir;
    late File tempFile;
    late List<int> fileContent;
    late MediaRequestRouter router;

    setUpAll(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://${server.address.host}:${server.port}';
      // One listener for the group; `router` is replaced per test below and the
      // closure reads the current value at request time.
      server.listen((request) => router.handle(request));
    });

    tearDownAll(() async {
      await server.close(force: true);
    });

    setUp(() {
      tokenStore = MediaTokenStore(
        now: () => DateTime(2026, 11, 16, 12),
        tokenFactory: () => 'test-token-1',
      );
      fileContent = List.generate(1000, (i) => i % 256);
      tempDir = Directory.systemTemp.createTempSync('media_router_test_');
      tempFile = File('${tempDir.path}/test_track.mp3');
      tempFile.writeAsBytesSync(fileContent);

      router = MediaRequestRouter(
        tokens: tokenStore,
        sharingEnabled: () => true,
        downloadsAllowed: () => true,
        lookup: (id) async {
          if (id == 123) {
            return (folderPath: tempDir.path, fileName: 'test_track.mp3');
          }
          if (id == 456) {
            return (folderPath: tempDir.path, fileName: '');
          }
          if (id == 789) {
            return (folderPath: '/nonexistent', fileName: 'missing.mp3');
          }
          return null;
        },
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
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

    String mintToken(String peerId) {
      final grant = tokenStore.mint(peerId);
      return grant.token;
    }

    test('200 full body + Accept-Ranges + no-store', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/123');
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
      final body = await _consolidateResponse(resp);
      expect(body, equals(fileContent));
    });

    test('206 bytes=0-1 with exact 2-byte body and Content-Range', () async {
      final token = mintToken('peer-1');
      final resp = await request(
        '/media/$token/123',
        headers: {HttpHeaders.rangeHeader: 'bytes=0-1'},
      );
      expect(resp.statusCode, equals(HttpStatus.partialContent));
      expect(
        resp.headers.value(HttpHeaders.contentRangeHeader),
        equals('bytes 0-1/1000'),
      );
      expect(
        int.parse(resp.headers.value(HttpHeaders.contentLengthHeader)!),
        equals(2),
      );
      final body = await _consolidateResponse(resp);
      expect(body.length, equals(2));
      expect(body, equals(fileContent.sublist(0, 2)));
    });

    test('403 unknown token', () async {
      final resp = await request('/media/unknown-token/123');
      expect(resp.statusCode, equals(HttpStatus.forbidden));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('403 after revokePeer', () async {
      final token = mintToken('peer-1');
      tokenStore.revokePeer('peer-1');
      final resp = await request('/media/$token/123');
      expect(resp.statusCode, equals(HttpStatus.forbidden));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('403 after revokeAll', () async {
      final token = mintToken('peer-1');
      tokenStore.revokeAll();
      final resp = await request('/media/$token/123');
      expect(resp.statusCode, equals(HttpStatus.forbidden));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('404 non-numeric id', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/abc');
      expect(resp.statusCode, equals(HttpStatus.notFound));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('404 extra path segment', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/123/extra');
      expect(resp.statusCode, equals(HttpStatus.notFound));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('404 unknown id', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/999');
      expect(resp.statusCode, equals(HttpStatus.notFound));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('404 empty fileName', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/456');
      expect(resp.statusCode, equals(HttpStatus.notFound));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });

    test('?download=1 sets Content-Disposition', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/123?download=1');
      expect(resp.statusCode, equals(HttpStatus.ok));
      expect(
        resp.headers.value('content-disposition'),
        equals('attachment; filename="test_track.mp3"'),
      );
    });

    test('lookup returning a file that does not exist → 404', () async {
      final token = mintToken('peer-1');
      final resp = await request('/media/$token/789');
      expect(resp.statusCode, equals(HttpStatus.notFound));
      final body = await _consolidateResponse(resp);
      expect(body, isEmpty);
    });
  });
}

Future<List<int>> _consolidateResponse(HttpClientResponse resp) async {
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
