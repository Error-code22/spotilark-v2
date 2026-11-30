/// Tests for MediaRequestRouter: sharing/download gates and rate limiting.
library;

import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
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
}
