/// Tests for MediaRequestRouter: sharing/download gates, rate limiting, and artwork.
library;

import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/data/media_request_router.dart';
import 'package:spotilark/features/connect/domain/media_access.dart';

void main() {
  late HttpServer server;
  late String baseUrl;
  late MediaTokenStore tokenStore;
  late MediaRequestRouter router;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://${server.address.host}:${server.port}';
    server.listen((request) => router.handle(request));
  });

  tearDownAll(() async {
    await server.close(force: true);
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

  void setUpRouter({
    required bool sharingEnabled,
    required bool downloadsAllowed,
    int maxConcurrentStreams = 8,
    int maxRequestsPerWindow = 200,
    Duration window = const Duration(minutes: 1),
    Clock? clock,
  }) {
    tokenStore = MediaTokenStore(
      now: () => DateTime(2026, 11, 16, 12),
      tokenFactory: () => 'test-token-1',
    );
    router = MediaRequestRouter(
      tokens: tokenStore,
      lookup: (id) async {
        if (id == 42) {
          return (folderPath: '/nonexistent', fileName: 'track.mp3');
        }
        return null;
      },
      sharingEnabled: () => sharingEnabled,
      downloadsAllowed: () => downloadsAllowed,
      maxConcurrentStreams: maxConcurrentStreams,
      maxRequestsPerWindow: maxRequestsPerWindow,
      window: window,
      clock: clock,
    );
  }

  group('sharing gate', () {
    test('sharing off → 403 for every media request', () async {
      setUpRouter(sharingEnabled: false, downloadsAllowed: true);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42');
      expect(resp.statusCode, HttpStatus.forbidden);
    });

    test('sharing on, downloads off, ?download=1 → 403', () async {
      setUpRouter(sharingEnabled: true, downloadsAllowed: false);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42?download=1');
      expect(resp.statusCode, HttpStatus.forbidden);
    });

    test('sharing on, downloads off, no download param → not 403', () async {
      setUpRouter(sharingEnabled: true, downloadsAllowed: false);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42');
      // File doesn't exist, so 404, but NOT 403 from download gate
      expect(resp.statusCode, HttpStatus.notFound);
    });

    test('both on → proceeds to serve (404 since file missing)', () async {
      setUpRouter(sharingEnabled: true, downloadsAllowed: true);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42');
      // File doesn't exist, so 404, but NOT 403 from any gate
      expect(resp.statusCode, HttpStatus.notFound);
    });
  });

  group('rate limiting: concurrent streams', () {
    test('9th concurrent request → 429', () async {
      // Use a slow lookup to hold the first 8 requests
      final completers = List.generate(8, (_) => Completer<void>());
      var lookupIndex = 0;

      setUpRouter(
        sharingEnabled: true,
        downloadsAllowed: true,
        maxConcurrentStreams: 8,
      );

      // Replace the router with one that uses a slow lookup
      router = MediaRequestRouter(
        tokens: tokenStore,
        lookup: (id) async {
          final index = lookupIndex++;
          if (index < 8) {
            await completers[index].future;
          }
          return (folderPath: '/nonexistent', fileName: 'track.mp3');
        },
        sharingEnabled: () => true,
        downloadsAllowed: () => true,
        maxConcurrentStreams: 8,
      );

      final token = tokenStore.mint('test-peer').token;
      final futures = <Future<HttpClientResponse>>[];

      // Start 8 requests that will hang in the lookup
      for (var i = 0; i < 8; i++) {
        futures.add(request('/media/$token/42'));
        await Future.delayed(Duration.zero);
      }

      // The 9th request should get 429 immediately
      final resp9 = await request('/media/$token/42');
      expect(resp9.statusCode, HttpStatus.tooManyRequests);

      // Complete the first 8 (they'll get 404 since file doesn't exist)
      for (final c in completers) {
        c.complete();
      }
      await Future.wait(futures);
    });
  });

  group('rate limiting: requests per window', () {
    test(
      '201st request in window → 429; after window passes → succeeds',
      () async {
        var clockTime = DateTime.fromMillisecondsSinceEpoch(1000000);

        setUpRouter(
          sharingEnabled: true,
          downloadsAllowed: true,
          maxRequestsPerWindow: 5, // Use small number for test
          window: const Duration(seconds: 60),
          clock: () => clockTime,
        );

        final token = tokenStore.mint('test-peer').token;

        // Make 5 requests (should all succeed past the rate limit check)
        for (var i = 0; i < 5; i++) {
          final resp = await request('/media/$token/42');
          expect(resp.statusCode, HttpStatus.notFound); // 404 for missing file
        }

        // 6th request should get 429
        final resp6 = await request('/media/$token/42');
        expect(resp6.statusCode, HttpStatus.tooManyRequests);

        // Advance clock past the window
        clockTime = clockTime.add(const Duration(seconds: 61));

        // Next request should succeed again
        final resp7 = await request('/media/$token/42');
        expect(resp7.statusCode, HttpStatus.notFound);
      },
    );
  });

  group('artwork endpoint', () {
    // Valid JPEG magic bytes
    final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46]);
    // Valid PNG magic bytes
    final pngBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    // Valid GIF magic bytes
    final gifBytes = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);
    // Valid WebP magic bytes (RIFF + size + WEBP)
    final webpBytes = Uint8List.fromList([
      0x52, 0x49, 0x46, 0x46, 0x24, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50
    ]);

    void setUpArtworkRouter({
      required Future<Uint8List?> Function(int) artworkLookup,
      bool sharingEnabled = true,
      int maxRequestsPerWindow = 200,
      int maxArtworkRequestsPerWindow = 2000,
    }) {
      tokenStore = MediaTokenStore(
        now: () => DateTime(2026, 11, 16, 12),
        tokenFactory: () => 'test-token-1',
      );
      router = MediaRequestRouter(
        tokens: tokenStore,
        lookup: (id) async => null, // Not used for artwork
        sharingEnabled: () => sharingEnabled,
        downloadsAllowed: () => true,
        artwork: artworkLookup,
        maxRequestsPerWindow: maxRequestsPerWindow,
        maxArtworkRequestsPerWindow: maxArtworkRequestsPerWindow,
      );
    }

    test('valid token + JPEG artwork bytes → 200 + image/jpeg', () async {
      setUpArtworkRouter(artworkLookup: (id) async => (id == 42) ? jpegBytes : null);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.contentType?.mimeType, equals('image/jpeg'));
      expect(resp.headers.value(HttpHeaders.cacheControlHeader), equals('private, max-age=3600'));
    });

    test('valid token + PNG artwork bytes → 200 + image/png', () async {
      setUpArtworkRouter(artworkLookup: (id) async => (id == 42) ? pngBytes : null);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.contentType?.mimeType, equals('image/png'));
    });

    test('valid token + GIF artwork bytes → 200 + image/gif', () async {
      setUpArtworkRouter(artworkLookup: (id) async => (id == 42) ? gifBytes : null);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.contentType?.mimeType, equals('image/gif'));
    });

    test('valid token + WebP artwork bytes → 200 + image/webp', () async {
      setUpArtworkRouter(artworkLookup: (id) async => (id == 42) ? webpBytes : null);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.contentType?.mimeType, equals('image/webp'));
    });

    test('valid token + unknown bytes → 200 + application/octet-stream', () async {
      final unknownBytes = Uint8List.fromList([0x00, 0x01, 0x02, 0x03]);
      setUpArtworkRouter(artworkLookup: (id) async => (id == 42) ? unknownBytes : null);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.ok);
      expect(resp.headers.contentType?.mimeType, equals('application/octet-stream'));
    });

    test('missing artwork (null) → 404', () async {
      setUpArtworkRouter(artworkLookup: (id) async => null);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.notFound);
    });

    test('empty artwork bytes → 404', () async {
      setUpArtworkRouter(artworkLookup: (id) async => Uint8List(0));
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.notFound);
    });

    test('invalid token → 403', () async {
      setUpArtworkRouter(artworkLookup: (id) async => jpegBytes);
      final resp = await request('/media/invalid-token/42/artwork');
      expect(resp.statusCode, HttpStatus.forbidden);
    });

    test('sharing disabled → 403', () async {
      setUpArtworkRouter(artworkLookup: (id) async => jpegBytes, sharingEnabled: false);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/artwork');
      expect(resp.statusCode, HttpStatus.forbidden);
    });

    test('/media/<token>/<id>/wrong → 404', () async {
      setUpArtworkRouter(artworkLookup: (id) async => jpegBytes);
      final token = tokenStore.mint('test-peer').token;

      final resp = await request('/media/$token/42/wrong');
      expect(resp.statusCode, HttpStatus.notFound);
    });

    test('artwork endpoint does not consume concurrent stream slot', () async {
      var artworkCalls = 0;
      setUpArtworkRouter(
        artworkLookup: (id) async {
          artworkCalls++;
          await Future.delayed(const Duration(milliseconds: 50));
          return jpegBytes;
        },
        sharingEnabled: true,
      );
      final token = tokenStore.mint('test-peer').token;

      // Make 10 concurrent artwork requests (more than maxConcurrentStreams default of 8)
      final futures = <Future<HttpClientResponse>>[];
      for (var i = 0; i < 10; i++) {
        futures.add(request('/media/$token/42/artwork'));
      }
      final responses = await Future.wait(futures);

      // All should succeed (200), none should be 429
      for (final resp in responses) {
        expect(resp.statusCode, HttpStatus.ok);
      }
      expect(artworkCalls, equals(10));
    });

    test('artwork requests do not consume the audio rate budget', () async {
      setUpArtworkRouter(
        artworkLookup: (id) async => jpegBytes,
        // Audio may make one request per minute; artwork must still load.
        maxRequestsPerWindow: 1,
        maxArtworkRequestsPerWindow: 2000,
      );
      final token = tokenStore.mint('test-peer').token;

      for (var i = 0; i < 20; i++) {
        final resp = await request('/media/$token/42/artwork');
        expect(resp.statusCode, HttpStatus.ok);
      }

      // The audio path is unaffected by the artwork traffic and still 429s
      // once its own single-request budget is used.
      final audio = await request('/media/$token/42');
      expect(audio.statusCode, HttpStatus.notFound);
      final audio2 = await request('/media/$token/42');
      expect(audio2.statusCode, HttpStatus.tooManyRequests);
    });
  });
}
