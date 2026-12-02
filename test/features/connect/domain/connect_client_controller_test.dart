/// Tests for ConnectClientState media grant storage, mediaUrlFor, and artworkUrlFor.
/// Pure unit tests - no Riverpod provider setup needed.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';

void main() {
  group('ConnectClientState mediaUrlFor', () {
    late DateTime fixedTime;

    setUp(() {
      fixedTime = DateTime.fromMillisecondsSinceEpoch(1_700_000_000_000);
    });

    test('returns null before any grant (no token)', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: null,
        mediaExpiresAtMs: 0,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns null when token is empty', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: '',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns null when expiry is 0', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: 0,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns null when expiry is in the past', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .subtract(const Duration(hours: 1))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns null when host is null', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: null,
        targetPort: 8787,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns null when host is empty', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '',
        targetPort: 8787,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns null when port is null (no targetPort, no pairing)', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: null,
        pairing: null,
      );
      expect(state.mediaUrlFor(123), isNull);
    });

    test('returns exact URL when all fields present with targetPort', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'abc123token',
        mediaExpiresAtMs: DateTime.now()
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );
      final url = state.mediaUrlFor(456);
      expect(url, equals('http://192.168.1.50:8787/media/abc123token/456'));
    });

    test('returns exact URL when all fields present with pairing port', () {
      final pairing = ConnectClientPairing(
        hostId: 'host-123',
        hostName: 'Test PC',
        hostAddress: '192.168.1.50',
        port: 8787,
        token: 'pairing-token',
        pairedAt: DateTime.now(),
      );

      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: DateTime.now()
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: null,
        pairing: pairing,
      );
      final url = state.mediaUrlFor(456);
      expect(url, equals('http://192.168.1.50:8787/media/token/456'));
    });

    test('mediaPort getter prefers targetPort over pairing', () {
      final pairing = ConnectClientPairing(
        hostId: 'host-123',
        hostName: 'Test PC',
        hostAddress: '192.168.1.50',
        port: 8787,
        token: 'pairing-token',
        pairedAt: fixedTime,
      );

      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: 9999,
        pairing: pairing,
      );
      expect(state.mediaPort, equals(9999));
    });

    test('mediaPort getter falls back to pairing when targetPort null', () {
      final pairing = ConnectClientPairing(
        hostId: 'host-123',
        hostName: 'Test PC',
        hostAddress: '192.168.1.50',
        port: 8787,
        token: 'pairing-token',
        pairedAt: fixedTime,
      );

      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: null,
        pairing: pairing,
      );
      expect(state.mediaPort, equals(8787));
    });
  });

  group('ConnectClientState copyWith clearMediaGrant', () {
    late DateTime fixedTime;

    setUp(() {
      fixedTime = DateTime.fromMillisecondsSinceEpoch(1_700_000_000_000);
    });

    test('clearMediaGrant clears token, expiry, and host', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );

      final cleared = state.copyWith(clearMediaGrant: true);

      expect(cleared.mediaToken, isNull);
      expect(cleared.mediaExpiresAtMs, equals(0));
      expect(cleared.mediaHost, isNull);
    });

    test('copyWith without clearMediaGrant preserves grant', () {
      final state = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'token',
        mediaExpiresAtMs: fixedTime
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
      );

      final copied = state.copyWith(status: ConnectClientStatus.idle);

      expect(copied.mediaToken, equals('token'));
      expect(copied.mediaExpiresAtMs, equals(state.mediaExpiresAtMs));
      expect(copied.mediaHost, equals('192.168.1.50'));
    });
  });
}
