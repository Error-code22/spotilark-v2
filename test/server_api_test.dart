// Tests for the self-hosted music server models and API client.
// No real network calls: every request goes through a MockClient.
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/server/data/server_api_client.dart';
import 'package:spotilark/features/server/data/server_models.dart';

void main() {
  group('ServerProfile', () {
    test('round-trips to/from JSON and identifies by id', () {
      final profile = ServerProfile(
        id: 'p1',
        name: 'Home',
        baseUrl: 'https://home.tailnet.ts.net',
        token: 'abc',
      );
      final parsed = ServerProfile.fromJson(profile.toJson());
      expect(parsed.id, 'p1');
      expect(parsed.name, 'Home');
      expect(parsed.baseUrl, 'https://home.tailnet.ts.net');
      expect(parsed.token, 'abc');
      expect(ServerProfile(id: 'p1', name: 'X', baseUrl: 'y', token: 'z'),
          equals(profile));
    });

    test('fromJson tolerates missing/null fields', () {
      final parsed = ServerProfile.fromJson({});
      expect(parsed.id, '');
      expect(parsed.name, 'Server');
      expect(parsed.baseUrl, '');
      expect(parsed.token, '');
    });
  });

  group('ServerTrack parsing', () {
    test('parses a full track with nullable fields', () {
      final track = ServerTrack.fromJson({
        'id': '16hex',
        'title': 'Song',
        'artist': 'Artist',
        'album': 'Album',
        'albumArtist': 'Album Artist',
        'trackNumber': 3,
        'discNumber': 1,
        'durationMs': 234567,
        'mimeType': 'audio/flac',
        'sizeBytes': 12345,
        'artId': 'art16hex',
        'year': 2020,
        'addedAtMs': 1700000000000,
      });
      expect(track.id, '16hex');
      expect(track.title, 'Song');
      expect(track.trackNumber, 3);
      expect(track.durationMs, 234567);
      expect(track.duration, const Duration(milliseconds: 234567));
      expect(track.hasArt, isTrue);
    });

    test('defaults missing numeric fields to zero and nulls stay null', () {
      final track = ServerTrack.fromJson({
        'id': '1',
        'title': 'Song',
        'artist': 'Artist',
        'album': 'Album',
      });
      expect(track.durationMs, 0);
      expect(track.trackNumber, isNull);
      expect(track.artId, isNull);
      expect(track.hasArt, isFalse);
      expect(track.mimeType, 'application/octet-stream');
    });
  });

  group('ServerAlbum parsing', () {
    test('parses a full album', () {
      final album = ServerAlbum.fromJson({
        'id': 'album1',
        'name': 'Greatest Hits',
        'artist': 'Artist',
        'trackCount': 12,
        'durationMs': 3600000,
        'artId': 'art1',
        'year': 2020,
      });
      expect(album.trackCount, 12);
      expect(album.duration, const Duration(milliseconds: 3600000));
      expect(album.hasArt, isTrue);
    });
  });

  group('ServerPing parsing', () {
    test('parses ping response', () {
      final json = {
        'ok': true,
        'serverName': 'Home',
        'version': 1,
        'trackCount': 123,
      };
      final ping = ServerPing(
        ok: json['ok'] == true,
        serverName: json['serverName'] as String?,
        version: json['version'] as int?,
        trackCount: json['trackCount'] as int?,
      );
      expect(ping.ok, isTrue);
      expect(ping.serverName, 'Home');
      expect(ping.trackCount, 123);
    });
  });

  group('ServerApiClient URL building', () {
    test('streamUrl has no double slash and carries token query', () {
      final url = ServerApiClient.streamUrl(
        'https://home.tailnet.ts.net',
        'abc123',
        'my token',
      );
      expect(url, 'https://home.tailnet.ts.net/stream/abc123?token=my+token');
      expect(url.contains('//stream'), isFalse);
    });

    test('streamUrl trims a trailing slash on the base URL', () {
      final a = ServerApiClient.streamUrl('https://home.tailnet.ts.net/', 'id', 'tok');
      final b = ServerApiClient.streamUrl('https://home.tailnet.ts.net', 'id', 'tok');
      expect(a, b);
    });

    test('artUrl carries token query', () {
      final url = ServerApiClient.artUrl('https://home.tailnet.ts.net', 'art1', 'tok');
      expect(url, 'https://home.tailnet.ts.net/art/art1?token=tok');
    });

    test('isValidBaseUrl accepts http(s) with host and rejects others', () {
      expect(ServerApiClient.isValidBaseUrl('https://home.tailnet.ts.net'), isTrue);
      expect(ServerApiClient.isValidBaseUrl('http://localhost:8080'), isTrue);
      expect(ServerApiClient.isValidBaseUrl('https://home.tailnet.ts.net/'), isTrue);
      expect(ServerApiClient.isValidBaseUrl('home.tailnet.ts.net'), isFalse);
      expect(ServerApiClient.isValidBaseUrl('ftp://x'), isFalse);
      expect(ServerApiClient.isValidBaseUrl(''), isFalse);
    });
  });

  group('ServerApiClient requests', () {
    late _FakeHttp fake;
    late ServerApiClient api;
    late ServerProfile profile;

    setUp(() {
      fake = _FakeHttp();
      api = ServerApiClient(fake.client);
      profile = const ServerProfile(
        id: 'p1',
        name: 'Home',
        baseUrl: 'https://home.tailnet.ts.net',
        token: 'secret-token',
      );
    });

    test('ping succeeds and sends X-Api-Token header', () async {
      fake.response = http.Response(
        '{"ok": true, "serverName": "Home", "version": 1, "trackCount": 123}',
        200,
      );
      final ping = await api.ping(profile);
      expect(ping.ok, isTrue);
      expect(ping.serverName, 'Home');
      expect(ping.trackCount, 123);
      expect(fake.lastRequest?.headers['X-Api-Token'], 'secret-token');
      expect(fake.lastRequest?.url.path, '/api/ping');
    });

    test('fetchTracks returns parsed page and sends auth header', () async {
      fake.response = http.Response(
        '{"total": 2, "nextCursor": null, "items": ['
        '{"id": "t1", "title": "One", "artist": "A", "album": "Al", "durationMs": 1000, "mimeType": "audio/mpeg", "sizeBytes": 100}'
        ']}',
        200,
      );
      final page = await api.fetchTracks(profile, query: 'one', cursor: null, limit: 100);
      expect(page.total, 2);
      expect(page.items.length, 1);
      expect(page.items.first.title, 'One');
      expect(fake.lastRequest?.headers['X-Api-Token'], 'secret-token');
      expect(fake.lastRequest?.url.queryParameters['query'], 'one');
      expect(fake.lastRequest?.url.queryParameters['limit'], '100');
    });

    test('fetchAlbums returns parsed page', () async {
      fake.response = http.Response(
        '{"total": 1, "nextCursor": null, "items": ['
        '{"id": "a1", "name": "Album", "artist": "A", "trackCount": 5, "durationMs": 2000}'
        ']}',
        200,
      );
      final page = await api.fetchAlbums(profile);
      expect(page.total, 1);
      expect(page.items.first.name, 'Album');
    });

    test('fetchAlbumTracks returns ordered tracks', () async {
      fake.response = http.Response(
        '{"items": ['
        '{"id": "t1", "title": "One", "artist": "A", "album": "Al", "durationMs": 1000, "mimeType": "audio/mpeg", "sizeBytes": 100}'
        ']}',
        200,
      );
      final tracks = await api.fetchAlbumTracks(profile, 'a1');
      expect(tracks.length, 1);
      expect(fake.lastRequest?.url.path, '/api/albums/a1/tracks');
    });

    test('scan returns parsed result', () async {
      fake.response = http.Response(
        '{"added": 1, "updated": 2, "removed": 0, "unchanged": 10, "total": 13}',
        200,
      );
      final result = await api.scan(profile);
      expect(result.added, 1);
      expect(result.total, 13);
      expect(fake.lastRequest?.method, 'POST');
    });

    test('401 maps to unauthorized exception', () async {
      fake.response = http.Response('{"error": "unauthorized"}', 401);
      try {
        await api.ping(profile);
        fail('Expected ServerApiException');
      } on ServerApiException catch (e) {
        expect(e.isUnauthorized, isTrue);
        expect(e.message, 'Server token was rejected.');
      }
    });

    test('403 maps to unauthorized exception', () async {
      fake.response = http.Response('{"error": "forbidden"}', 403);
      try {
        await api.fetchTracks(profile);
        fail('Expected ServerApiException');
      } on ServerApiException catch (e) {
        expect(e.isUnauthorized, isTrue);
      }
    });

    test('unreachable network error maps to friendly message', () async {
      fake.error = SocketException('Connection refused');
      try {
        await api.ping(profile);
        fail('Expected ServerApiException');
      } on ServerApiException catch (e) {
        expect(e.isUnreachable, isTrue);
        expect(e.message, contains("Can't reach Home server"));
      }
    });

    test('timeout maps to unreachable exception', () async {
      fake.error = TimeoutException('timed out');
      try {
        await api.ping(profile);
        fail('Expected ServerApiException');
      } on ServerApiException catch (e) {
        expect(e.isUnreachable, isTrue);
      }
    });

    test('malformed JSON maps to badResponse', () async {
      fake.response = http.Response('not json at all', 200);
      try {
        await api.ping(profile);
        fail('Expected ServerApiException');
      } on ServerApiException catch (e) {
        expect(e.type, ServerApiErrorType.badResponse);
      }
    });

    test('non-object JSON maps to badResponse', () async {
      fake.response = http.Response('[1,2,3]', 200);
      try {
        await api.ping(profile);
        fail('Expected ServerApiException');
      } on ServerApiException catch (e) {
        expect(e.type, ServerApiErrorType.badResponse);
      }
    });
  });
}

/// Captures requests and returns a configurable response (or error).
class _FakeHttp {
  http.BaseRequest? lastRequest;
  http.Response response = http.Response('{}', 200);
  Object? error;

  MockClient get client => MockClient((req) async {
        lastRequest = req;
        if (error != null) throw error!;
        await Future<void>.delayed(Duration.zero);
        return response;
      });
}
