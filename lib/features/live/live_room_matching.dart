/// Matches a Supabase "Live now" room to a LAN room discovered on this Wi-Fi.
///
/// When a host offers both transports, LAN is preferred: it is lower latency
/// and it can stream the host's local files, while relay rooms cannot. The
/// host advertises its online-room id in discovery responses, so the match is
/// exact even when two devices share a display name.
library;

import '../connect/data/lan_room_discovery.dart';
import '../connect/data/live_room_relay.dart';

/// Returns the nearby LAN room backing [online], or null when the host is not
/// visible on this network.
RoomDiscoveryRoom? nearbyRoomForOnlineRoom(
  LiveRoomListItem online,
  Iterable<RoomDiscoveryRoom> nearby,
) {
  final onlineRoomId = online.roomId.trim();
  if (onlineRoomId.isNotEmpty) {
    for (final room in nearby) {
      if (room.onlineRoomId?.trim() == onlineRoomId) return room;
    }
  }

  // Older hosts do not advertise their online-room id over UDP discovery.
  // Fall back to the host display name, which is what the online room row
  // stores as its name.
  final hostName = online.hostName.trim().toLowerCase();
  if (hostName.isEmpty) return null;
  for (final room in nearby) {
    if (room.hostName.trim().toLowerCase() == hostName) return room;
  }
  return null;
}
