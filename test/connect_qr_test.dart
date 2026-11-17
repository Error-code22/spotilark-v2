import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/domain/connect_qr.dart';
import 'package:spotilark/features/connect/domain/connect_relay_models.dart';

void main() {
  group('ConnectQrPayload', () {
    test('round-trips host, port, code and expiry', () {
      final expiry = DateTime.utc(2026, 11, 16, 12, 5);
      final payload = ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '123456',
        expiresAt: expiry,
      );

      final raw = payload.encode();
      expect(raw, startsWith('spotilark://connect?'));
      expect(raw, contains('v=1'));
      expect(raw, contains('host=192.168.1.20'));
      expect(raw, contains('port=8787'));
      expect(raw, contains('code=123456'));
      expect(raw, contains('exp=1794830700'));

      final parsed = ConnectQrPayload.tryParse(raw);
      expect(parsed, isNotNull);
      expect(parsed!.host, '192.168.1.20');
      expect(parsed.port, 8787);
      expect(parsed.code, '123456');
      expect(parsed.expiresAt?.toUtc(), expiry);
    });

    test('round-trips relay channel, pairing token and host id', () {
      const channelId = '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60';
      final token = 'ab' * 32;
      final hostId = 'A' * 43;
      final payload = ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '123456',
        relay: const ConnectRelayChannel(channelId: channelId),
        relayToken: token,
        hostId: hostId,
      );

      final raw = payload.encode();
      expect(raw, contains('relay=$channelId'));
      expect(raw, contains('rtoken=$token'));
      expect(raw, contains('hid=$hostId'));
      expect(raw, isNot(contains('rsecret')));

      final parsed = ConnectQrPayload.tryParse(raw);
      expect(parsed, isNotNull);
      expect(parsed!.relay, const ConnectRelayChannel(channelId: channelId));
      expect(parsed.relay!.topic, 'connect:$channelId');
      expect(parsed.relay!.isValid, isTrue);
      expect(parsed.relayToken, token);
      expect(
        connectRelayPairingTokenPattern.hasMatch(parsed.relayToken!),
        true,
      );
      expect(parsed.hostId, hostId);
    });

    test('relay and pairing token must arrive together', () {
      const channelId = '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60';
      final token = '0123456789abcdef' * 4;

      String raw({String? relay, String? rtoken, String? rsecret}) {
        return Uri(
          scheme: 'spotilark',
          host: 'connect',
          queryParameters: <String, String>{
            'v': '1',
            'host': '192.168.1.20',
            'port': '8787',
            'code': '123456',
            'relay': ?relay,
            'rtoken': ?rtoken,
            'rsecret': ?rsecret,
          },
        ).toString();
      }

      expect(ConnectQrPayload.tryParse(raw(relay: channelId)), isNull);
      expect(ConnectQrPayload.tryParse(raw(rtoken: token)), isNull);
      expect(ConnectQrPayload.tryParse(raw()), isNotNull);
      expect(
        ConnectQrPayload.tryParse(raw(relay: channelId, rtoken: token)),
        isNotNull,
      );

      // Malformed relay blocks reject the whole payload instead of quietly
      // downgrading to LAN.
      expect(
        ConnectQrPayload.tryParse(raw(relay: 'not-a-uuid', rtoken: token)),
        isNull,
      );
      expect(ConnectQrPayload.tryParse(raw(relay: '', rtoken: token)), isNull);
      expect(
        ConnectQrPayload.tryParse(raw(relay: channelId, rtoken: token * 2)),
        isNull,
        reason: 'tokens are exactly 64 characters',
      );
      expect(
        ConnectQrPayload.tryParse(
          raw(relay: channelId, rtoken: token.toUpperCase()),
        ),
        isNull,
        reason: 'tokens are lowercase hex',
      );
      expect(
        ConnectQrPayload.tryParse(raw(relay: channelId, rtoken: 'zz' * 32)),
        isNull,
        reason: 'tokens are hex',
      );
    });

    test('rejects the old rsecret payload', () {
      const channelId = '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60';
      final token = 'ab' * 32;
      final base =
          'spotilark://connect?v=1&host=192.168.1.20&port=8787&code=123456';

      expect(
        ConnectQrPayload.tryParse('$base&rsecret=${'A' * 43}'),
        isNull,
        reason: 'no silent LAN downgrade',
      );
      expect(
        ConnectQrPayload.tryParse(
          '$base&relay=$channelId&rtoken=$token&rsecret=${'A' * 43}',
        ),
        isNull,
      );
    });

    test('host id must be a non-empty safe device id', () {
      const channelId = '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60';
      final token = 'ab' * 32;

      String raw(String hid) {
        return Uri(
          scheme: 'spotilark',
          host: 'connect',
          queryParameters: <String, String>{
            'v': '1',
            'host': '192.168.1.20',
            'port': '8787',
            'code': '123456',
            'relay': channelId,
            'rtoken': token,
            'hid': hid,
          },
        ).toString();
      }

      expect(ConnectQrPayload.tryParse(raw('A' * 43))?.hostId, 'A' * 43);
      expect(ConnectQrPayload.tryParse(raw('')), isNull);
      expect(ConnectQrPayload.tryParse(raw('short-id')), isNull);
      expect(ConnectQrPayload.tryParse(raw('A' * 42 + '!')), isNull);
      expect(ConnectQrPayload.tryParse(raw('A' * 129)), isNull);
    });

    test('ignores unknown query parameters', () {
      const channelId = '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60';
      final token = 'ab' * 32;
      final parsed = ConnectQrPayload.tryParse(
        'spotilark://connect?v=1&host=192.168.1.20&port=8787&code=123456'
        '&relay=$channelId&rtoken=$token&future=1',
      );
      expect(parsed, isNotNull);
      expect(parsed!.relay?.channelId, channelId);
      expect(parsed.relayToken, token);
    });

    test('expiry is optional', () {
      final parsed = ConnectQrPayload.tryParse(
        const ConnectQrPayload(
          host: 'studio-pc.local',
          port: 9000,
          code: '654321',
        ).encode(),
      );
      expect(parsed, isNotNull);
      expect(parsed!.host, 'studio-pc.local');
      expect(parsed.port, 9000);
      expect(parsed.code, '654321');
      expect(parsed.expiresAt, isNull);
    });

    test('rejects wrong scheme, authority, version and path', () {
      const valid =
          'spotilark://connect?v=1&host=192.168.1.20&port=8787&code=123456';
      expect(ConnectQrPayload.tryParse(valid), isNotNull);

      expect(
        ConnectQrPayload.tryParse(
          'https://connect?v=1&host=192.168.1.20&port=8787&code=123456',
        ),
        isNull,
      );
      expect(
        ConnectQrPayload.tryParse(
          'spotilark://pair?v=1&host=192.168.1.20&port=8787&code=123456',
        ),
        isNull,
      );
      expect(
        ConnectQrPayload.tryParse(
          'spotilark://connect?v=2&host=192.168.1.20&port=8787&code=123456',
        ),
        isNull,
      );
      expect(
        ConnectQrPayload.tryParse(
          'spotilark://connect/pair?v=1&host=192.168.1.20&port=8787&code=123456',
        ),
        isNull,
      );
    });

    test('rejects unsafe or malformed hosts', () {
      String raw(String host) =>
          'spotilark://connect?v=1&host=${Uri.encodeQueryComponent(host)}'
          '&port=8787&code=123456';

      expect(ConnectQrPayload.tryParse(raw('ws://evil.test')), isNull);
      expect(ConnectQrPayload.tryParse(raw('http://192.168.1.20')), isNull);
      expect(ConnectQrPayload.tryParse(raw('fe80::1')), isNull);
      expect(ConnectQrPayload.tryParse(raw('')), isNull);
      expect(ConnectQrPayload.tryParse(raw('999.1.1.1')), isNull);
      expect(ConnectQrPayload.tryParse(raw('192.168.1.20/connect')), isNull);
      expect(ConnectQrPayload.tryParse(raw('-bad-.local')), isNull);
      expect(
        ConnectQrPayload.tryParse(raw('a' * 64 + '.local')),
        isNull,
        reason: 'DNS labels are capped at 63 characters',
      );
    });

    test('accepts a valid IPv4 or hostname', () {
      String raw(String host) =>
          'spotilark://connect?v=1&host=${Uri.encodeQueryComponent(host)}'
          '&port=8787&code=123456';

      expect(ConnectQrPayload.tryParse(raw('10.0.0.7'))?.host, '10.0.0.7');
      expect(
        ConnectQrPayload.tryParse(raw('studio-pc.local'))?.host,
        'studio-pc.local',
      );
    });

    test('rejects bad ports, codes and expiry values', () {
      String raw({String port = '8787', String code = '123456', String? exp}) {
        return 'spotilark://connect?v=1&host=192.168.1.20&port=$port'
            '&code=$code${exp == null ? '' : '&exp=$exp'}';
      }

      expect(ConnectQrPayload.tryParse(raw(port: '0')), isNull);
      expect(ConnectQrPayload.tryParse(raw(port: '65536')), isNull);
      expect(ConnectQrPayload.tryParse(raw(port: 'abc')), isNull);
      expect(ConnectQrPayload.tryParse(raw(code: '12345')), isNull);
      expect(ConnectQrPayload.tryParse(raw(code: '12345a')), isNull);
      expect(ConnectQrPayload.tryParse(raw(exp: 'abc')), isNull);
      expect(ConnectQrPayload.tryParse(raw(exp: '-1')), isNull);
    });

    test('expiry check allows a small clock-skew grace', () {
      final expiry = DateTime.utc(2026, 11, 16, 12, 0);
      final payload = ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '123456',
        expiresAt: expiry,
      );

      expect(
        payload.isExpired(expiry.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(payload.isExpired(expiry), isFalse);
      expect(
        payload.isExpired(expiry.add(connectQrExpiryGrace)),
        isFalse,
        reason: 'the grace is inclusive',
      );
      expect(
        payload.isExpired(
          expiry.add(connectQrExpiryGrace).add(const Duration(seconds: 1)),
        ),
        isTrue,
      );

      const noExpiry = ConnectQrPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '123456',
      );
      expect(noExpiry.isExpired(DateTime.utc(2030)), isFalse);
    });
  });

  group('ConnectRelayPairing', () {
    test('validates a 64-char lowercase hex token and round-trips JSON', () {
      const channel = ConnectRelayChannel(
        channelId: '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60',
        ownerId: 'account-1',
        hostDeviceId: 'host-device-1',
      );
      final pairing = ConnectRelayPairing(channel: channel, token: 'ab' * 32);

      expect(pairing.isValid, isTrue);
      expect(ConnectRelayPairing.fromJson(pairing.toJson()), pairing);
      expect(pairing.toString(), isNot(contains(pairing.token)));
    });

    test('rejects malformed tokens and channels', () {
      const channel = ConnectRelayChannel(
        channelId: '7a1c9f2e-3b4d-4c5e-8f6a-1b2c3d4e5f60',
      );

      expect(
        const ConnectRelayPairing(channel: channel, token: '').isValid,
        isFalse,
      );
      expect(
        ConnectRelayPairing(channel: channel, token: 'AB' * 32).isValid,
        isFalse,
      );
      expect(
        ConnectRelayPairing(channel: channel, token: 'zz' * 32).isValid,
        isFalse,
      );
      expect(
        const ConnectRelayPairing(
          channel: ConnectRelayChannel(channelId: 'not-a-uuid'),
          token: '',
        ).isValid,
        isFalse,
      );
    });
  });

  group('ConnectRelayMember', () {
    test('reads status, account fields and legacy is_active', () {
      final pending = ConnectRelayMember.fromJson(<String, dynamic>{
        'device_id': 'phone-1',
        'user_id': 'account-1',
        'email': 'user@example.com',
        'display_name': 'Pixel',
        'platform': 'android',
        'role': 'client',
        'status': 'pending',
      });
      expect(pending.isPending, isTrue);
      expect(pending.isActive, isFalse);
      expect(pending.isBlocked, isFalse);
      expect(pending.isHost, isFalse);
      expect(pending.userId, 'account-1');
      expect(pending.email, 'user@example.com');
      expect(pending.platform, 'android');

      final legacyActive = ConnectRelayMember.fromJson(<String, dynamic>{
        'device_id': 'phone-2',
        'is_active': true,
      });
      expect(legacyActive.isActive, isTrue);

      final legacyBlocked = ConnectRelayMember.fromJson(<String, dynamic>{
        'device_id': 'phone-3',
        'is_active': false,
      });
      expect(legacyBlocked.isBlocked, isTrue);

      final tolerant = ConnectRelayMember.fromJson(<String, dynamic>{
        'device_id': 'phone-4',
      });
      expect(tolerant.isActive, isTrue);
      expect(tolerant.email, isEmpty);
      expect(tolerant.role, 'client');

      const host = ConnectRelayMember(
        deviceId: 'pc-1',
        displayName: 'Studio PC',
        role: 'host',
      );
      expect(host.isHost, isTrue);
    });
  });

  group('preferredConnectHost', () {
    test('prefers ordinary private LAN ranges over VPN and loopback', () {
      expect(
        preferredConnectHost([
          '127.0.0.1',
          '100.101.102.103',
          '10.0.0.7',
          '172.20.1.5',
          '192.168.1.20',
        ]),
        '192.168.1.20',
      );
      expect(
        preferredConnectHost(['100.101.102.103', '172.20.1.5', '10.0.0.7']),
        '10.0.0.7',
      );
      expect(
        preferredConnectHost(['127.0.0.1', '100.101.102.103']),
        '100.101.102.103',
      );
      expect(preferredConnectHost(['127.0.0.1']), '127.0.0.1');
    });

    test('ignores blank entries and preserves the first best candidate', () {
      expect(
        preferredConnectHost(['', '  ', '192.168.1.20 ', '192.168.1.21']),
        '192.168.1.20',
      );
      expect(preferredConnectHost([]), isNull);
    });
  });
}
