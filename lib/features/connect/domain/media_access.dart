/// Media access tokens for the /media/ HTTP endpoint.
///
/// Pure in-memory, no I/O. Tokens are 256-bit base64url, bound to a peer,
/// 12 h TTL, revocable. Never logged, never in toString().
library;

import 'dart:convert';
import 'dart:math';

/// A grant authorising one peer to stream media for up to 12 hours.
///
/// A grant is either *full* (M12 paired peers; [allowedTrackIds] is null,
/// unchanged behaviour) or *room-scoped* (live-room guest; [allowedTrackIds]
/// carries the library track ids the peer may fetch over `/media/`).
class MediaGrant {
  const MediaGrant({
    required this.token,
    required this.expiresAtMs,
    this.allowedTrackIds,
  });

  /// 256-bit base64url token (43 chars, no padding).
  final String token;

  /// Expiry as milliseconds since epoch (UTC).
  final int expiresAtMs;

  /// When non-null, the peer may only stream track ids in this set.
  /// Null means full access (existing M12 behaviour).
  final Set<int>? allowedTrackIds;

  /// Whether [trackId] is permitted by this grant. A full grant allows
  /// everything; a room-scoped grant allows only listed ids.
  bool allowsTrackId(int trackId) =>
      allowedTrackIds == null || allowedTrackIds!.contains(trackId);

  @override
  bool operator ==(Object other) =>
      other is MediaGrant &&
      other.token == token &&
      other.expiresAtMs == expiresAtMs &&
      _setsEqual(other.allowedTrackIds, allowedTrackIds);

  @override
  int get hashCode => Object.hash(token, expiresAtMs, allowedTrackIds);

  @override
  String toString() =>
      'MediaGrant(token: ***, expiresAtMs: $expiresAtMs, scope: ${allowedTrackIds == null ? 'full' : 'room'})';
}

bool _setsEqual(Set<int>? a, Set<int>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  return a.every(b.contains);
}

/// In-memory store for media access grants.
///
/// - One grant per peer at a time (mint replaces any previous).
/// - Tokens are 256-bit random, base64url, no padding.
/// - TTL is 12 hours from minting.
/// - All verification is constant-time where it matters (token lookup is map-based).
/// - Never logs tokens; [toString] redacts them.
class MediaTokenStore {
  MediaTokenStore({DateTime Function()? now, String Function()? tokenFactory})
    : _now = now ?? DateTime.now,
      _tokenFactory = tokenFactory ?? _defaultTokenFactory;

  final DateTime Function() _now;
  final String Function() _tokenFactory;

  // Maps peerId -> MediaGrant
  final Map<String, MediaGrant> _grantsByPeer = {};
  // Maps token -> MediaGrant (for O(1) verification)
  final Map<String, MediaGrant> _grantsByToken = {};

  static String _defaultTokenFactory() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    // base64url with the padding stripped: 32 bytes → 43 chars.
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Mints a new grant for [peerId], replacing any existing one.
  ///
  /// When [allowedTrackIds] is provided the grant is room-scoped: the peer may
  /// only stream tracks whose id is in the set. Omit it (or pass null) for a
  /// full grant, which preserves the existing M12 paired-peer behaviour.
  MediaGrant mint(String peerId, {Set<int>? allowedTrackIds}) {
    final token = _tokenFactory();
    final expiresAtMs = _now()
        .add(const Duration(hours: 12))
        .millisecondsSinceEpoch;
    final grant = MediaGrant(
      token: token,
      expiresAtMs: expiresAtMs,
      allowedTrackIds: allowedTrackIds?.toSet(),
    );

    // Revoke any existing grant for this peer
    final existing = _grantsByPeer[peerId];
    if (existing != null) {
      _grantsByToken.remove(existing.token);
    }

    _grantsByPeer[peerId] = grant;
    _grantsByToken[token] = grant;
    return grant;
  }

  /// Replaces the allowed-track set of [peerId]'s current grant without
  /// changing its token or expiry. No-op when the peer has no grant.
  void setAllowedTrackIds(String peerId, Set<int> allowedTrackIds) {
    final grant = _grantsByPeer[peerId];
    if (grant == null) return;
    final newGrant = MediaGrant(
      token: grant.token,
      expiresAtMs: grant.expiresAtMs,
      allowedTrackIds: allowedTrackIds.toSet(),
    );
    _grantsByPeer[peerId] = newGrant;
    // Re-index by token (token unchanged, but grant object replaced).
    _grantsByToken[grant.token] = newGrant;
  }

  /// The room-scoped allowed track ids for [peerId], or null when the peer has
  /// no grant or a full grant. Used by [MediaRequestRouter] to enforce scope.
  Set<int>? allowedTrackIdsForPeer(String peerId) {
    final grant = _grantsByPeer[peerId];
    if (grant == null) return null;
    return grant.allowedTrackIds;
  }

  /// Returns true if [token] is valid, not expired, and bound to [peerId].
  bool isAllowed(String token, {required String peerId}) {
    final grant = _grantsByToken[token];
    if (grant == null) return false;
    if (grant.expiresAtMs < _now().millisecondsSinceEpoch) return false;
    // Verify peer binding by checking the reverse map
    final peerGrant = _grantsByPeer[peerId];
    if (peerGrant == null) return false;
    return peerGrant.token == token;
  }

  /// Revokes the grant for [peerId], if any.
  void revokePeer(String peerId) {
    final grant = _grantsByPeer.remove(peerId);
    if (grant != null) {
      _grantsByToken.remove(grant.token);
    }
  }

  /// Revokes a specific [token], if any.
  void revokeToken(String token) {
    final grant = _grantsByToken.remove(token);
    if (grant != null) {
      _grantsByPeer.removeWhere((_, g) => g.token == token);
    }
  }

  /// Returns the [peerId] for a valid, unexpired [token], or null if the
  /// token is unknown, expired, or revoked.
  ///
  /// Never exposes the token itself.
  String? peerForToken(String token) {
    final grant = _grantsByToken[token];
    if (grant == null) return null;
    if (grant.expiresAtMs < _now().millisecondsSinceEpoch) return null;
    // Find the peerId for this grant (reverse lookup)
    for (final entry in _grantsByPeer.entries) {
      if (entry.value.token == token) return entry.key;
    }
    return null;
  }

  /// Returns the grant for [peerId], or null if none exists or it has expired.
  MediaGrant? grantForPeer(String peerId) {
    final grant = _grantsByPeer[peerId];
    if (grant == null) return null;
    if (grant.expiresAtMs < _now().millisecondsSinceEpoch) return null;
    return grant;
  }

  /// Revokes all grants for all peers.
  void revokeAll() {
    _grantsByPeer.clear();
    _grantsByToken.clear();
  }

  @override
  String toString() => 'MediaTokenStore(grants: ${_grantsByPeer.length})';
}
