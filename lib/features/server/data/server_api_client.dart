import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'server_models.dart';

String? _asString(dynamic v) {
  if (v == null) return null;
  if (v is String) return v;
  return v.toString();
}

int? _asInt(dynamic v) {
  if (v == null) return null;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString());
}

/// Client for the self-hosted Spotilark music server API.
///
/// JSON requests carry the auth token as the `X-Api-Token` header. Media
/// (stream/art) URLs carry the token as a `token` query parameter instead.
///
/// All JSON requests time out after [ _jsonTimeout ] (12 s); `ping` uses a
/// shorter [ _pingTimeout ] (4 s) so connection checks stay snappy. Network
/// failures, timeouts, non-2xx responses and malformed JSON are all mapped to
/// a typed [ServerApiException] with a user-friendly message.
class ServerApiClient {
  const ServerApiClient(this._client);
  final http.Client _client;

  static const Duration _pingTimeout = Duration(seconds: 4);
  static const Duration _jsonTimeout = Duration(seconds: 12);

  /// Builds a stream URL for [trackId] on [baseUrl]; [token] is added as a
  /// query parameter. No trailing slash, no double slashes.
  static String streamUrl(String baseUrl, String trackId, String token) {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(base).resolve('/stream/$trackId');
    return uri.replace(queryParameters: {'token': token}).toString();
  }

  /// Builds an artwork URL for [artId] on [baseUrl]; [token] is added as a
  /// query parameter.
  static String artUrl(String baseUrl, String artId, String token) {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse(base).resolve('/art/$artId');
    return uri.replace(queryParameters: {'token': token}).toString();
  }

  /// True when [baseUrl] parses to an http(s) URL with a host.
  static bool isValidBaseUrl(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    return uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  String _displayName(ServerProfile profile) =>
      profile.name.isNotEmpty ? profile.name : 'server';

  Future<ServerPing> ping(ServerProfile profile) async {
    try {
      final uri = Uri.parse(profile.baseUrl).resolve('/api/ping');
      final response = await _client
          .get(uri, headers: {'X-Api-Token': profile.token})
          .timeout(_pingTimeout);
      return _handlePing(response, _displayName(profile));
    } on ServerApiException {
      rethrow;
    } on SocketException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on HandshakeException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on TimeoutException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          '${_displayName(profile)} server took too long to respond.');
    } catch (_) {
      throw ServerApiException(ServerApiErrorType.badResponse,
          'Unexpected error contacting ${_displayName(profile)}.');
    }
  }

  Future<ServerTrackPage> fetchTracks(ServerProfile profile,
      {String query = '', String? cursor, int limit = 100}) async {
    try {
      final clamped = limit.clamp(1, 200);
      final params = <String, String>{
        'query': query,
        'limit': clamped.toString(),
      };
      if (cursor != null && cursor.isNotEmpty) params['cursor'] = cursor;
      final uri = Uri.parse(profile.baseUrl)
          .resolve('/api/tracks')
          .replace(queryParameters: params);
      final response = await _client
          .get(uri, headers: {'X-Api-Token': profile.token})
          .timeout(_jsonTimeout);
      return _readTrackPage(response, _displayName(profile));
    } on ServerApiException {
      rethrow;
    } on SocketException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on HandshakeException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on TimeoutException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          '${_displayName(profile)} server took too long to respond.');
    } catch (_) {
      throw ServerApiException(ServerApiErrorType.badResponse,
          'Unexpected error contacting ${_displayName(profile)}.');
    }
  }

  Future<ServerAlbumPage> fetchAlbums(ServerProfile profile,
      {String query = '', String? cursor, int limit = 50}) async {
    try {
      final clamped = limit.clamp(1, 200);
      final params = <String, String>{
        'query': query,
        'limit': clamped.toString(),
      };
      if (cursor != null && cursor.isNotEmpty) params['cursor'] = cursor;
      final uri = Uri.parse(profile.baseUrl)
          .resolve('/api/albums')
          .replace(queryParameters: params);
      final response = await _client
          .get(uri, headers: {'X-Api-Token': profile.token})
          .timeout(_jsonTimeout);
      return _readAlbumPage(response, _displayName(profile));
    } on ServerApiException {
      rethrow;
    } on SocketException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on HandshakeException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on TimeoutException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          '${_displayName(profile)} server took too long to respond.');
    } catch (_) {
      throw ServerApiException(ServerApiErrorType.badResponse,
          'Unexpected error contacting ${_displayName(profile)}.');
    }
  }

  /// Fetches the tracks of one album, ordered disc/track/title.
  Future<List<ServerTrack>> fetchAlbumTracks(
      ServerProfile profile, String albumId) async {
    try {
      final uri = Uri.parse(profile.baseUrl)
          .resolve('/api/albums/$albumId/tracks')
          .replace(queryParameters: {});
      final response = await _client
          .get(uri, headers: {'X-Api-Token': profile.token})
          .timeout(_jsonTimeout);
      switch (response.statusCode) {
        case 200:
          final json = _jsonBody(response.body, 'album tracks');
          return _asTrackList(json['items']);
        case 401:
        case 403:
          throw ServerApiException(ServerApiErrorType.unauthorized,
              'Server token was rejected.');
        case 404:
          throw const ServerApiException(ServerApiErrorType.notFound,
              'Album not found.');
        default:
          throw ServerApiException(ServerApiErrorType.badResponse,
              'Server responded with status ${response.statusCode}.');
      }
    } on ServerApiException {
      rethrow;
    } on SocketException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on HandshakeException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on TimeoutException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          '${_displayName(profile)} server took too long to respond.');
    } catch (_) {
      throw ServerApiException(ServerApiErrorType.badResponse,
          'Unexpected error contacting ${_displayName(profile)}.');
    }
  }

  Future<ServerScanResult> scan(ServerProfile profile) async {
    try {
      final uri = Uri.parse(profile.baseUrl).resolve('/api/scan');
      final response = await _client
          .post(uri, headers: {'X-Api-Token': profile.token})
          .timeout(_jsonTimeout);
      switch (response.statusCode) {
        case 200:
          final json = _jsonBody(response.body, 'scan');
          return ServerScanResult(
            added: _asInt(json['added']) ?? 0,
            updated: _asInt(json['updated']) ?? 0,
            removed: _asInt(json['removed']) ?? 0,
            unchanged: _asInt(json['unchanged']) ?? 0,
            total: _asInt(json['total']) ?? 0,
          );
        case 401:
        case 403:
          throw ServerApiException(ServerApiErrorType.unauthorized,
              'Server token was rejected.');
        case 404:
          throw const ServerApiException(ServerApiErrorType.notFound,
              'Not found.');
        default:
          throw ServerApiException(ServerApiErrorType.badResponse,
              'Server responded with status ${response.statusCode}.');
      }
    } on ServerApiException {
      rethrow;
    } on SocketException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on HandshakeException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          "Can't reach ${_displayName(profile)} server. Check Tailscale/Wi-Fi.");
    } on TimeoutException {
      throw ServerApiException(ServerApiErrorType.unreachable,
          '${_displayName(profile)} server took too long to respond.');
    } catch (_) {
      throw ServerApiException(ServerApiErrorType.badResponse,
          'Unexpected error contacting ${_displayName(profile)}.');
    }
  }

  // ── Response handlers ───────────────────────────────────────────────────

  ServerPing _handlePing(http.Response response, String serverName) {
    switch (response.statusCode) {
      case 200:
        final json = _jsonBody(response.body, 'ping');
        return ServerPing(
          ok: json['ok'] == true,
          serverName: _asString(json['serverName']) ?? serverName,
          version: _asInt(json['version']),
          trackCount: _asInt(json['trackCount']),
        );
      case 401:
      case 403:
        throw ServerApiException(ServerApiErrorType.unauthorized,
            'Server token was rejected.');
      case 404:
        throw const ServerApiException(
            ServerApiErrorType.notFound, 'Server endpoint not found.');
      default:
        throw ServerApiException(ServerApiErrorType.badResponse,
            'Server responded with status ${response.statusCode}.');
    }
  }

  ServerTrackPage _readTrackPage(http.Response response, String serverName) {
    switch (response.statusCode) {
      case 200:
        final json = _jsonBody(response.body, 'tracks');
        return ServerTrackPage(
          total: _asInt(json['total']) ?? 0,
          nextCursor: _asString(json['nextCursor']),
          items: _asTrackList(json['items']),
        );
      case 401:
      case 403:
        throw ServerApiException(ServerApiErrorType.unauthorized,
            'Server token was rejected.');
      case 404:
        throw const ServerApiException(ServerApiErrorType.notFound, 'Not found.');
      default:
        throw ServerApiException(ServerApiErrorType.badResponse,
            'Server responded with status ${response.statusCode}.');
    }
  }

  ServerAlbumPage _readAlbumPage(http.Response response, String serverName) {
    switch (response.statusCode) {
      case 200:
        final json = _jsonBody(response.body, 'albums');
        return ServerAlbumPage(
          total: _asInt(json['total']) ?? 0,
          nextCursor: _asString(json['nextCursor']),
          items: _asAlbumList(json['items']),
        );
      case 401:
      case 403:
        throw ServerApiException(ServerApiErrorType.unauthorized,
            'Server token was rejected.');
      case 404:
        throw const ServerApiException(ServerApiErrorType.notFound, 'Not found.');
      default:
        throw ServerApiException(ServerApiErrorType.badResponse,
            'Server responded with status ${response.statusCode}.');
    }
  }

  List<ServerTrack> _asTrackList(dynamic raw) {
    if (raw is! List<dynamic>) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ServerTrack.fromJson)
        .toList(growable: false);
  }

  List<ServerAlbum> _asAlbumList(dynamic raw) {
    if (raw is! List<dynamic>) return const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ServerAlbum.fromJson)
        .toList(growable: false);
  }

  /// Decodes a JSON object body, mapping malformed/unexpected payloads to a
  /// typed [ServerApiException].
  Map<String, dynamic> _jsonBody(String body, String what) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      throw ServerApiException(ServerApiErrorType.badResponse,
          'Server returned an unexpected $what format.');
    } on ServerApiException {
      rethrow;
    } on FormatException {
      throw const ServerApiException(ServerApiErrorType.badResponse,
          'Server returned a malformed response.');
    } catch (_) {
      throw const ServerApiException(ServerApiErrorType.badResponse,
          'Server returned an unexpected response.');
    }
  }
}
