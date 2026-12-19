/// Tests for [LiveInvite] link build/parse round-trips and parsing edge cases.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/live/live_invite.dart';

void main() {
  group('LiveInvite', () {
    group('LAN invite', () {
      test('buildLanLink produces correct URI', () {
        final link = LiveInvite.buildLanLink(
          code: 'K7M2QX',
          host: '192.168.1.42',
          port: 8787,
        );
        final uri = Uri.parse(link);
        expect(uri.scheme, 'spotilark');
        expect(uri.host, 'live');
        expect(uri.queryParameters['code'], 'K7M2QX');
        expect(uri.queryParameters['host'], '192.168.1.42');
        expect(uri.queryParameters['port'], '8787');
        expect(uri.queryParameters['kind'], 'lan');
      });

      test('LAN invite round-trip', () {
        final original = LiveInvite.lan(
          code: 'PN5KWK',
          host: '10.0.0.5',
          port: 8787,
        );
        final link = original.buildLink();
        final parsed = LiveInvite.parse(link);
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.isOnline, isFalse);
        expect(parsed.code, 'PN5KWK');
        // Check host and port via description or pattern matching
        expect(parsed.description, contains('10.0.0.5'));
        expect(parsed.description, contains('8787'));
      });

      test('LAN invite with uppercase code normalizes', () {
        final invite = LiveInvite.lan(
          code: 'abc123',
          host: '192.168.1.1',
          port: 8787,
        );
        expect(invite.code, 'ABC123');
      });
    });

    group('Online invite', () {
      test('buildOnlineLink produces correct URI', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final link = LiveInvite.buildOnlineLink(code: code);
        final uri = Uri.parse(link);
        expect(uri.scheme, 'spotilark');
        expect(uri.host, 'live');
        expect(uri.queryParameters['code'], code);
        expect(uri.queryParameters['kind'], 'online');
        expect(uri.queryParameters.containsKey('host'), isFalse);
        expect(uri.queryParameters.containsKey('port'), isFalse);
      });

      test('Online invite round-trip', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final original = LiveInvite.online(code: code);
        final link = original.buildLink();
        final parsed = LiveInvite.parse(link);
        expect(parsed, isNotNull);
        expect(parsed!.isOnline, isTrue);
        expect(parsed.isLan, isFalse);
        expect(parsed.code, code);
      });
    });

    group('Bare LAN code invite', () {
      test('buildLink produces LAN link with empty host', () {
        final invite = LiveInvite.bareLanCode(code: 'K7M2QX');
        final link = invite.buildLink();
        final uri = Uri.parse(link);
        expect(uri.queryParameters['code'], 'K7M2QX');
        expect(uri.queryParameters['host'], '');
        expect(uri.queryParameters['port'], '8787');
        expect(uri.queryParameters['kind'], 'lan');
      });

      test('Bare LAN code round-trip via parse', () {
        final invite = LiveInvite.bareLanCode(code: 'PN5KWK');
        final link = invite.buildLink();
        final parsed = LiveInvite.parse(link);
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'PN5KWK');
        expect(parsed.description, 'LAN code: PN5KWK');
      });
    });

    group('parse() - URI variants', () {
      test('parses spotilark://live?code=...&host=...&port=...&kind=lan', () {
        final parsed = LiveInvite.parse(
          'spotilark://live?code=K7M2QX&host=192.168.1.42&port=8787&kind=lan',
        );
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'K7M2QX');
        expect(parsed.description, contains('192.168.1.42'));
        expect(parsed.description, contains('8787'));
      });

      test('parses spotilark://live/join?code=...&host=...&port=...', () {
        final parsed = LiveInvite.parse(
          'spotilark://live/join?code=PN5KWK&host=10.0.0.5&port=8787',
        );
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'PN5KWK');
      });

      test('parses spotilark://live?code=...&kind=online', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final parsed = LiveInvite.parse(
          'spotilark://live?code=$code&kind=online',
        );
        expect(parsed, isNotNull);
        expect(parsed!.isOnline, isTrue);
        expect(parsed.code, code);
      });

      test('parses spotilark:///live?code=... (empty host)', () {
        final parsed = LiveInvite.parse(
          'spotilark:///live?code=K7M2QX&host=192.168.1.42&port=8787',
        );
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'K7M2QX');
      });

      test('ignores case for LAN code in URI', () {
        final parsed = LiveInvite.parse(
          'spotilark://live?code=k7m2qx&host=192.168.1.42&port=8787',
        );
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'K7M2QX');
      });
    });

    group('parse() - legacy code@ip:port', () {
      test('parses code@ip:port', () {
        final parsed = LiveInvite.parse('PN5KWK@192.168.1.42:8787');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'PN5KWK');
        expect(parsed.description, contains('192.168.1.42'));
        expect(parsed.description, contains('8787'));
      });

      test('parses code@ip:port with whitespace', () {
        final parsed = LiveInvite.parse('  PN5KWK@192.168.1.42:8787  ');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'PN5KWK');
      });

      test('handles lowercase code in legacy form', () {
        final parsed = LiveInvite.parse('pn5kwk@192.168.1.42:8787');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'PN5KWK');
      });
    });

    group('parse() - bare codes', () {
      test('parses bare 6-char LAN code', () {
        final parsed = LiveInvite.parse('K7M2QX');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'K7M2QX');
        expect(parsed.description, 'LAN code: K7M2QX');
      });

      test('parses bare LAN code with whitespace', () {
        final parsed = LiveInvite.parse('  PN5KWK  ');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'PN5KWK');
      });

      test('parses lowercase bare LAN code', () {
        final parsed = LiveInvite.parse('k7m2qx');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'K7M2QX');
      });

      test('parses bare online invite code (>=16 chars, base64url)', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final parsed = LiveInvite.parse(code);
        expect(parsed, isNotNull);
        expect(parsed!.isOnline, isTrue);
        expect(parsed.code, code);
      });

      test('parses online code with whitespace', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final parsed = LiveInvite.parse('  $code  ');
        expect(parsed, isNotNull);
        expect(parsed!.isOnline, isTrue);
        expect(parsed.code, code);
      });
    });

    group('parse() - edge cases', () {
      test('returns null for empty string', () {
        expect(LiveInvite.parse(''), isNull);
        expect(LiveInvite.parse('   '), isNull);
      });

      test('returns null for invalid LAN code (wrong length)', () {
        expect(LiveInvite.parse('ABC12'), isNull);
        expect(LiveInvite.parse('ABC1234'), isNull);
      });

      test('returns null for invalid LAN code (bad chars)', () {
        expect(LiveInvite.parse('ABC12!'), isNull); // ! not in alphabet
        expect(LiveInvite.parse('0O1ILX'), isNull); // ambiguous chars
      });

      test('returns null for invalid online code (not base64url)', () {
        expect(LiveInvite.parse('not-base64url!'), isNull);
        expect(LiveInvite.parse('short'), isNull); // too short
      });

      test('returns null for malformed URI', () {
        expect(LiveInvite.parse('http://example.com'), isNull);
        expect(LiveInvite.parse('spotilark://connect?code=123'), isNull); // wrong host
        // spotilark://live with valid LAN code parses as bare LAN code (lenient)
        final parsed = LiveInvite.parse('spotilark://live?v=2&code=K7M2QX');
        expect(parsed, isNotNull);
        expect(parsed!.isLan, isTrue);
        expect(parsed.code, 'K7M2QX');
      });

      test('returns null for code@ip without port', () {
        expect(LiveInvite.parse('K7M2QX@192.168.1.42'), isNull);
      });

      test('returns null for code@:port without ip', () {
        expect(LiveInvite.parse('K7M2QX@:8787'), isNull);
      });
    });

    group('share message', () {
      test('LAN share message includes code and link', () {
        final invite = LiveInvite.lan(
          code: 'K7M2QX',
          host: '192.168.1.42',
          port: 8787,
        );
        final msg = invite.buildShareMessage();
        expect(msg.title, 'Join my Live room on Spotilark');
        expect(msg.text, contains('K7M2QX'));
        expect(msg.text, contains('spotilark://live'));
      });

      test('Online share message includes code and link', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final invite = LiveInvite.online(code: code);
        final msg = invite.buildShareMessage();
        expect(msg.title, 'Join my Live room on Spotilark');
        expect(msg.text, contains(code));
        expect(msg.text, contains('spotilark://live'));
        expect(msg.text, contains('from anywhere'));
      });

      test('Bare LAN code share message includes code and link', () {
        final invite = LiveInvite.bareLanCode(code: 'PN5KWK');
        final msg = invite.buildShareMessage();
        expect(msg.title, 'Join my Live room on Spotilark');
        expect(msg.text, contains('PN5KWK'));
        expect(msg.text, contains('spotilark://live'));
      });
    });

    group('description', () {
      test('LAN description includes code, host, port', () {
        final invite = LiveInvite.lan(
          code: 'K7M2QX',
          host: '192.168.1.42',
          port: 8787,
        );
        expect(invite.description, 'LAN room: K7M2QX @ 192.168.1.42:8787');
      });

      test('Online description includes code', () {
        final code = 'dGhpcyBpcyBhIHZlcnkgbG9uZyBvbmxpbmUgaW52aXRlIGNvZGU';
        final invite = LiveInvite.online(code: code);
        expect(invite.description, 'Online room: $code');
      });

      test('Bare LAN code description includes code', () {
        final invite = LiveInvite.bareLanCode(code: 'PN5KWK');
        expect(invite.description, 'LAN code: PN5KWK');
      });
    });
  });
}
