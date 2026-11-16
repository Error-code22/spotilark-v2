import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/domain/connect_qr.dart';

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
