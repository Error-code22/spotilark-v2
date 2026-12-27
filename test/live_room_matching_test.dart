import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/data/lan_room_discovery.dart';
import 'package:spotilark/features/connect/data/live_room_relay.dart';
import 'package:spotilark/features/live/live_room_matching.dart';

LiveRoomListItem _online({
  String roomId = '11111111-1111-1111-1111-111111111111',
  String hostName = 'Studio PC',
}) {
  return LiveRoomListItem(
    roomId: roomId,
    code: 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdEfG',
    name: hostName,
    hostUserId: 'user-1',
    createdAt: DateTime.utc(2026, 12, 20, 12),
    hostName: hostName,
    guestCount: 0,
  );
}

RoomDiscoveryRoom _nearby({
  String code = 'K7M2QX',
  String hostName = 'Studio PC',
  String? onlineRoomId,
}) {
  return RoomDiscoveryRoom(
    code: code,
    hostName: hostName,
    ip: '192.168.137.1',
    port: 8787,
    onlineRoomId: onlineRoomId,
    lastSeen: DateTime.now(),
  );
}

void main() {
  test('matches a relay room to the nearby LAN room by online room id', () {
    final online = _online(hostName: 'Studio PC (renamed)');
    final lan = _nearby(hostName: 'Studio PC', onlineRoomId: online.roomId);

    expect(
      nearbyRoomForOnlineRoom(online, [lan]),
      same(lan),
    );
  });

  test('falls back to host name when discovery has no online room id', () {
    final online = _online(hostName: 'Studio PC');
    final lan = _nearby(hostName: ' studio pc ');

    expect(nearbyRoomForOnlineRoom(online, [lan]), same(lan));
  });

  test('does not match a different host or a blank host name', () {
    final other = _nearby(code: 'ABCDEF', hostName: 'Kitchen Laptop');

    expect(nearbyRoomForOnlineRoom(_online(), [other]), isNull);
    expect(
      nearbyRoomForOnlineRoom(
        _online(hostName: ''),
        [_nearby(hostName: '')],
      ),
      isNull,
    );
  });
}
