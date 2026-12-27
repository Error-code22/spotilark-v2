/// WebSocket-based LAN room discovery, used as a fallback when UDP broadcast
/// is blocked (e.g. mobile hotspot AP isolation).
///
/// Probes the Connect WebSocket on port 8787 — the same port Connect already
/// uses, so no new firewall rule is needed. The client connects to
/// `ws://<ip>:8787/connect`, sends a discovery probe, and reads the host's
/// discovery response if a live room is open.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/connect_protocol.dart';
import 'lan_room_discovery.dart';

/// WS port for room discovery fallback — same as Connect's WebSocket port.
const int wsDiscoveryPort = 8787;

/// How long to wait for a single host to answer a probe.
const Duration _probeTimeout = Duration(milliseconds: 800);

/// How many hosts to probe concurrently.
const int _probeConcurrency = 64;

/// Probe a single host for a live room over the Connect WebSocket.
///
/// Returns the discovered [RoomDiscoveryRoom] if the host has an open room,
/// or null if the host is absent, refused, or is not hosting.
Future<RoomDiscoveryRoom?> probeWsHost({
  required String ip,
  required int port,
  Duration timeout = _probeTimeout,
}) async {
  WebSocket? socket;
  try {
    socket = await WebSocket.connect(
      'ws://$ip:$port/connect',
    ).timeout(timeout);

    final completer = Completer<RoomDiscoveryRoom?>();

    socket.listen(
      (data) {
        if (completer.isCompleted) return;
        try {
          final decoded = ConnectMessage.decode(
            jsonDecode(data as String) as Map<String, dynamic>,
          );
          if (decoded is ConnectDiscoveryResponse) {
            // An empty code means the host is reachable but not hosting.
            completer.complete(
              decoded.code.isEmpty ? null : _responseToRoom(decoded, ip, port),
            );
          }
        } catch (_) {
          // Not a discovery frame (e.g. a hello) — keep listening.
        }
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete(null);
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete(null);
      },
      cancelOnError: true,
    );

    socket.add(
      jsonEncode(<String, dynamic>{
        'v': connectProtocolVersion,
        'type': ConnectDiscoveryProbe.typeName,
        'payload': const <String, dynamic>{},
      }),
    );

    // Await *before* the finally block runs, otherwise the socket is closed
    // while the reply is still in flight and every probe returns null.
    return await completer.future.timeout(timeout, onTimeout: () => null);
  } catch (_) {
    return null;
  } finally {
    await socket?.close();
  }
}

/// Probes the local /24 subnets for Spotilark hosts advertising live rooms
/// over the Connect WebSocket.
///
/// The default gateway of each candidate subnet is probed first: on a phone
/// tethered to a PC's hotspot the PC *is* the gateway, so this usually finds
/// the room in well under a second, without a full sweep.
Future<List<RoomDiscoveryRoom>> probeWsSubnet({
  Duration timeout = _probeTimeout,
}) async {
  final subnets = await _candidateSubnets();
  if (subnets.isEmpty) return const <RoomDiscoveryRoom>[];

  final ownIps = await _privateIpv4Addresses();
  final found = <RoomDiscoveryRoom>[];
  final seen = <String>{};

  // Fast path: the gateway of each candidate subnet.
  await Future.wait([
    for (final subnet in subnets)
      _probe('$subnet.1', timeout, ownIps, found, seen),
  ]);
  if (found.isNotEmpty) return _sorted(found);

  // Full sweep, batched to keep the socket count sane.
  for (final subnet in subnets) {
    for (int start = 2; start <= 254; start += _probeConcurrency) {
      final end = start + _probeConcurrency - 1;
      await Future.wait([
        for (int i = start; i <= end && i <= 254; i++)
          _probe('$subnet.$i', timeout, ownIps, found, seen),
      ]);
      if (found.isNotEmpty) return _sorted(found);
    }
  }

  return _sorted(found);
}

List<RoomDiscoveryRoom> _sorted(List<RoomDiscoveryRoom> rooms) {
  return rooms..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
}

Future<void> _probe(
  String ip,
  Duration timeout,
  Set<String> ownIps,
  List<RoomDiscoveryRoom> found,
  Set<String> seen,
) async {
  if (ownIps.contains(ip) || seen.contains(ip)) return;
  seen.add(ip);
  try {
    final room = await probeWsHost(
      ip: ip,
      port: wsDiscoveryPort,
      timeout: timeout,
    );
    if (room != null) found.add(room);
  } catch (_) {
    // Host absent or refused — expected for most of the sweep.
  }
}

/// Convert a discovery response to a [RoomDiscoveryRoom].
RoomDiscoveryRoom _responseToRoom(
  ConnectDiscoveryResponse response,
  String ip,
  int port,
) {
  return RoomDiscoveryRoom(
    code: response.code,
    hostName: response.hostName,
    ip: ip,
    port: response.port,
    nowPlaying: response.nowPlaying,
    onlineRoomId: response.onlineRoomId,
    lastSeen: DateTime.now(),
  );
}

/// Every private IPv4 address on this device (Wi-Fi, hotspot, cellular, VPN).
Future<Set<String>> _privateIpv4Addresses() async {
  final addresses = <String>{};
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (_isPrivateIpv4(address.address)) addresses.add(address.address);
      }
    }
  } catch (_) {
    // Interface enumeration is unavailable on some platforms.
  }
  return addresses;
}

/// Distinct /24 prefixes to sweep, hotspot-style ranges first.
Future<List<String>> _candidateSubnets() async {
  final addresses = await _privateIpv4Addresses();
  final subnets = <String>{};
  for (final address in addresses) {
    final parts = address.split('.');
    if (parts.length != 4) continue;
    subnets.add('${parts[0]}.${parts[1]}.${parts[2]}');
  }
  final ordered = subnets.toList()
    ..sort((a, b) {
      final rankA = _subnetRank(a);
      final rankB = _subnetRank(b);
      if (rankA != rankB) return rankA.compareTo(rankB);
      return a.compareTo(b);
    });
  return ordered;
}

/// Lower is probed first. `192.168.x` wins because phone hotspots live there.
int _subnetRank(String subnet) {
  if (subnet.startsWith('192.168.')) return 0;
  if (subnet.startsWith('10.')) return 1;
  return 2;
}

bool _isPrivateIpv4(String address) {
  final parts = address.split('.');
  if (parts.length != 4) return false;
  final o1 = int.tryParse(parts[0]);
  final o2 = int.tryParse(parts[1]);
  if (o1 == null || o2 == null) return false;
  if (o1 == 192 && o2 == 168) return true;
  if (o1 == 10) return true;
  if (o1 == 172 && o2 >= 16 && o2 <= 31) return true;
  return false;
}
