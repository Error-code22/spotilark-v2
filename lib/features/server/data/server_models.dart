/// Models for the self-hosted Spotilark music server feature (Home / School
/// laptops). All parsing is defensive and null-safe: a server may omit
/// optional fields or return nulls, and a malformed payload must never crash
/// the client.
library server_models;

/// A saved server profile (e.g. "Home" at https://home.tailnet.ts.net).
class ServerProfile {
  const ServerProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.token,
  });

  final String id;
  final String name;
  /// Base URL with no trailing slash (e.g. `https://home.tailnet.ts.net`).
  final String baseUrl;
  final String token;

  ServerProfile copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? token,
  }) {
    return ServerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      token: token ?? this.token,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    'token': token,
  };

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    return ServerProfile(
      id: _asString(json['id']) ?? '',
      name: _asString(json['name']) ?? 'Server',
      baseUrl: _asString(json['baseUrl']) ?? '',
      token: _asString(json['token']) ?? '',
    );
  }

  /// Profiles are identified by [id]; two profiles with the same id are equal.
  @override
  bool operator ==(Object other) => identical(this, other) ||
      other is ServerProfile && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ServerProfile(id: $id, name: $name, baseUrl: $baseUrl)';
}

/// One track returned by `GET /api/tracks` or `/api/albums/{id}/tracks`.
class ServerTrack {
  const ServerTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.albumArtist,
    this.trackNumber,
    this.discNumber,
    required this.durationMs,
    required this.mimeType,
    required this.sizeBytes,
    this.artId,
    this.year,
    this.addedAtMs,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String? albumArtist;
  final int? trackNumber;
  final int? discNumber;
  final int durationMs;
  final String mimeType;
  final int sizeBytes;
  final String? artId;
  final int? year;
  final int? addedAtMs;

  Duration get duration => Duration(milliseconds: durationMs);
  bool get hasArt => artId != null && artId!.isNotEmpty;

  factory ServerTrack.fromJson(Map<String, dynamic> json) {
    return ServerTrack(
      id: _asString(json['id']) ?? '',
      title: _asString(json['title']) ?? '(Untitled)',
      artist: _asString(json['artist']) ?? '',
      album: _asString(json['album']) ?? '',
      albumArtist: _asString(json['albumArtist']),
      trackNumber: _asInt(json['trackNumber']),
      discNumber: _asInt(json['discNumber']),
      durationMs: _asInt(json['durationMs']) ?? 0,
      mimeType: _asString(json['mimeType']) ?? 'application/octet-stream',
      sizeBytes: _asInt(json['sizeBytes']) ?? 0,
      artId: _asString(json['artId']),
      year: _asInt(json['year']),
      addedAtMs: _asInt(json['addedAtMs']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    if (albumArtist != null) 'albumArtist': albumArtist,
    if (trackNumber != null) 'trackNumber': trackNumber,
    if (discNumber != null) 'discNumber': discNumber,
    'durationMs': durationMs,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
    if (artId != null) 'artId': artId,
    if (year != null) 'year': year,
    if (addedAtMs != null) 'addedAtMs': addedAtMs,
  };
}

/// One album returned by `GET /api/albums`.
class ServerAlbum {
  const ServerAlbum({
    required this.id,
    required this.name,
    required this.artist,
    this.albumArtist,
    required this.trackCount,
    required this.durationMs,
    this.artId,
    this.year,
  });

  final String id;
  final String name;
  final String artist;
  final String? albumArtist;
  final int trackCount;
  final int durationMs;
  final String? artId;
  final int? year;

  Duration get duration => Duration(milliseconds: durationMs);
  bool get hasArt => artId != null && artId!.isNotEmpty;

  factory ServerAlbum.fromJson(Map<String, dynamic> json) {
    return ServerAlbum(
      id: _asString(json['id']) ?? '',
      name: _asString(json['name']) ?? '(Untitled)',
      artist: _asString(json['artist']) ?? '',
      albumArtist: _asString(json['albumArtist']),
      trackCount: _asInt(json['trackCount']) ?? 0,
      durationMs: _asInt(json['durationMs']) ?? 0,
      artId: _asString(json['artId']),
      year: _asInt(json['year']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'artist': artist,
    if (albumArtist != null) 'albumArtist': albumArtist,
    'trackCount': trackCount,
    'durationMs': durationMs,
    if (artId != null) 'artId': artId,
    if (year != null) 'year': year,
  };
}

/// Paged result of tracks.
class ServerTrackPage {
  const ServerTrackPage({
    required this.total,
    required this.nextCursor,
    required this.items,
  });

  final int total;
  final String? nextCursor;
  final List<ServerTrack> items;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

/// Paged result of albums.
class ServerAlbumPage {
  const ServerAlbumPage({
    required this.total,
    required this.nextCursor,
    required this.items,
  });

  final int total;
  final String? nextCursor;
  final List<ServerAlbum> items;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

/// Result of `GET /api/ping`.
class ServerPing {
  const ServerPing({
    required this.ok,
    this.serverName,
    this.version,
    this.trackCount,
  });

  final bool ok;
  final String? serverName;
  final int? version;
  final int? trackCount;
}

/// Result of `POST /api/scan`.
class ServerScanResult {
  const ServerScanResult({
    required this.added,
    required this.updated,
    required this.removed,
    required this.unchanged,
    required this.total,
  });

  final int added;
  final int updated;
  final int removed;
  final int unchanged;
  final int total;
}

/// Typed error from [ServerApiClient], mapped to a user-friendly message.
class ServerApiException implements Exception {
  const ServerApiException(this.type, this.message);
  final ServerApiErrorType type;
  final String message;

  bool get isUnauthorized => type == ServerApiErrorType.unauthorized;
  bool get isUnreachable => type == ServerApiErrorType.unreachable;
  bool get isNotFound => type == ServerApiErrorType.notFound;

  @override
  String toString() => 'ServerApiException($type: $message)';
}

enum ServerApiErrorType { unreachable, unauthorized, notFound, badResponse }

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
