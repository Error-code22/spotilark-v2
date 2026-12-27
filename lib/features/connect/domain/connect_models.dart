/// Data shared by the Connect protocol, services and UI.
///
/// Everything here is plain Dart: no Flutter, no sockets. The protocol codec
/// lives in `connect_protocol.dart`; transport code only moves JSON maps.
library;

import 'dart:convert';

import 'connect_relay_models.dart';

/// Whether a phone-initiated "play on PC" handoff has been confirmed by the
/// host's playback snapshot.
enum ConnectHandoffStatus { idle, playingOnPc }

/// What kind of device is on the other end.
enum ConnectDeviceType {
  mobile,
  desktop;

  static ConnectDeviceType parse(String? raw) {
    return ConnectDeviceType.values.asNameMap()[raw] ??
        ConnectDeviceType.mobile;
  }
}

/// Stable identity this device presents to the other side.
class ConnectIdentity {
  const ConnectIdentity({
    required this.deviceId,
    required this.deviceName,
    required this.deviceType,
  });

  final String deviceId;
  final String deviceName;
  final ConnectDeviceType deviceType;
}

/// Default LAN port. The old app used 8787; keeping it makes documentation
/// and firewall expectations familiar.
const int connectDefaultPort = 8787;

/// Pairing codes are short-lived and single-use: a successful pairing
/// immediately replaces the code shown on the host.
const Duration connectPairingCodeTtl = Duration(minutes: 5);
const int connectPairingCodeLength = 6;
const int connectMaxPairingAttempts = 5;

/// Progress of a "Play on PC" request, for the host's own UI to toast.
enum ConnectHostNoticeKind { received, working, playing, failed }

/// One host-side "Play on PC" progress message.
///
/// The phone gets its own feedback over the protocol; this is only for the
/// person standing at the PC, so they can see that the request arrived and
/// whether it is still fetching or already playing.
class ConnectHostNotice {
  const ConnectHostNotice({required this.kind, required this.message});

  final ConnectHostNoticeKind kind;
  final String message;

  bool get isError => kind == ConnectHostNoticeKind.failed;
}

/// A paired phone, as stored on the host.
class ConnectPairedDevice {
  const ConnectPairedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.token,
    required this.pairedAt,
    this.viaRelay = false,
  });

  final String deviceId;
  final String deviceName;

  /// LAN bearer token. Stored as-is for v1; the LAN transport is plaintext
  /// WebSocket/TCP. Empty for a phone that has only ever paired over the relay.
  final String token;
  final DateTime pairedAt;

  /// Whether this device joined through the account relay (possibly as well as
  /// the LAN). Relay members carry no per-device secret: membership is checked
  /// by the database.
  final bool viaRelay;

  ConnectPairedDevice copyWith({
    String? deviceId,
    String? deviceName,
    String? token,
    DateTime? pairedAt,
    bool? viaRelay,
  }) {
    return ConnectPairedDevice(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      token: token ?? this.token,
      pairedAt: pairedAt ?? this.pairedAt,
      viaRelay: viaRelay ?? this.viaRelay,
    );
  }

  Map<String, dynamic> toJson() => {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'token': token,
    'pairedAt': pairedAt.toIso8601String(),
    'viaRelay': viaRelay,
  };

  factory ConnectPairedDevice.fromJson(Map<String, dynamic> json) {
    return ConnectPairedDevice(
      deviceId: json['deviceId'] as String? ?? '',
      deviceName: json['deviceName'] as String? ?? 'Device',
      token: json['token'] as String? ?? '',
      pairedAt:
          DateTime.tryParse(json['pairedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      viaRelay: json['viaRelay'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectPairedDevice &&
      other.deviceId == deviceId &&
      other.deviceName == deviceName &&
      other.token == token &&
      other.pairedAt == pairedAt &&
      other.viaRelay == viaRelay;

  @override
  int get hashCode =>
      Object.hash(deviceId, deviceName, token, pairedAt, viaRelay);
}

/// The host this device is paired with, as stored on the client.
class ConnectClientPairing {
  const ConnectClientPairing({
    required this.hostId,
    required this.hostName,
    required this.hostAddress,
    required this.port,
    required this.token,
    required this.pairedAt,
    this.relay,
    this.accountId,
  });

  final String hostId;
  final String hostName;
  final String hostAddress;
  final int port;

  /// LAN bearer token. Empty when this phone only ever paired over the relay.
  final String token;
  final DateTime pairedAt;

  /// Relay channel to fall back to when the LAN address is unreachable.
  final ConnectRelayChannel? relay;

  /// Account that owns [relay], so a different account cannot silently reuse
  /// the saved channel.
  final String? accountId;

  bool get hasLanToken => token.isNotEmpty;
  bool get hasRelay => relay != null;

  ConnectClientPairing copyWith({
    String? hostId,
    String? hostName,
    String? hostAddress,
    int? port,
    String? token,
    DateTime? pairedAt,
    ConnectRelayChannel? relay,
    String? accountId,
  }) {
    return ConnectClientPairing(
      hostId: hostId ?? this.hostId,
      hostName: hostName ?? this.hostName,
      hostAddress: hostAddress ?? this.hostAddress,
      port: port ?? this.port,
      token: token ?? this.token,
      pairedAt: pairedAt ?? this.pairedAt,
      relay: relay ?? this.relay,
      accountId: accountId ?? this.accountId,
    );
  }

  Map<String, dynamic> toJson() => {
    'hostId': hostId,
    'hostName': hostName,
    'hostAddress': hostAddress,
    'port': port,
    'token': token,
    'pairedAt': pairedAt.toIso8601String(),
    if (relay != null) 'relay': relay!.toJson(),
    if (accountId != null) 'accountId': accountId,
  };

  factory ConnectClientPairing.fromJson(Map<String, dynamic> json) {
    final rawRelay = json['relay'];
    return ConnectClientPairing(
      hostId: json['hostId'] as String? ?? '',
      hostName: json['hostName'] as String? ?? 'PC',
      hostAddress: json['hostAddress'] as String? ?? '',
      port: (json['port'] as num?)?.toInt() ?? connectDefaultPort,
      token: json['token'] as String? ?? '',
      pairedAt:
          DateTime.tryParse(json['pairedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      relay: rawRelay is Map
          ? ConnectRelayChannel.fromJson(rawRelay.cast<String, dynamic>())
          : null,
      accountId: (json['accountId'] as String?)?.isEmpty ?? true
          ? null
          : json['accountId'] as String,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectClientPairing &&
      other.hostId == hostId &&
      other.hostName == hostName &&
      other.hostAddress == hostAddress &&
      other.port == port &&
      other.token == token &&
      other.pairedAt == pairedAt &&
      other.relay == relay &&
      other.accountId == accountId;

  @override
  int get hashCode => Object.hash(
    hostId,
    hostName,
    hostAddress,
    port,
    token,
    pairedAt,
    relay,
    accountId,
  );
}

/// What the host's player is doing. Sent in `welcome` and every `state`.
class ConnectPlaybackSnapshot {
  const ConnectPlaybackSnapshot({
    this.playing = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.mediaId,
    this.trackId,
    this.title,
    this.artist,
    this.artUrl,
    this.streamUrl,
    this.streamHeaders,
    this.index = -1,
    this.queueLength = 0,
    this.canNext = false,
    this.canPrevious = false,
  });

  static const idle = ConnectPlaybackSnapshot();

  final bool playing;
  final int positionMs;
  final int durationMs;
  final String? mediaId;

  /// Library row behind [mediaId] when it is a local track. Local playback
  /// ids are content/file URIs, so the row id travels separately.
  final int? trackId;
  final String? title;
  final String? artist;
  final String? artUrl;

  /// Host-local playback hints for a resolved YouTube stream.
  ///
  /// Never serialized into `ConnectState` (paired-peer traffic): they are
  /// only read by the host when building LAN live-room state frames, where
  /// the URL saves a joining phone a cold YouTube extraction.
  final String? streamUrl;
  final Map<String, String>? streamHeaders;

  final int index;
  final int queueLength;
  final bool canNext;
  final bool canPrevious;

  bool get hasMedia => mediaId != null && mediaId!.isNotEmpty;

  ConnectPlaybackSnapshot copyWith({
    bool? playing,
    int? positionMs,
    int? durationMs,
    String? mediaId,
    int? trackId,
    String? title,
    String? artist,
    String? artUrl,
    String? streamUrl,
    Map<String, String>? streamHeaders,
    int? index,
    int? queueLength,
    bool? canNext,
    bool? canPrevious,
  }) {
    return ConnectPlaybackSnapshot(
      playing: playing ?? this.playing,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      mediaId: mediaId ?? this.mediaId,
      trackId: trackId ?? this.trackId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      artUrl: artUrl ?? this.artUrl,
      streamUrl: streamUrl ?? this.streamUrl,
      streamHeaders: streamHeaders ?? this.streamHeaders,
      index: index ?? this.index,
      queueLength: queueLength ?? this.queueLength,
      canNext: canNext ?? this.canNext,
      canPrevious: canPrevious ?? this.canPrevious,
    );
  }

  Map<String, dynamic> toJson() => {
    'playing': playing,
    'positionMs': positionMs,
    'durationMs': durationMs,
    if (mediaId != null) 'mediaId': mediaId,
    if (trackId != null) 'trackId': trackId,
    if (title != null) 'title': title,
    if (artist != null) 'artist': artist,
    if (artUrl != null) 'artUrl': artUrl,
    'index': index,
    'queueLength': queueLength,
    'canNext': canNext,
    'canPrevious': canPrevious,
  };

  factory ConnectPlaybackSnapshot.fromJson(Map<String, dynamic> json) {
    return ConnectPlaybackSnapshot(
      playing: json['playing'] as bool? ?? false,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      mediaId: json['mediaId'] as String?,
      trackId: (json['trackId'] as num?)?.toInt(),
      title: json['title'] as String?,
      artist: json['artist'] as String?,
      artUrl: json['artUrl'] as String?,
      index: (json['index'] as num?)?.toInt() ?? -1,
      queueLength: (json['queueLength'] as num?)?.toInt() ?? 0,
      canNext: json['canNext'] as bool? ?? false,
      canPrevious: json['canPrevious'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectPlaybackSnapshot &&
      other.playing == playing &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.mediaId == mediaId &&
      other.trackId == trackId &&
      other.title == title &&
      other.artist == artist &&
      other.artUrl == artUrl &&
      other.streamUrl == streamUrl &&
      other.index == index &&
      other.queueLength == queueLength &&
      other.canNext == canNext &&
      other.canPrevious == canPrevious;

  @override
  int get hashCode => Object.hash(
    playing,
    positionMs,
    durationMs,
    mediaId,
    trackId,
    title,
    artist,
    artUrl,
    streamUrl,
    index,
    queueLength,
    canNext,
    canPrevious,
  );
}

/// Result of delegating a YouTube resolve to the desktop.
class ConnectMediaResolution {
  const ConnectMediaResolution({
    required this.videoId,
    required this.streamUrl,
    this.headers = const <String, String>{},
    this.title = '',
    this.uploader = '',
    this.durationMs = 0,
    this.thumbnailUrl,
  });

  final String videoId;
  final String streamUrl;
  final Map<String, String> headers;
  final String title;
  final String uploader;
  final int durationMs;
  final String? thumbnailUrl;

  Map<String, dynamic> toJson() => {
    'videoId': videoId,
    'streamUrl': streamUrl,
    if (headers.isNotEmpty) 'headers': headers,
    'title': title,
    'uploader': uploader,
    'durationMs': durationMs,
    if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
  };

  factory ConnectMediaResolution.fromJson(Map<String, dynamic> json) {
    return ConnectMediaResolution(
      videoId: json['videoId'] as String? ?? '',
      streamUrl: json['streamUrl'] as String? ?? '',
      headers:
          (json['headers'] as Map?)?.map(
            (key, value) => MapEntry('$key', '$value'),
          ) ??
          const <String, String>{},
      title: json['title'] as String? ?? '',
      uploader: json['uploader'] as String? ?? '',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      thumbnailUrl: json['thumbnailUrl'] as String?,
    );
  }
}

/// Result wrapper for persisted JSON lists. Corrupt rows are dropped, never
/// thrown: Connect is a convenience and must not block app startup.
List<T> decodeConnectList<T>(
  String? raw,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (raw == null || raw.isEmpty) return <T>[];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return <T>[];
    return decoded
        .whereType<Map>()
        .map((row) => fromJson(row.cast<String, dynamic>()))
        .toList(growable: false);
  } catch (_) {
    return <T>[];
  }
}
