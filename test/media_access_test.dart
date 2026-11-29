/// Tests for MediaTokenStore and MediaGrant.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/media_access.dart';

void main() {
  group('MediaGrant', () {
    test('immutable and comparable', () {
      final g1 = MediaGrant(token: 'abc', expiresAtMs: 1000);
      final g2 = MediaGrant(token: 'abc', expiresAtMs: 1000);
      final g3 = MediaGrant(token: 'def', expiresAtMs: 1000);

      expect(g1, equals(g2));
      expect(g1, isNot(equals(g3)));
      expect(g1.hashCode, equals(g2.hashCode));
    });

    test('toString redacts token', () {
      final grant = MediaGrant(token: 'secret-token', expiresAtMs: 12345);
      final str = grant.toString();
      expect(str, contains('MediaGrant'));
      expect(str, contains('expiresAtMs: 12345'));
      expect(str, isNot(contains('secret-token')));
      expect(str, contains('***'));
    });
  });

  group('MediaTokenStore', () {
    late MediaTokenStore store;
    late List<int> clockMs;

    setUp(() {
      clockMs = [1000000]; // Fixed starting time
      var mintCount = 0;
      store = MediaTokenStore(
        now: () => DateTime.fromMillisecondsSinceEpoch(clockMs[0]),
        tokenFactory: () => 'test-token-${clockMs[0]}-${++mintCount}',
      );
    });

    test('mint returns a grant with token and 12h expiry', () {
      final grant = store.mint('peer-1');
      expect(grant.token, startsWith('test-token-'));
      expect(grant.expiresAtMs, equals(clockMs[0] + 12 * 60 * 60 * 1000));
    });

    test('verify succeeds for valid token and correct peer', () {
      final grant = store.mint('peer-1');
      expect(store.isAllowed(grant.token, peerId: 'peer-1'), isTrue);
    });

    test('verify fails for wrong peer', () {
      final grant = store.mint('peer-1');
      expect(store.isAllowed(grant.token, peerId: 'peer-2'), isFalse);
    });

    test('verify fails for unknown token', () {
      expect(store.isAllowed('unknown-token', peerId: 'peer-1'), isFalse);
    });

    test('verify fails after expiry (clock advances)', () {
      final grant = store.mint('peer-1');
      // Advance clock past expiry
      clockMs[0] = grant.expiresAtMs + 1;
      expect(store.isAllowed(grant.token, peerId: 'peer-1'), isFalse);
    });

    test('revokePeer removes the grant', () {
      final grant = store.mint('peer-1');
      store.revokePeer('peer-1');
      expect(store.isAllowed(grant.token, peerId: 'peer-1'), isFalse);
    });

    test('revokeToken removes the grant', () {
      final grant = store.mint('peer-1');
      store.revokeToken(grant.token);
      expect(store.isAllowed(grant.token, peerId: 'peer-1'), isFalse);
    });

    test('mint replaces previous grant for same peer', () {
      final grant1 = store.mint('peer-1');
      final grant2 = store.mint('peer-1');
      expect(grant1.token, isNot(equals(grant2.token)));
      expect(store.isAllowed(grant1.token, peerId: 'peer-1'), isFalse);
      expect(store.isAllowed(grant2.token, peerId: 'peer-1'), isTrue);
    });

    test('two mints for different peers produce different tokens', () {
      final grant1 = store.mint('peer-1');
      final grant2 = store.mint('peer-2');
      expect(grant1.token, isNot(equals(grant2.token)));
      expect(store.isAllowed(grant1.token, peerId: 'peer-1'), isTrue);
      expect(store.isAllowed(grant2.token, peerId: 'peer-2'), isTrue);
    });

    test('token not in toString', () {
      final grant = store.mint('peer-1');
      final storeStr = store.toString();
      expect(storeStr, isNot(contains(grant.token)));
    });

    test('default factory uses Random.secure and base64url', () {
      // Without custom factory, should produce valid base64url tokens
      final defaultStore = MediaTokenStore();
      final grant = defaultStore.mint('peer-x');
      // Base64url: 32 bytes = 43 chars, no padding, no + or /
      expect(grant.token.length, equals(43));
      expect(grant.token, isNot(contains('+')));
      expect(grant.token, isNot(contains('/')));
      expect(grant.token, isNot(contains('=')));
    });
  });
}
