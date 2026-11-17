/// Relay pairing data shared by the QR payload, store and transports.
///
/// A relay channel is one PC host plus the phones allowed to control it.
/// Access is granted by the account that owns the channel and by membership
/// rows. The QR only carries a short-lived, single-use pairing token that the
/// database redeems into a pending membership; the PC then approves the phone.
///
/// Pure Dart on purpose: payload/store tests must not need Supabase, Flutter or
/// a camera.
library;

/// Realtime broadcast event every Connect frame travels in.
const String connectRelayFrameEvent = 'connect_frame';

/// Host → phone control event that ends one phone's session immediately.
const String connectRelayKickEvent = 'connect_kick';

/// Realtime topic prefix. The database policy accepts only `connect:<uuid>`.
const String connectRelayTopicPrefix = 'connect';

/// Pairing tokens are short-lived: the host issues one per displayed QR and
/// the database invalidates it after redemption or this TTL, whichever is
/// sooner.
const Duration connectRelayPairingTtl = Duration(minutes: 10);

/// One PC's relay channel, as stored by both sides.
class ConnectRelayChannel {
  const ConnectRelayChannel({
    required this.channelId,
    this.ownerId,
    this.hostDeviceId,
  });

  /// `connect_relay_channels.id`, a UUID.
  final String channelId;

  /// Account that owns the channel (`owner_user_id`).
  final String? ownerId;

  /// Stable device id of the PC that hosts the channel.
  final String? hostDeviceId;

  /// Topic both sides subscribe to. Private Broadcast.
  String get topic => '$connectRelayTopicPrefix:$channelId';

  /// A short label for diagnostics; never a secret.
  String get shortId =>
      channelId.length <= 8 ? channelId : channelId.substring(0, 8);

  bool get isValid => connectRelayUuidPattern.hasMatch(channelId);

  Map<String, dynamic> toJson() => {
    'channelId': channelId,
    if (ownerId != null) 'ownerId': ownerId,
    if (hostDeviceId != null) 'hostDeviceId': hostDeviceId,
  };

  factory ConnectRelayChannel.fromJson(Map<String, dynamic> json) {
    return ConnectRelayChannel(
      channelId: _stringOrEmpty(json['channelId']),
      ownerId: _optionalString(json['ownerId']),
      hostDeviceId: _optionalString(json['hostDeviceId']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectRelayChannel &&
      other.channelId == channelId &&
      other.ownerId == ownerId &&
      other.hostDeviceId == hostDeviceId;

  @override
  int get hashCode => Object.hash(channelId, ownerId, hostDeviceId);

  @override
  String toString() => 'ConnectRelayChannel($shortId)';
}

/// A channel plus the one-time token a pairing QR hands to the phone.
class ConnectRelayPairing {
  const ConnectRelayPairing({required this.channel, required this.token});

  final ConnectRelayChannel channel;

  /// 256-bit token as 64 lowercase hex characters (`[a-f0-9]{64}`). The
  /// database stores only its SHA-256 hash.
  final String token;

  bool get isValid =>
      channel.isValid && connectRelayPairingTokenPattern.hasMatch(token);

  Map<String, dynamic> toJson() => {
    'channel': channel.toJson(),
    'token': token,
  };

  factory ConnectRelayPairing.fromJson(Map<String, dynamic> json) {
    final rawChannel = json['channel'];
    return ConnectRelayPairing(
      channel: rawChannel is Map
          ? ConnectRelayChannel.fromJson(rawChannel.cast<String, dynamic>())
          : const ConnectRelayChannel(channelId: ''),
      token: _stringOrEmpty(json['token']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConnectRelayPairing &&
      other.channel == channel &&
      other.token == token;

  @override
  int get hashCode => Object.hash(channel, token);

  @override
  String toString() => 'ConnectRelayPairing(${channel.shortId})';
}

/// Membership status values stored in `connect_relay_members.status`.
const String connectRelayMemberPending = 'pending';
const String connectRelayMemberActive = 'active';
const String connectRelayMemberBlocked = 'blocked';

/// One row of `connect_relay_members`, as read by the host or phone.
class ConnectRelayMember {
  const ConnectRelayMember({
    required this.deviceId,
    this.userId,
    this.email = '',
    this.displayName = '',
    this.platform = '',
    this.role = 'client',
    this.status = connectRelayMemberActive,
  });

  final String deviceId;

  /// Account that redeemed the pairing token, when the row has one.
  final String? userId;

  /// Account email captured when the phone redeemed its token.
  final String email;

  final String displayName;
  final String platform;

  /// `host` or `client`.
  final String role;

  /// `pending`, `active` or `blocked`.
  final String status;

  bool get isActive => status == connectRelayMemberActive;
  bool get isPending => status == connectRelayMemberPending;
  bool get isBlocked => status == connectRelayMemberBlocked;
  bool get isHost => role == 'host';

  Map<String, dynamic> toJson() => {
    'device_id': deviceId,
    if (userId != null) 'user_id': userId,
    'email': email,
    'display_name': displayName,
    'platform': platform,
    'role': role,
    'status': status,
  };

  factory ConnectRelayMember.fromJson(Map<String, dynamic> json) {
    return ConnectRelayMember(
      deviceId: _stringOrEmpty(json['device_id']),
      userId: _optionalString(json['user_id']),
      email: _stringOrEmpty(json['email']),
      displayName: _stringOrEmpty(json['display_name']),
      platform: _stringOrEmpty(json['platform']),
      role: _stringOrEmpty(json['role'], fallback: 'client'),
      status: _statusFromJson(json),
    );
  }
}

String _statusFromJson(Map<String, dynamic> json) {
  final raw = json['status'];
  if (raw == connectRelayMemberPending ||
      raw == connectRelayMemberActive ||
      raw == connectRelayMemberBlocked) {
    return raw as String;
  }
  final legacy = json['is_active'];
  if (legacy is bool) {
    return legacy ? connectRelayMemberActive : connectRelayMemberBlocked;
  }
  return connectRelayMemberActive;
}

String _stringOrEmpty(Object? value, {String fallback = ''}) =>
    value is String && value.isNotEmpty ? value : fallback;

String? _optionalString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

/// UUIDs as returned by `connect_relay_channels.id`.
final RegExp connectRelayUuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Pairing tokens issued by `connect_relay_create_pairing`.
final RegExp connectRelayPairingTokenPattern = RegExp(r'^[a-f0-9]{64}$');

/// Stable device ids are 256-bit base64url strings (43+ characters).
final RegExp connectRelayDeviceIdPattern = RegExp(r'^[A-Za-z0-9_-]{43,128}$');
