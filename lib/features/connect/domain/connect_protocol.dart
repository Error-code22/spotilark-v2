/// Connect v1 wire protocol.
///
/// JSON-first on purpose: the first slice values a debuggable, testable
/// handshake over compactness. Every frame is
///
/// ```json
/// {"v": 1, "type": "hello", "payload": { ... }}
/// ```
///
/// Transport code only moves `Map<String, dynamic>`; this file owns the shape
/// and validation. Unknown message types decode to [ConnectUnknown] so a newer
/// peer cannot crash an older one.
library;

import 'connect_models.dart';

const int connectProtocolVersion = 1;

/// Capabilities advertised in [ConnectHello] / [ConnectWelcome].
abstract final class ConnectCapabilities {
  static const remoteControl = 'remote-control';
  static const playOnHost = 'play-on-host';
  static const resolveDelegate = 'resolve-delegate';
  static const identify = 'identify';
  static const recognize = 'recognize';
  static const remoteLibrary = 'remote-library';
  static const playLocalTrack = 'play-local-track';
  static const openTrack = 'open-track';
  static const liveRoom = 'live-room';

  /// All capabilities known to this build.
  static const all = <String>[
    remoteControl,
    playOnHost,
    resolveDelegate,
    identify,
    recognize,
    remoteLibrary,
    playLocalTrack,
    openTrack,
    liveRoom,
  ];

  /// The three capabilities every v1 build understands. Used as the fallback
  /// when a peer omits the `capabilities` field entirely.
  static const legacy = <String>[remoteControl, playOnHost, resolveDelegate];

  /// Returns true if [offered] contains [capability].
  static bool supports(Iterable<String> offered, String capability) {
    return offered.contains(capability);
  }
}

/// One Connect protocol message.
sealed class ConnectMessage {
  const ConnectMessage();

  String get type;

  Map<String, dynamic> get payload;

  Map<String, dynamic> toJson() => {
    'v': connectProtocolVersion,
    'type': type,
    'payload': payload,
  };

  /// Decodes one frame. Throws [ConnectProtocolException] for a malformed
  /// frame or a different major version; unknown *types* are not errors.
  static ConnectMessage decode(Object? raw) {
    if (raw is! Map) {
      throw const ConnectProtocolException('Connect frame must be an object.');
    }
    final json = raw.cast<String, dynamic>();
    final version = (json['v'] as num?)?.toInt();
    if (version != connectProtocolVersion) {
      throw ConnectProtocolException(
        'Unsupported Connect protocol version $version '
        '(this build speaks $connectProtocolVersion).',
      );
    }
    final type = json['type'] as String? ?? '';
    final payload = switch (json['payload']) {
      final Map map => map.cast<String, dynamic>(),
      _ => <String, dynamic>{},
    };

    try {
      return switch (type) {
        ConnectHello.typeName => ConnectHello.fromPayload(payload),
        ConnectPairRequired.typeName => ConnectPairRequired.fromPayload(
          payload,
        ),
        ConnectPairRequest.typeName => ConnectPairRequest.fromPayload(payload),
        ConnectPaired.typeName => ConnectPaired.fromPayload(payload),
        ConnectWelcome.typeName => ConnectWelcome.fromPayload(payload),
        ConnectCommand.typeName => ConnectCommand.fromPayload(payload),
        ConnectPlayOnline.typeName => ConnectPlayOnline.fromPayload(payload),
        ConnectPlayTrack.typeName => ConnectPlayTrack.fromPayload(payload),
        ConnectOpenTrack.typeName => ConnectOpenTrack.fromPayload(payload),
        ConnectState.typeName => ConnectState.fromPayload(payload),
        ConnectResolve.typeName => ConnectResolve.fromPayload(payload),
        ConnectResolved.typeName => ConnectResolved.fromPayload(payload),
        ConnectError.typeName => ConnectError.fromPayload(payload),
        ConnectPing.typeName => ConnectPing.fromPayload(payload),
        ConnectPong.typeName => ConnectPong.fromPayload(payload),
        ConnectLibraryPage.typeName => ConnectLibraryPage.fromPayload(payload),
        ConnectLibraryPageResult.typeName =>
          ConnectLibraryPageResult.fromPayload(payload),
        ConnectRecognize.typeName => ConnectRecognize.fromPayload(payload),
        ConnectRecognized.typeName => ConnectRecognized.fromPayload(payload),
        ConnectRecognizeFailed.typeName => ConnectRecognizeFailed.fromPayload(
          payload,
        ),
        ConnectPlayTrackFailed.typeName => ConnectPlayTrackFailed.fromPayload(
          payload,
        ),
        ConnectMediaGrant.typeName => ConnectMediaGrant.fromPayload(payload),
        ConnectRoomJoin.typeName => ConnectRoomJoin.fromPayload(payload),
        ConnectRoomWelcome.typeName => ConnectRoomWelcome.fromPayload(payload),
        ConnectRoomState.typeName => ConnectRoomState.fromPayload(payload),
        ConnectRoomClosed.typeName => ConnectRoomClosed.fromPayload(payload),
        ConnectRoomLeave.typeName => ConnectRoomLeave.fromPayload(payload),
        ConnectDiscoveryProbe.typeName =>
            ConnectDiscoveryProbe.fromPayload(payload),
        ConnectDiscoveryResponse.typeName =>
            ConnectDiscoveryResponse.fromPayload(payload),
        _ => ConnectUnknown(type, payload),
      };
    } on ConnectProtocolException {
      rethrow;
    } catch (error) {
      throw ConnectProtocolException(
        'Malformed Connect "$type" message: $error',
      );
    }
  }
}

class ConnectProtocolException implements Exception {
  const ConnectProtocolException(this.message);

  final String message;

  @override
  String toString() => 'ConnectProtocolException: $message';
}

/// The first client message. If [token] is present the host tries to resume a
/// previous pairing; otherwise it asks for the six-digit code.
class ConnectHello extends ConnectMessage {
  const ConnectHello({
    required this.deviceId,
    required this.deviceName,
    required this.deviceType,
    this.token,
    this.capabilities = ConnectCapabilities.all,
  });

  static const typeName = 'hello';

  final String deviceId;
  final String deviceName;
  final ConnectDeviceType deviceType;
  final String? token;
  final List<String> capabilities;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'deviceType': deviceType.name,
    if (token != null && token!.isNotEmpty) 'token': token,
    'capabilities': capabilities,
  };

  factory ConnectHello.fromPayload(Map<String, dynamic> json) {
    final deviceId = _requireString(json, 'deviceId');
    final deviceName = json['deviceName'] as String? ?? 'Device';
    final hasCapabilitiesField = json.containsKey('capabilities');
    final capabilities = (json['capabilities'] as List?)
        ?.whereType<String>()
        .toList(growable: false);
    return ConnectHello(
      deviceId: deviceId,
      deviceName: deviceName,
      deviceType: ConnectDeviceType.parse(json['deviceType'] as String?),
      token: (json['token'] as String?)?.trim().isEmpty ?? true
          ? null
          : (json['token'] as String).trim(),
      capabilities: hasCapabilitiesField
          ? (capabilities ?? <String>[])
          : ConnectCapabilities.legacy,
    );
  }
}

/// Host → client: the token is missing/revoked/expired, enter the code.
class ConnectPairRequired extends ConnectMessage {
  const ConnectPairRequired({
    this.codeLength = 6,
    this.ttlSeconds = 300,
    this.maxAttempts = 5,
    this.reason,
    this.attemptsRemaining,
  });

  static const typeName = 'pairRequired';

  final int codeLength;
  final int ttlSeconds;
  final int maxAttempts;
  final String? reason;
  final int? attemptsRemaining;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'codeLength': codeLength,
    'ttlSeconds': ttlSeconds,
    'maxAttempts': maxAttempts,
    if (reason != null) 'reason': reason,
    if (attemptsRemaining != null) 'attemptsRemaining': attemptsRemaining,
  };

  factory ConnectPairRequired.fromPayload(Map<String, dynamic> json) {
    return ConnectPairRequired(
      codeLength: _int(json, 'codeLength', 6),
      ttlSeconds: _int(json, 'ttlSeconds', 300),
      maxAttempts: _int(json, 'maxAttempts', 5),
      reason: json['reason'] as String?,
      attemptsRemaining: (json['attemptsRemaining'] as num?)?.toInt(),
    );
  }
}

class ConnectPairRequest extends ConnectMessage {
  const ConnectPairRequest({
    required this.code,
    required this.deviceId,
    required this.deviceName,
    required this.deviceType,
  });

  static const typeName = 'pair';

  final String code;
  final String deviceId;
  final String deviceName;
  final ConnectDeviceType deviceType;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'code': code,
    'deviceId': deviceId,
    'deviceName': deviceName,
    'deviceType': deviceType.name,
  };

  factory ConnectPairRequest.fromPayload(Map<String, dynamic> json) {
    return ConnectPairRequest(
      code: _requireString(json, 'code'),
      deviceId: _requireString(json, 'deviceId'),
      deviceName: json['deviceName'] as String? ?? 'Device',
      deviceType: ConnectDeviceType.parse(json['deviceType'] as String?),
    );
  }
}

/// Host → client: pairing succeeded; [token] is the long-lived bearer.
class ConnectPaired extends ConnectMessage {
  const ConnectPaired({
    required this.token,
    required this.hostId,
    required this.hostName,
  });

  static const typeName = 'paired';

  final String token;
  final String hostId;
  final String hostName;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'token': token,
    'hostId': hostId,
    'hostName': hostName,
  };

  factory ConnectPaired.fromPayload(Map<String, dynamic> json) {
    return ConnectPaired(
      token: _requireString(json, 'token'),
      hostId: _requireString(json, 'hostId'),
      hostName: json['hostName'] as String? ?? 'PC',
    );
  }
}

/// Host → client: authenticated; carries the first playback snapshot.
class ConnectWelcome extends ConnectMessage {
  const ConnectWelcome({
    required this.hostId,
    required this.hostName,
    this.capabilities = ConnectCapabilities.all,
    this.playback = ConnectPlaybackSnapshot.idle,
  });

  static const typeName = 'welcome';

  final String hostId;
  final String hostName;
  final List<String> capabilities;
  final ConnectPlaybackSnapshot playback;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'hostId': hostId,
    'hostName': hostName,
    'capabilities': capabilities,
    'playback': playback.toJson(),
  };

  factory ConnectWelcome.fromPayload(Map<String, dynamic> json) {
    final hasCapabilitiesField = json.containsKey('capabilities');
    final capabilities = (json['capabilities'] as List?)
        ?.whereType<String>()
        .toList(growable: false);
    return ConnectWelcome(
      hostId: _requireString(json, 'hostId'),
      hostName: json['hostName'] as String? ?? 'PC',
      capabilities: hasCapabilitiesField
          ? (capabilities ?? <String>[])
          : ConnectCapabilities.legacy,
      playback: ConnectPlaybackSnapshot.fromJson(_map(json['playback'])),
    );
  }
}

enum ConnectCommandAction {
  play,
  pause,
  seek,
  next,
  previous;

  static ConnectCommandAction parse(String raw) {
    return ConnectCommandAction.values.asNameMap()[raw] ??
        (throw ConnectProtocolException('Unknown Connect command "$raw".'));
  }
}

class ConnectCommand extends ConnectMessage {
  const ConnectCommand({required this.action, this.positionMs});

  static const typeName = 'command';

  final ConnectCommandAction action;

  /// Required for [ConnectCommandAction.seek].
  final int? positionMs;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'action': action.name,
    if (positionMs != null) 'positionMs': positionMs,
  };

  factory ConnectCommand.fromPayload(Map<String, dynamic> json) {
    final action = ConnectCommandAction.parse(_requireString(json, 'action'));
    if (action == ConnectCommandAction.seek) {
      return ConnectCommand(
        action: action,
        positionMs: _int(json, 'positionMs', -1),
      );
    }
    return ConnectCommand(action: action);
  }
}

/// Client → host: resolve and start this YouTube item on the desktop.
///
/// The metadata is a hint so the host can show a title while yt-dlp runs.
class ConnectPlayOnline extends ConnectMessage {
  const ConnectPlayOnline({
    required this.videoId,
    this.quality = 'balanced128',
    this.title = '',
    this.uploader = '',
    this.durationMs = 0,
    this.thumbnailUrl,
  });

  static const typeName = 'playOnline';

  final String videoId;
  final String quality;
  final String title;
  final String uploader;
  final int durationMs;
  final String? thumbnailUrl;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'videoId': videoId,
    'quality': quality,
    'title': title,
    'uploader': uploader,
    'durationMs': durationMs,
    if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
  };

  factory ConnectPlayOnline.fromPayload(Map<String, dynamic> json) {
    return ConnectPlayOnline(
      videoId: _requireString(json, 'videoId'),
      quality: json['quality'] as String? ?? 'balanced128',
      title: json['title'] as String? ?? '',
      uploader: json['uploader'] as String? ?? '',
      durationMs: _int(json, 'durationMs', 0),
      thumbnailUrl: json['thumbnailUrl'] as String?,
    );
  }
}

/// Client → host: play a track on the host from any source.
///
/// [trackRef] is a JSON map identifying the track. Supported kinds:
/// - `local`: `id` = host library track id (int). Host resolves via drift DB →
///   `/media/<token>/<id>` URL.
/// - `youtube`: `id` = YouTube videoId. Host uses existing yt-dlp path.
/// - `spotify`: `id` = Spotify track id. Returns notSupported for v1.
/// - `url`: `id` = direct HTTP audio URL.
class ConnectPlayTrack extends ConnectMessage {
  const ConnectPlayTrack({
    required this.trackRef,
    this.quality = 'balanced128',
  });

  static const typeName = 'playTrack';

  final Map<String, dynamic> trackRef;
  final String quality;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'trackRef': trackRef,
    'quality': quality,
  };

  factory ConnectPlayTrack.fromPayload(Map<String, dynamic> json) {
    final trackRefRaw = json['trackRef'];
    final trackRef = trackRefRaw is Map
        ? trackRefRaw.cast<String, dynamic>()
        : <String, dynamic>{};
    return ConnectPlayTrack(
      trackRef: trackRef,
      quality: json['quality'] as String? ?? 'balanced128',
    );
  }
}

/// Bidirectional: open a track detail page on the target device.
///
/// - Phone → host: open track detail on PC (`trackRef` identifies PC library track).
/// - Host → phone: open track detail on phone (`trackRef` identifies phone library track).
class ConnectOpenTrack extends ConnectMessage {
  const ConnectOpenTrack({
    required this.trackRef,
    required this.target, // 'host' | 'client'
  });

  static const typeName = 'openTrack';

  final Map<String, dynamic> trackRef;
  final String target;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {'trackRef': trackRef, 'target': target};

  factory ConnectOpenTrack.fromPayload(Map<String, dynamic> json) {
    final trackRefRaw = json['trackRef'];
    final trackRef = trackRefRaw is Map
        ? trackRefRaw.cast<String, dynamic>()
        : <String, dynamic>{};
    final target = json['target'] as String? ?? 'host';
    return ConnectOpenTrack(trackRef: trackRef, target: target);
  }
}

/// Host → client: full playback snapshot, broadcast on change and on a tick.
class ConnectState extends ConnectMessage {
  const ConnectState({required this.stateSeq, required this.playback});

  static const typeName = 'state';

  /// Monotonic per host. Clients ignore snapshots older than the last applied
  /// one, which makes reordered/late ticks harmless.
  final int stateSeq;
  final ConnectPlaybackSnapshot playback;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'stateSeq': stateSeq,
    'playback': playback.toJson(),
  };

  factory ConnectState.fromPayload(Map<String, dynamic> json) {
    return ConnectState(
      stateSeq: _int(json, 'stateSeq', 0),
      playback: ConnectPlaybackSnapshot.fromJson(_map(json['playback'])),
    );
  }
}

/// Client → host: delegate one extraction to the desktop's yt-dlp.
class ConnectResolve extends ConnectMessage {
  const ConnectResolve({
    required this.requestId,
    required this.videoId,
    this.quality = 'balanced128',
  });

  static const typeName = 'resolve';

  final String requestId;
  final String videoId;
  final String quality;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'requestId': requestId,
    'videoId': videoId,
    'quality': quality,
  };

  factory ConnectResolve.fromPayload(Map<String, dynamic> json) {
    return ConnectResolve(
      requestId: _requireString(json, 'requestId'),
      videoId: _requireString(json, 'videoId'),
      quality: json['quality'] as String? ?? 'balanced128',
    );
  }
}

class ConnectResolved extends ConnectMessage {
  const ConnectResolved({required this.requestId, this.resolution, this.error});

  static const typeName = 'resolved';

  final String requestId;
  final ConnectMediaResolution? resolution;
  final String? error;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'requestId': requestId,
    if (resolution != null) 'resolution': resolution!.toJson(),
    if (error != null) 'error': error,
  };

  factory ConnectResolved.fromPayload(Map<String, dynamic> json) {
    final resolution = json['resolution'];
    return ConnectResolved(
      requestId: _requireString(json, 'requestId'),
      resolution: resolution is Map
          ? ConnectMediaResolution.fromJson(resolution.cast<String, dynamic>())
          : null,
      error: json['error'] as String?,
    );
  }
}

class ConnectError extends ConnectMessage {
  const ConnectError({
    required this.code,
    required this.message,
    this.requestId,
  });

  static const typeName = 'error';

  final String code;
  final String message;
  final String? requestId;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'code': code,
    'message': message,
    if (requestId != null) 'requestId': requestId,
  };

  factory ConnectError.fromPayload(Map<String, dynamic> json) {
    return ConnectError(
      code: json['code'] as String? ?? 'error',
      message: json['message'] as String? ?? 'Connect error.',
      requestId: json['requestId'] as String?,
    );
  }
}

class ConnectPing extends ConnectMessage {
  const ConnectPing({required this.sentAtMs});

  static const typeName = 'ping';

  final int sentAtMs;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {'sentAtMs': sentAtMs};

  factory ConnectPing.fromPayload(Map<String, dynamic> json) {
    return ConnectPing(sentAtMs: _int(json, 'sentAtMs', 0));
  }
}

class ConnectPong extends ConnectMessage {
  const ConnectPong({required this.sentAtMs, this.serverTimeMs});

  static const typeName = 'pong';

  final int sentAtMs;

  /// Host wall clock (ms since epoch) when the pong was built. Guests use it
  /// to estimate clock offset. Null from older peers that don't send it.
  final int? serverTimeMs;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'sentAtMs': sentAtMs,
    if (serverTimeMs != null) 'serverTimeMs': serverTimeMs,
  };

  factory ConnectPong.fromPayload(Map<String, dynamic> json) {
    return ConnectPong(
      sentAtMs: _lenientInt(json['sentAtMs'], 0),
      serverTimeMs: _lenientIntOrNull(json['serverTimeMs']),
    );
  }
}

/// Client → host: request a page of the host's library.
class ConnectLibraryPage extends ConnectMessage {
  const ConnectLibraryPage({
    required this.requestId,
    this.cursor,
    this.limit = 100,
    this.query = '',
  });

  static const typeName = 'libraryPage';

  final String requestId;
  final String? cursor;
  final int limit;
  final String query;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'requestId': requestId,
    if (cursor != null) 'cursor': cursor,
    'limit': limit,
    'query': query,
  };

  factory ConnectLibraryPage.fromPayload(Map<String, dynamic> json) {
    return ConnectLibraryPage(
      requestId: _requireString(json, 'requestId'),
      cursor: _lenientStringOrNull(json['cursor']),
      limit: _lenientInt(json['limit'], 100),
      query: _lenientString(json['query']),
    );
  }
}

/// Host → client: a page of library items.
class ConnectLibraryPageResult extends ConnectMessage {
  const ConnectLibraryPageResult({
    required this.requestId,
    required this.total,
    this.nextCursor,
    required this.items,
  });

  static const typeName = 'libraryPageResult';

  final String requestId;
  final int total;
  final String? nextCursor;
  final List<ConnectLibraryItem> items;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'requestId': requestId,
    'total': total,
    if (nextCursor != null) 'nextCursor': nextCursor,
    'items': items.map((item) => item.toJson()).toList(growable: false),
  };

  factory ConnectLibraryPageResult.fromPayload(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final itemsList = rawItems is List ? rawItems : const <Object?>[];
    final items = itemsList
        .whereType<Map>()
        .map((m) => ConnectLibraryItem.fromJson(m.cast<String, dynamic>()))
        .toList(growable: false);
    return ConnectLibraryPageResult(
      requestId: _lenientString(json['requestId']),
      total: _lenientInt(json['total']),
      nextCursor: _lenientStringOrNull(json['nextCursor']),
      items: items,
    );
  }
}

/// One library item returned by [ConnectLibraryPageResult].
/// Never includes file paths — only metadata the client needs to display and play.
class ConnectLibraryItem {
  const ConnectLibraryItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.sizeBytes,
    required this.mimeType,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final int sizeBytes;
  final String mimeType;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'durationMs': durationMs,
    'sizeBytes': sizeBytes,
    'mimeType': mimeType,
  };

  factory ConnectLibraryItem.fromJson(Map<String, dynamic> json) {
    return ConnectLibraryItem(
      id: _lenientInt(json['id']),
      title: _lenientString(json['title']),
      artist: _lenientString(json['artist']),
      album: _lenientString(json['album']),
      durationMs: _lenientInt(json['durationMs']),
      sizeBytes: _lenientInt(json['sizeBytes']),
      mimeType: _lenientString(json['mimeType'], 'audio/mpeg'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectLibraryItem &&
      other.id == id &&
      other.title == title &&
      other.artist == artist &&
      other.album == album &&
      other.durationMs == durationMs &&
      other.sizeBytes == sizeBytes &&
      other.mimeType == mimeType;

  @override
  int get hashCode =>
      Object.hash(id, title, artist, album, durationMs, sizeBytes, mimeType);
}

/// Client → host: ask the paired host to identify the music in [audio].
///
/// [id] correlates the reply; the client ignores replies with an unknown id.
/// A missing [id] is malformed and throws [ConnectProtocolException];
/// wrong-typed optional fields fall back to their defaults.
class ConnectRecognize extends ConnectMessage {
  const ConnectRecognize({
    required this.id,
    this.format = 'pcm16',
    this.sampleRate = 16000,
    this.durationMs = 0,
    this.audio = '',
  });

  static const typeName = 'recognize';

  final String id;
  final String format;
  final int sampleRate;
  final int durationMs;
  final String audio;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'id': id,
    'format': format,
    'sampleRate': sampleRate,
    'durationMs': durationMs,
    'audio': audio,
  };

  factory ConnectRecognize.fromPayload(Map<String, dynamic> json) {
    return ConnectRecognize(
      id: _requireString(json, 'id'),
      format: _lenientString(json['format'], 'pcm16'),
      sampleRate: _lenientInt(json['sampleRate'], 16000),
      durationMs: _lenientInt(json['durationMs'], 0),
      audio: _lenientString(json['audio'], ''),
    );
  }
}

/// Host → client: a recognition match. Never throws on a malformed payload —
/// every field is decoded leniently to a safe default.
class ConnectRecognized extends ConnectMessage {
  const ConnectRecognized({
    required this.id,
    this.key = '',
    this.title = '',
    this.artist = '',
    this.album = '',
    this.artworkUrl,
    this.score = 0,
    this.matchedTrackId,
    this.youtubeVideoId,
  });

  static const typeName = 'recognized';

  final String id;
  final String key;
  final String title;
  final String artist;
  final String album;
  final String? artworkUrl;
  final double score;
  final int? matchedTrackId;

  /// YouTube video Shazam matched to this track, when it has one.
  final String? youtubeVideoId;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'id': id,
    'key': key,
    'title': title,
    'artist': artist,
    'album': album,
    if (artworkUrl != null) 'artworkUrl': artworkUrl,
    'score': score,
    if (matchedTrackId != null) 'matchedTrackId': matchedTrackId,
    if (youtubeVideoId != null) 'youtubeVideoId': youtubeVideoId,
  };

  factory ConnectRecognized.fromPayload(Map<String, dynamic> json) {
    return ConnectRecognized(
      id: _lenientString(json['id']),
      key: _lenientString(json['key']),
      title: _lenientString(json['title']),
      artist: _lenientString(json['artist']),
      album: _lenientString(json['album']),
      artworkUrl: _lenientStringOrNull(json['artworkUrl']),
      score: _lenientDouble(json['score']),
      matchedTrackId: _lenientIntOrNull(json['matchedTrackId']),
      youtubeVideoId: _lenientStringOrNull(json['youtubeVideoId']),
    );
  }
}

/// Host → client: recognition failed. Never throws on a malformed payload.
class ConnectRecognizeFailed extends ConnectMessage {
  const ConnectRecognizeFailed({
    required this.id,
    this.code = 'upstream',
    this.message = '',
  });

  static const typeName = 'recognizeFailed';

  /// Failure codes, mirroring [RecognitionFailure] codes on the host.
  static const noMatch = 'noMatch';
  static const lowScore = 'lowScore';
  static const notAllowed = 'notAllowed';
  static const unavailable = 'unavailable';
  static const busy = 'busy';
  static const tooLarge = 'tooLarge';
  static const timeout = 'timeout';
  static const upstream = 'upstream';

  final String id;
  final String code;
  final String message;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'id': id,
    'code': code,
    'message': message,
  };

  factory ConnectRecognizeFailed.fromPayload(Map<String, dynamic> json) {
    return ConnectRecognizeFailed(
      id: _lenientString(json['id']),
      code: _lenientString(json['code'], 'upstream'),
      message: _lenientString(json['message']),
    );
  }
}

/// Host → client: playTrack request failed.
class ConnectPlayTrackFailed extends ConnectMessage {
  const ConnectPlayTrackFailed({
    required this.requestId,
    required this.code,
    this.message = '',
  });

  static const typeName = 'playTrackFailed';

  /// Failure codes.
  static const notSupported = 'notSupported';
  static const notFound = 'notFound';
  static const unavailable = 'unavailable';

  final String requestId;
  final String code;
  final String message;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'requestId': requestId,
    'code': code,
    'message': message,
  };

  factory ConnectPlayTrackFailed.fromPayload(Map<String, dynamic> json) {
    return ConnectPlayTrackFailed(
      requestId: _lenientString(json['requestId']),
      code: _lenientString(json['code'], 'unavailable'),
      message: _lenientString(json['message']),
    );
  }
}

/// Host → client: media access grant for the /media/ endpoint.
///
/// Sent once per connection after welcome. Token is 256-bit base64url,
/// bound to this peer, valid for up to 12 hours. Malformed payloads
/// decode to safe defaults (empty token, 0 expiry) without throwing.
class ConnectMediaGrant extends ConnectMessage {
  const ConnectMediaGrant({required this.token, required this.expiresAtMs});

  static const typeName = 'mediaGrant';

  /// 256-bit base64url token (43 chars, no padding).
  final String token;

  /// Expiry as milliseconds since epoch (UTC).
  final int expiresAtMs;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'token': token,
    'expiresAtMs': expiresAtMs,
  };

  factory ConnectMediaGrant.fromPayload(Map<String, dynamic> json) {
    return ConnectMediaGrant(
      token: _lenientString(json['token']),
      expiresAtMs: _lenientInt(json['expiresAtMs']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectMediaGrant &&
      other.token == token &&
      other.expiresAtMs == expiresAtMs;

  @override
  int get hashCode => Object.hash(token, expiresAtMs);

  @override
  String toString() =>
      'ConnectMediaGrant(token: ***, expiresAtMs: $expiresAtMs)';
}

/// One track announced in a room state frame. `local.id` is the host library
/// track id (decimal string); `youtube.id` is the videoId. Never a file path.
class RoomTrack {
  const RoomTrack({
    required this.source,
    required this.id,
    required this.title,
    required this.artist,
    required this.durationMs,
    this.artUrl,
    this.streamUrl,
    this.streamHeaders,
  });

  /// `'local'` or `'youtube'` in v1.
  final String source;
  final String id;
  final String title;
  final String artist;
  final int durationMs;
  final String? artUrl;

  /// The host's already-resolved audio URL for a YouTube track.
  ///
  /// Only filled for LAN room welcome/state frames so a phone joining
  /// mid-song does not repeat the extraction and can start immediately.
  /// Online relay frames deliberately omit it (signed URLs never go through
  /// Supabase; remote guests resolve on their own device).
  final String? streamUrl;

  /// Optional headers that belong to [streamUrl].
  final Map<String, String>? streamHeaders;

  Map<String, dynamic> toJson() => {
    'source': source,
    'id': id,
    'title': title,
    'artist': artist,
    'durationMs': durationMs,
    if (artUrl != null) 'artUrl': artUrl,
    if (streamUrl != null && streamUrl!.isNotEmpty) 'streamUrl': streamUrl,
    if (streamHeaders != null && streamHeaders!.isNotEmpty)
      'streamHeaders': streamHeaders,
  };

  factory RoomTrack.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['streamHeaders'];
    final headers = rawHeaders is Map
        ? <String, String>{
            for (final entry in rawHeaders.entries)
              if (entry.key != null && entry.value != null)
                entry.key.toString(): entry.value.toString(),
          }
        : null;
    return RoomTrack(
      source: _lenientString(json['source'], 'local'),
      id: _lenientString(json['id']),
      title: _lenientString(json['title']),
      artist: _lenientString(json['artist']),
      durationMs: _lenientInt(json['durationMs']),
      artUrl: _lenientStringOrNull(json['artUrl']),
      streamUrl: _lenientStringOrNull(json['streamUrl']),
      streamHeaders: headers == null || headers.isEmpty ? null : headers,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoomTrack &&
      other.source == source &&
      other.id == id &&
      other.title == title &&
      other.artist == artist &&
      other.durationMs == durationMs &&
      other.artUrl == artUrl &&
      other.streamUrl == streamUrl &&
      _roomStreamHeadersEqual(other.streamHeaders, streamHeaders);

  @override
  int get hashCode => Object.hash(
    source,
    id,
    title,
    artist,
    durationMs,
    artUrl,
    streamUrl,
    streamHeaders == null
        ? 0
        : Object.hashAllUnordered(
            streamHeaders!.entries.map((e) => Object.hash(e.key, e.value)),
          ),
  );
}

bool _roomStreamHeadersEqual(Map<String, String>? a, Map<String, String>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

/// One listener in a room.
class RoomListener {
  const RoomListener({
    required this.id,
    required this.name,
    required this.isHost,
  });

  final String id;
  final String name;
  final bool isHost;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'isHost': isHost};

  factory RoomListener.fromJson(Map<String, dynamic> json) {
    return RoomListener(
      id: _lenientString(json['id']),
      name: _lenientString(json['name'], 'Listener'),
      isHost: json['isHost'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoomListener &&
      other.id == id &&
      other.name == name &&
      other.isHost == isHost;

  @override
  int get hashCode => Object.hash(id, name, isHost);
}

/// One room playback snapshot, embedded in `roomWelcome` and `roomState`.
///
/// `serverTimeMs` is the host wall clock when the snapshot was built and
/// `positionMs` is the playhead at that instant. While playing, the guest
/// target position at guest-local time `t` is
/// `positionMs + ((t + offsetMs) - serverTimeMs)`.
class RoomState {
  const RoomState({
    required this.roomId,
    required this.seq,
    required this.serverTimeMs,
    required this.playing,
    required this.positionMs,
    required this.durationMs,
    this.track,
    required this.listeners,
  });

  final String roomId;
  final int seq;
  final int serverTimeMs;
  final bool playing;
  final int positionMs;
  final int durationMs;
  final RoomTrack? track;
  final List<RoomListener> listeners;

  Map<String, dynamic> toJson() => {
    'roomId': roomId,
    'seq': seq,
    'serverTimeMs': serverTimeMs,
    'playing': playing,
    'positionMs': positionMs,
    'durationMs': durationMs,
    if (track != null) 'track': track!.toJson(),
    'listeners': listeners.map((l) => l.toJson()).toList(growable: false),
  };

  factory RoomState.fromJson(Map<String, dynamic> json) {
    return RoomState(
      roomId: _lenientString(json['roomId']),
      seq: _lenientInt(json['seq']),
      serverTimeMs: _lenientInt(json['serverTimeMs']),
      playing: json['playing'] as bool? ?? false,
      positionMs: _lenientInt(json['positionMs']),
      durationMs: _lenientInt(json['durationMs']),
      track: json['track'] is Map
          ? RoomTrack.fromJson(json['track'].cast<String, dynamic>())
          : null,
      listeners:
          (json['listeners'] as List?)
              ?.whereType<Map>()
              .map((m) => RoomListener.fromJson(m.cast<String, dynamic>()))
              .toList(growable: false) ??
          const <RoomListener>[],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoomState &&
      other.roomId == roomId &&
      other.seq == seq &&
      other.serverTimeMs == serverTimeMs &&
      other.playing == playing &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.track == track &&
      _listenersEqual(other.listeners, listeners);

  @override
  int get hashCode => Object.hash(
    roomId,
    seq,
    serverTimeMs,
    playing,
    positionMs,
    durationMs,
    track,
    listeners,
  );
}

bool _listenersEqual(List<RoomListener> a, List<RoomListener> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Client → host: join a room by code. Sent over a fresh LAN WS (or the relay
/// in L3) after `hello`.
class ConnectRoomJoin extends ConnectMessage {
  const ConnectRoomJoin({required this.code, required this.displayName});

  static const typeName = 'roomJoin';

  /// The 6-character room code, case-insensitive.
  final String code;
  final String displayName;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'code': code,
    'displayName': displayName,
  };

  factory ConnectRoomJoin.fromPayload(Map<String, dynamic> json) {
    return ConnectRoomJoin(
      code: _lenientString(json['code']),
      displayName: _lenientString(json['displayName'], 'Listener'),
    );
  }
}

/// Host → client: accepts a room join and carries the first snapshot.
class ConnectRoomWelcome extends ConnectMessage {
  const ConnectRoomWelcome({
    required this.roomId,
    required this.code,
    required this.hostName,
    required this.role, // 'host' | 'guest'
    required this.listeners,
    required this.state,
  });

  static const typeName = 'roomWelcome';

  final String roomId;
  final String code;
  final String hostName;
  final String role;
  final List<RoomListener> listeners;
  final RoomState state;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'roomId': roomId,
    'code': code,
    'hostName': hostName,
    'role': role,
    'listeners': listeners.map((l) => l.toJson()).toList(growable: false),
    'state': state.toJson(),
  };

  factory ConnectRoomWelcome.fromPayload(Map<String, dynamic> json) {
    return ConnectRoomWelcome(
      roomId: _lenientString(json['roomId']),
      code: _lenientString(json['code']),
      hostName: _lenientString(json['hostName'], 'Host'),
      role: _lenientString(json['role'], 'guest'),
      listeners:
          (json['listeners'] as List?)
              ?.whereType<Map>()
              .map((m) => RoomListener.fromJson(m.cast<String, dynamic>()))
              .toList(growable: false) ??
          const <RoomListener>[],
      state: RoomState.fromJson(_map(json['state'])),
    );
  }
}

/// Host → client: the current room snapshot, broadcast on a tick and
/// immediately on play/pause/seek/track/listener change.
class ConnectRoomState extends ConnectMessage {
  const ConnectRoomState({
    required this.roomId,
    required this.seq,
    required this.serverTimeMs,
    required this.playing,
    required this.positionMs,
    required this.durationMs,
    this.track,
    required this.listeners,
  });

  static const typeName = 'roomState';

  final String roomId;
  final int seq;
  final int serverTimeMs;
  final bool playing;
  final int positionMs;
  final int durationMs;
  final RoomTrack? track;
  final List<RoomListener> listeners;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'roomId': roomId,
    'seq': seq,
    'serverTimeMs': serverTimeMs,
    'playing': playing,
    'positionMs': positionMs,
    'durationMs': durationMs,
    if (track != null) 'track': track!.toJson(),
    'listeners': listeners.map((l) => l.toJson()).toList(growable: false),
  };

  factory ConnectRoomState.fromPayload(Map<String, dynamic> json) {
    return ConnectRoomState(
      roomId: _lenientString(json['roomId']),
      seq: _lenientInt(json['seq']),
      serverTimeMs: _lenientInt(json['serverTimeMs']),
      playing: json['playing'] as bool? ?? false,
      positionMs: _lenientInt(json['positionMs']),
      durationMs: _lenientInt(json['durationMs']),
      track: json['track'] is Map
          ? RoomTrack.fromJson(json['track'].cast<String, dynamic>())
          : null,
      listeners:
          (json['listeners'] as List?)
              ?.whereType<Map>()
              .map((m) => RoomListener.fromJson(m.cast<String, dynamic>()))
              .toList(growable: false) ??
          const <RoomListener>[],
    );
  }
}

/// Host → client: the room has ended. `reason` is `ended`, `kicked`,
/// `expired` or `hostLeft`.
class ConnectRoomClosed extends ConnectMessage {
  const ConnectRoomClosed({required this.reason});

  static const typeName = 'roomClosed';

  /// `ended`, `kicked`, `expired` or `hostLeft`.
  final String reason;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {'reason': reason};

  factory ConnectRoomClosed.fromPayload(Map<String, dynamic> json) {
    return ConnectRoomClosed(reason: _lenientString(json['reason'], 'ended'));
  }
}

/// Client → host: leave the room. Sent by a room guest to disconnect cleanly.
class ConnectRoomLeave extends ConnectMessage {
  const ConnectRoomLeave();

  static const typeName = 'roomLeave';

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => const <String, dynamic>{};

  factory ConnectRoomLeave.fromPayload(Map<String, dynamic> json) =>
      ConnectRoomLeave();
}

/// Client → host: discovery probe over the Connect WebSocket on port 8787.
///
/// Used when UDP broadcast is blocked (e.g. mobile hotspot AP isolation).
/// The host replies with [ConnectDiscoveryResponse] if a live room is open,
/// then closes the session.
class ConnectDiscoveryProbe extends ConnectMessage {
  const ConnectDiscoveryProbe({this.code});

  static const typeName = 'discoveryProbe';

  /// Optional room code to probe. Null = wildcard probe for any open room.
  final String? code;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    if (code != null) 'code': code,
  };

  factory ConnectDiscoveryProbe.fromPayload(Map<String, dynamic> json) {
    return ConnectDiscoveryProbe(
      code: _lenientStringOrNull(json['code']),
    );
  }
}

/// Host → client: discovery response carrying the open live room's info.
class ConnectDiscoveryResponse extends ConnectMessage {
  const ConnectDiscoveryResponse({
    required this.roomId,
    required this.code,
    required this.hostName,
    required this.port,
    this.nowPlaying,
    this.onlineRoomId,
    this.listeners = const [],
  });

  static const typeName = 'discoveryResponse';

  /// Stable room id (opaque; never the code).
  final String roomId;

  /// The current 6-character invite code carried by discovery/QR.
  final String code;

  /// Human-readable host name advertised in discovery responses.
  final String hostName;

  /// LAN port the host listens on for room guest WebSockets.
  final int port;

  /// Currently playing track title, if any.
  final String? nowPlaying;

  /// The host's Supabase online-room id when "Allow remote friends" is on.
  ///
  /// Guests on the same Wi-Fi use this to match a "Live now" row to this LAN
  /// room and join over LAN, where host-local files are streamable.
  final String? onlineRoomId;

  /// Host first, then joined guests.
  final List<RoomListener> listeners;

  @override
  String get type => typeName;

  @override
  Map<String, dynamic> get payload => {
    'roomId': roomId,
    'code': code,
    'hostName': hostName,
    'port': port,
    if (nowPlaying != null) 'nowPlaying': nowPlaying,
    if (onlineRoomId != null && onlineRoomId!.isNotEmpty)
      'onlineRoomId': onlineRoomId,
    'listeners': listeners.map((l) => l.toJson()).toList(growable: false),
  };

  factory ConnectDiscoveryResponse.fromPayload(Map<String, dynamic> json) {
    return ConnectDiscoveryResponse(
      roomId: _lenientString(json['roomId']),
      code: _lenientString(json['code']),
      hostName: _lenientString(json['hostName'], 'Host'),
      port: _int(json, 'port', 8787),
      nowPlaying: _lenientStringOrNull(json['nowPlaying']),
      onlineRoomId: _lenientStringOrNull(json['onlineRoomId']),
      listeners:
          (json['listeners'] as List?)
              ?.whereType<Map>()
              .map((m) => RoomListener.fromJson(m.cast<String, dynamic>()))
              .toList(growable: false) ??
          const <RoomListener>[],
    );
  }
}

/// A newer peer sent a type this build does not know. Services ignore it.
class ConnectUnknown extends ConnectMessage {
  const ConnectUnknown(this.type, this.payload);

  @override
  final String type;

  @override
  final Map<String, dynamic> payload;

  @override
  String toString() => 'ConnectUnknown($type)';
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String && value.isNotEmpty) return value;
  throw ConnectProtocolException('Missing "$key".');
}

int _int(Map<String, dynamic> json, String key, int fallback) {
  return (json[key] as num?)?.toInt() ?? fallback;
}

/// Never throws on a wrong-typed field. Numeric strings are accepted because
/// a peer may serialise numbers loosely.
int _lenientInt(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

/// Never throws on a wrong-typed field.
String _lenientString(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

/// Never throws on a wrong-typed field; empty strings count as absent.
String? _lenientStringOrNull(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

Map<String, dynamic> _map(Object? raw) {
  return raw is Map ? raw.cast<String, dynamic>() : <String, dynamic>{};
}

/// Never throws on a wrong-typed field. Numeric strings are accepted because
/// a peer may serialise numbers loosely.
double _lenientDouble(Object? value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

/// Never throws; [num] and numeric strings are accepted, anything else is null.
int? _lenientIntOrNull(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
