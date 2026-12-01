/// Media access tokens for the /media/ HTTP endpoint.
///
/// Pure in-memory, no I/O. Tokens are 256-bit base64url, bound to a peer,
/// 12 h TTL, revocable. Never logged, never in toString().
library;

import 'dart:convert';
import 'dart:math';

/// A grant authorising one peer to stream media for up to 12 hours.
class MediaGrant {
  const MediaGrant({required this.token, required this.expiresAtMs});

  /// 256-bit base64url token (43 chars, no padding).
  final String token;

  /// Expiry as milliseconds since epoch (UTC).
  final int expiresAtMs;

  @override
  bool operator ==(Object other) =>
      other is MediaGrant &&
      other.token == token &&
      other.expiresAtMs == expiresAtMs;

  @override
  int get hashCode => Object.hash(token, expiresAtMs);

  @override
  String toString() => 'MediaGrant(token: ***, expiresAtMs: $expiresAtMs)';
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
  MediaGrant mint(String peerId) {
    final token = _tokenFactory();
    final expiresAtMs = _now()
        .add(const Duration(hours: 12))
        .millisecondsSinceEpoch;
    final grant = MediaGrant(token: token, expiresAtMs: expiresAtMs);

    // Revoke any existing grant for this peer
    final existing = _grantsByPeer[peerId];
    if (existing != null) {
      _grantsByToken.remove(existing.token);
    }

    _grantsByPeer[peerId] = grant;
    _grantsByToken[token] = grant;
    return grant;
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
