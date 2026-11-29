/// Tests for ConnectMediaGrant protocol message.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

void main() {
  group('ConnectMediaGrant', () {
    test('round-trip encode/decode', () {
      const original = ConnectMediaGrant(
        token: 'abc123def456',
        expiresAtMs: 1795000000000,
      );

      final json = original.toJson();
      expect(json['v'], equals(1));
      expect(json['type'], equals('mediaGrant'));
      expect(json['payload']['token'], equals('abc123def456'));
      expect(json['payload']['expiresAtMs'], equals(1795000000000));

      final decoded = ConnectMessage.decode(json);
      expect(decoded, isA<ConnectMediaGrant>());
      final grant = decoded as ConnectMediaGrant;
      expect(grant.token, equals('abc123def456'));
      expect(grant.expiresAtMs, equals(1795000000000));
    });

    test(
      'malformed payload decodes to safe defaults (empty token, 0 expiry)',
      () {
        // Missing token and expiresAtMs
        final json = {
          'v': 1,
          'type': 'mediaGrant',
          'payload': <String, dynamic>{},
        };

        final decoded = ConnectMessage.decode(json);
        expect(decoded, isA<ConnectMediaGrant>());
        final grant = decoded as ConnectMediaGrant;
        expect(grant.token, equals(''));
        expect(grant.expiresAtMs, equals(0));
      },
    );

    test('wrong-typed fields fall back to defaults', () {
      final json = {
        'v': 1,
        'type': 'mediaGrant',
        'payload': {
          'token': 123, // wrong type
          'expiresAtMs': 'not-a-number', // wrong type
        },
      };

      final decoded = ConnectMessage.decode(json);
      expect(decoded, isA<ConnectMediaGrant>());
      final grant = decoded as ConnectMediaGrant;
      expect(grant.token, equals(''));
      expect(grant.expiresAtMs, equals(0));
    });

    test('numeric string for expiresAtMs is accepted', () {
      final json = {
        'v': 1,
        'type': 'mediaGrant',
        'payload': {'token': 'valid-token', 'expiresAtMs': '1795000000000'},
      };

      final decoded = ConnectMessage.decode(json);
      expect(decoded, isA<ConnectMediaGrant>());
      final grant = decoded as ConnectMediaGrant;
      expect(grant.token, equals('valid-token'));
      expect(grant.expiresAtMs, equals(1795000000000));
    });

    test('unknown type still decodes to ConnectUnknown', () {
      final json = {
        'v': 1,
        'type': 'totallyUnknownType',
        'payload': {'foo': 'bar'},
      };

      final decoded = ConnectMessage.decode(json);
      expect(decoded, isA<ConnectUnknown>());
      final unknown = decoded as ConnectUnknown;
      expect(unknown.type, equals('totallyUnknownType'));
      expect(unknown.payload['foo'], equals('bar'));
    });

    test('toString does not leak token', () {
      const grant = ConnectMediaGrant(
        token: 'super-secret-token',
        expiresAtMs: 12345,
      );
      final str = grant.toString();
      expect(str, contains('ConnectMediaGrant'));
      expect(str, isNot(contains('super-secret-token')));
    });

    test('equals and hashCode work correctly', () {
      const g1 = ConnectMediaGrant(token: 'abc', expiresAtMs: 1000);
      const g2 = ConnectMediaGrant(token: 'abc', expiresAtMs: 1000);
      const g3 = ConnectMediaGrant(token: 'def', expiresAtMs: 1000);

      expect(g1, equals(g2));
      expect(g1, isNot(equals(g3)));
      expect(g1.hashCode, equals(g2.hashCode));
    });
  });
}
