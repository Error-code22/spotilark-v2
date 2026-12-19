/// Live room invite link format and parsing.
///
/// Defines the canonical `spotilark://live` invite links for LAN and online rooms,
/// parsing from arbitrary pasted text, and share message construction.
///
/// Pure Dart: no Flutter, no network, no platform dependencies.
library;

import 'dart:convert';

import '../connect/domain/room_code.dart';

/// The URI scheme used by Spotilark live invites.
const String liveInviteScheme = 'spotilark';

/// The URI host for live invites.
const String liveInviteHost = 'live';

/// Query parameter keys.
const String _kCode = 'code';
const String _kHost = 'host';
const String _kPort = 'port';
const String _kKind = 'kind';

/// Kind values.
const String _kindLan = 'lan';
const String _kindOnline = 'online';

/// A parsed live room invite.
sealed class LiveInvite {
  const LiveInvite();

  /// The room/invite code.
  String get code;

  /// Human-readable description for UI.
  String get description;

  /// Builds a share message (title + body) for this invite.
  ShareMessage buildShareMessage();

  /// Whether this is a LAN invite (has host/port).
  bool get isLan;

  /// Whether this is an online invite (relay).
  bool get isOnline;

  /// For LAN invites: the host IP/hostname. Null for other types.
  String? get lanHost => null;

  /// For LAN invites: the port. Null for other types.
  int? get lanPort => null;

  /// Creates a LAN invite from code, host, and port.
  factory LiveInvite.lan({
    required String code,
    required String host,
    required int port,
  }) => _LanLiveInvite(
        code: code.toUpperCase(),
        host: host,
        port: port,
      );

  /// Creates an online invite from an online code.
  factory LiveInvite.online({
    required String code,
  }) = _OnlineLiveInvite;

  /// Creates a bare LAN code invite (code only, no host/port).
  factory LiveInvite.bareLanCode({
    required String code,
  }) = _BareLanCodeInvite;

  /// Parses arbitrary text into a [LiveInvite].
  ///
  /// Tolerates:
  /// - Leading/trailing whitespace
  /// - Case for LAN codes
  /// - `spotilark://live?...` links with query params
  /// - `spotilark://live/join?...` path variant
  /// - Legacy `code@ip:port` form
  /// - Bare LAN codes (6 chars from alphabet)
  /// - Online invite codes (base64url, >=16 chars, no '@')
  static LiveInvite? parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // 1. Try URI parsing first (spotilark://live...).
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.scheme == liveInviteScheme &&
        (uri.host == liveInviteHost || uri.host.isEmpty)) {
      return _parseFromUri(uri);
    }

    // 2. Legacy `code@ip:port` form.
    final atIndex = trimmed.indexOf('@');
    if (atIndex > 0) {
      final code = trimmed.substring(0, atIndex).trim();
      final rest = trimmed.substring(atIndex + 1);
      final colonIndex = rest.indexOf(':');
      if (colonIndex > 0) {
        final host = rest.substring(0, colonIndex).trim();
        final portStr = rest.substring(colonIndex + 1).trim();
        final port = int.tryParse(portStr);
        if (port != null && _isValidLanCode(code)) {
          return LiveInvite.lan(
            code: RoomCode.alphabet.contains(code.toUpperCase()[0])
                ? code.toUpperCase()
                : code,
            host: host,
            port: port,
          );
        }
      }
    }

    // 3. Bare online invite code: base64url, >=16 chars, no '@'.
    if (!trimmed.contains('@') && trimmed.length >= 16) {
      if (_isValidBase64Url(trimmed)) {
        return LiveInvite.online(code: trimmed);
      }
    }

    // 4. Bare LAN code (6 chars from alphabet, case-insensitive).
    if (_isValidLanCode(trimmed)) {
      return LiveInvite.bareLanCode(code: trimmed.toUpperCase());
    }

    return null;
  }

  /// Builds a LAN invite link: `spotilark://live?code=CODE&host=IP&port=PORT&kind=lan`.
  static String buildLanLink({
    required String code,
    required String host,
    required int port,
  }) {
    final uri = Uri(
      scheme: liveInviteScheme,
      host: liveInviteHost,
      queryParameters: <String, String>{
        _kCode: code,
        _kHost: host,
        _kPort: port.toString(),
        _kKind: _kindLan,
      },
    );
    return uri.toString();
  }

  /// Builds an online invite link: `spotilark://live?code=CODE&kind=online`.
  static String buildOnlineLink({
    required String code,
  }) {
    final uri = Uri(
      scheme: liveInviteScheme,
      host: liveInviteHost,
      queryParameters: <String, String>{
        _kCode: code,
        _kKind: _kindOnline,
      },
    );
    return uri.toString();
  }

  /// Builds a link from any invite (dispatches to the right builder).
  String buildLink() {
    return switch (this) {
      _LanLiveInvite(:final code, :final host, :final port) =>
        LiveInvite.buildLanLink(code: code, host: host, port: port),
      _OnlineLiveInvite(:final code) => LiveInvite.buildOnlineLink(code: code),
      _BareLanCodeInvite(:final code) =>
        LiveInvite.buildLanLink(code: code, host: '', port: 8787),
    };
  }

  static LiveInvite? _parseFromUri(Uri uri) {
    final params = uri.queryParameters;

    final code = params[_kCode]?.trim() ?? '';
    if (code.isEmpty) return null;

    final kind = params[_kKind]?.toLowerCase() ?? '';

    if (kind == _kindOnline) {
      if (_isValidBase64Url(code)) {
        return LiveInvite.online(code: code);
      }
      return null;
    }

    // LAN invite (kind == 'lan' or absent with host/port).
    final host = params[_kHost]?.trim() ?? '';
    final portStr = params[_kPort]?.trim() ?? '';
    final port = int.tryParse(portStr);

    // If we have host and port, it's a LAN invite.
    if (host.isNotEmpty && port != null && _isValidLanCode(code)) {
      return LiveInvite.lan(
        code: code.toUpperCase(),
        host: host,
        port: port,
      );
    }

    // If only code, treat as bare LAN code (will be resolved via discovery).
    if (_isValidLanCode(code)) {
      return LiveInvite.bareLanCode(code: code.toUpperCase());
    }

    // If code looks like online code, treat as online.
    if (code.length >= 16 && _isValidBase64Url(code)) {
      return LiveInvite.online(code: code);
    }

    return null;
  }

  static bool _isValidLanCode(String code) {
    return RoomCode().isValid(code);
  }

  static bool _isValidBase64Url(String s) {
    // Base64url: A-Z a-z 0-9 - _ (no padding).
    // Length should be multiple of 4 when padded, but we accept unpadded.
    if (s.isEmpty) return false;
    if (s.contains(RegExp(r'[^A-Za-z0-9_-]'))) return false;
    // Must decode without error.
    try {
      // Add padding if needed.
      var padded = s;
      while (padded.length % 4 != 0) {
        padded += '=';
      }
      base64Url.decode(padded);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// LAN live invite with code, host IP, and port.
class _LanLiveInvite extends LiveInvite {
  const _LanLiveInvite({
    required this.code,
    required this.host,
    required this.port,
  });

  @override
  final String code;

  final String host;
  final int port;

  @override
  bool get isLan => true;

  @override
  bool get isOnline => false;

  @override
  String get lanHost => host;

  @override
  int get lanPort => port;

  @override
  String get description => 'LAN room: $code @ $host:$port';

  @override
  ShareMessage buildShareMessage() {
    final link = buildLink();
    return ShareMessage(
      title: 'Join my Live room on Spotilark',
      text: 'I\'m hosting a Live room on Spotilark.\n\n'
          'Room code: $code\n'
          'Tap the link to join: $link\n\n'
          'Or open Spotilark → Live → enter the code.',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _LanLiveInvite &&
      other.code == code &&
      other.host == host &&
      other.port == port;

  @override
  int get hashCode => Object.hash(code, host, port);
}

/// Online (relay) live invite with code only.
class _OnlineLiveInvite extends LiveInvite {
  const _OnlineLiveInvite({required this.code});

  @override
  final String code;

  @override
  bool get isLan => false;

  @override
  bool get isOnline => true;

  @override
  String get description => 'Online room: $code';

  @override
  ShareMessage buildShareMessage() {
    final link = buildLink();
    return ShareMessage(
      title: 'Join my Live room on Spotilark',
      text: 'I\'m hosting a Live room on Spotilark — join from anywhere!\n\n'
          'Invite code: $code\n'
          'Tap the link to join: $link\n\n'
          'Or open Spotilark → Live → paste the code.',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _OnlineLiveInvite && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// Bare LAN code (no host/port) — resolved via LAN discovery.
class _BareLanCodeInvite extends LiveInvite {
  const _BareLanCodeInvite({required this.code});

  @override
  final String code;

  @override
  bool get isLan => true;

  @override
  bool get isOnline => false;

  @override
  String get description => 'LAN code: $code';

  @override
  ShareMessage buildShareMessage() {
    final link = buildLink();
    return ShareMessage(
      title: 'Join my Live room on Spotilark',
      text: 'I\'m hosting a Live room on Spotilark.\n\n'
          'Room code: $code\n'
          'Tap the link to join (works on the same Wi-Fi): $link\n\n'
          'Or open Spotilark → Live → enter the code.',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _BareLanCodeInvite && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// A share message with title and body text.
class ShareMessage {
  const ShareMessage({
    required this.title,
    required this.text,
  });

  final String title;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is ShareMessage && other.title == title && other.text == text;

  @override
  int get hashCode => Object.hash(title, text);
}
