/// QR pairing payload for Connect.
///
/// A QR code only removes typing. The phone still dials the host's LAN
/// WebSocket endpoint, and the host still enforces the single-use pairing code
/// and its five-minute lifetime. When the host's relay is running, the same QR
/// also carries the relay channel id and a short-lived, single-use pairing
/// token. The phone redeems that token for a pending relay membership; the PC
/// still has to approve the phone before it can subscribe.
///
/// Keep this file pure Dart so payload tests never need Flutter, a camera or a
/// socket.
library;

import 'connect_relay_models.dart';

/// URI scheme and authority used by host-generated pairing QR codes.
const String connectQrScheme = 'spotilark';
const String connectQrAuthority = 'connect';
const int connectQrVersion = 1;

/// How far a QR code may outlive the host's code before the client refuses it.
///
/// Phone and PC clocks can differ by a few seconds. The host remains the
/// authority on expiry; this grace only avoids rejecting a still-valid code
/// because the phone's clock is slightly fast.
const Duration connectQrExpiryGrace = Duration(seconds: 30);

/// A `spotilark://connect?...` pairing payload.
class ConnectQrPayload {
  const ConnectQrPayload({
    required this.host,
    required this.port,
    required this.code,
    this.expiresAt,
    this.relay,
    this.relayToken,
    this.hostId,
  });

  /// LAN address the phone should dial. IPv4 or a hostname; the v1 transport
  /// binds IPv4 and does not build bracketed IPv6 URLs.
  final String host;

  /// TCP port of the host's Connect listener.
  final int port;

  /// The host's current six-digit, single-use pairing code.
  final String code;

  /// When the host's code expires. Optional for forwards compatibility, but
  /// the host always includes it.
  final DateTime? expiresAt;

  /// Relay channel the phone may join when the LAN address is unreachable.
  /// Null when the host has no relay (offline config, relay start failed).
  final ConnectRelayChannel? relay;

  /// Short-lived, single-use token the phone redeems for a pending relay
  /// membership. Null exactly when [relay] is null.
  final String? relayToken;

  /// The PC's stable Connect device id, so the phone can reject a QR that
  /// reaches a different machine at the same address.
  final String? hostId;

  /// Encodes this payload for a QR image.
  String encode() {
    final uri = Uri(
      scheme: connectQrScheme,
      host: connectQrAuthority,
      queryParameters: <String, String>{
        'v': '$connectQrVersion',
        'host': host,
        'port': '$port',
        'code': code,
        if (expiresAt != null)
          'exp': '${expiresAt!.toUtc().millisecondsSinceEpoch ~/ 1000}',
        if (hostId != null && hostId!.isNotEmpty) 'hid': hostId!,
        if (relay != null && relayToken != null) 'relay': relay!.channelId,
        if (relay != null && relayToken != null) 'rtoken': relayToken!,
      },
    );
    return uri.toString();
  }

  /// Returns null unless [raw] is a structurally valid v1 payload.
  ///
  /// Expiry is intentionally *not* rejected here: the UI checks [isExpired]
  /// so it can explain that the host's code rotated instead of calling the QR
  /// malformed. Anything else — wrong scheme/version, a bad host, port or
  /// code — is rejected.
  static ConnectQrPayload? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > 1024) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != connectQrScheme ||
        uri.host != connectQrAuthority) {
      return null;
    }
    if (uri.path.isNotEmpty && uri.path != '/') return null;

    final params = uri.queryParameters;
    if (params['v'] != '$connectQrVersion') return null;

    // The old anonymous-flow QR carried the channel secret. It is not a
    // downgrade path: reject it instead of quietly pairing over LAN only.
    if (params.containsKey('rsecret')) return null;

    final host = params['host']?.trim() ?? '';
    if (!_isValidHost(host)) return null;

    final port = int.tryParse(params['port'] ?? '');
    if (port == null || port < 1 || port > 65535) return null;

    final code = params['code'] ?? '';
    if (!_codePattern.hasMatch(code)) return null;

    DateTime? expiresAt;
    final rawExpiry = params['exp'];
    if (rawExpiry != null) {
      final seconds = int.tryParse(rawExpiry);
      if (seconds == null || seconds <= 0) return null;
      expiresAt = DateTime.fromMillisecondsSinceEpoch(
        seconds * 1000,
        isUtc: true,
      );
    }

    // Relay fields are optional and must arrive together. A malformed relay
    // block rejects the payload instead of silently downgrading to LAN only:
    // the phone would otherwise pair locally and lose remote access without
    // being told.
    final rawRelay = params['relay'];
    final rawRelayToken = params['rtoken'];
    ConnectRelayChannel? relay;
    if (rawRelay != null || rawRelayToken != null) {
      if (rawRelay == null || rawRelayToken == null) return null;
      if (!connectRelayUuidPattern.hasMatch(rawRelay)) return null;
      if (!connectRelayPairingTokenPattern.hasMatch(rawRelayToken)) return null;
      relay = ConnectRelayChannel(channelId: rawRelay);
    }

    final rawHostId = params['hid'];
    if (rawHostId != null && !connectRelayDeviceIdPattern.hasMatch(rawHostId)) {
      return null;
    }

    return ConnectQrPayload(
      host: host,
      port: port,
      code: code,
      expiresAt: expiresAt,
      relay: relay,
      relayToken: rawRelayToken,
      hostId: rawHostId,
    );
  }

  /// Whether the host's code has almost certainly rotated already.
  bool isExpired(DateTime now, {Duration grace = connectQrExpiryGrace}) {
    final expiry = expiresAt;
    if (expiry == null) return false;
    return now.isAfter(expiry.add(grace));
  }
}

/// Picks the address a host should put in its QR code.
///
/// Interface order is not meaningful: Windows often lists virtual/VPN adapters
/// before Wi-Fi. Prefer ordinary private LAN ranges, then anything else, and
/// keep loopback for last. The host screen still lists every address so manual
/// entry remains a full fallback.
String? preferredConnectHost(List<String> addresses) {
  String? best;
  var bestRank = 100;
  for (final raw in addresses) {
    final address = raw.trim();
    if (address.isEmpty) continue;
    final rank = _addressRank(address);
    if (rank < bestRank) {
      best = address;
      bestRank = rank;
    }
  }
  return best;
}

int _addressRank(String address) {
  if (address.startsWith('192.168.')) return 0;
  if (address.startsWith('10.')) return 1;
  if (_private172Pattern.hasMatch(address)) return 2;
  if (address.startsWith('169.254.')) return 6;
  if (address.startsWith('127.')) return 7;
  return 3;
}

final RegExp _codePattern = RegExp(r'^\d{6}$');
final RegExp _private172Pattern = RegExp(r'^172\.(1[6-9]|2\d|3[01])\.');
final RegExp _hostPattern = RegExp(
  r'^[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$',
);
final RegExp _ipv4Pattern = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');

bool _isValidHost(String host) {
  if (host.isEmpty || host.length > 253) return false;
  if (!_hostPattern.hasMatch(host) || host.contains('..')) return false;

  final labels = host.split('.');
  for (final label in labels) {
    if (label.isEmpty ||
        label.length > 63 ||
        label.startsWith('-') ||
        label.endsWith('-')) {
      return false;
    }
  }

  if (_ipv4Pattern.hasMatch(host)) {
    for (final octet in labels) {
      final value = int.tryParse(octet);
      if (value == null || value < 0 || value > 255) return false;
    }
  }
  return true;
}
