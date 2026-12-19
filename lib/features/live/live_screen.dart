/// Live rooms screen — LAN Nearby list, online rooms, one-tap join, host/guest views.
///
/// Three states:
///   • Not hosting / not joined — empty state + discovered LAN rooms +
///     online rooms + code entry fallback + "Open your room".
///   • Hosting — code chip, copy, listeners + kick, end room, online toggle.
///   • Joined as guest — now-playing card, "Live in `<host>`'s room",
///     listeners, leave room.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../connect/data/lan_room_discovery.dart';
import '../connect/data/ws_room_discovery.dart';
import '../connect/data/connect_providers.dart';
import '../connect/domain/live_room_guest_controller.dart';
import '../connect/domain/connect_host_controller.dart';
import '../../core/platform/file_channel.dart';
import 'live_invite.dart';
import 'live_providers.dart';
import 'widgets/live_home_view.dart';
import 'widgets/live_host_view.dart';
import 'widgets/live_guest_view.dart';
import 'widgets/live_qr_dialog.dart';
import 'widgets/live_qr_scanner.dart';

/// Route name for the Live screen.
const liveRouteName = 'live';

/// The Live rooms screen.
///
/// Push route: `/live` (pushed over the shell like `/identify`).
class LiveScreen extends ConsumerStatefulWidget {
  const LiveScreen({super.key});

  static const routePath = '/live';

  @override
  ConsumerState<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends ConsumerState<LiveScreen> {
  RoomDiscovery? _discovery;
  List<RoomDiscoveryRoom> _tcpRooms = const [];
  bool _scanning = false;
  Timer? _rescanTimer;
  bool _initialInviteHandled = false;

  /// All discovered rooms (UDP + TCP), deduped by code.
  List<RoomDiscoveryRoom> get _allRooms {
    final udp = _discovery?.rooms ?? const [];
    final tcp = _tcpRooms;
    final byCode = <String, RoomDiscoveryRoom>{};
    for (final r in [...udp, ...tcp]) {
      final existing = byCode[r.code];
      if (existing == null || r.lastSeen.isAfter(existing.lastSeen)) {
        byCode[r.code] = r;
      }
    }
    return byCode.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
  }

  @override
  void initState() {
    super.initState();
    _startClientDiscovery();
    _startTcpDiscovery();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _handleInitialInvite();
  }

  /// Handles an initial invite from deep link query parameters (e.g. /live?code=...).
  /// Only runs once per screen mount.
  void _handleInitialInvite() {
    if (_initialInviteHandled) return;
    final uri = GoRouterState.of(context).uri;
    final params = uri.queryParameters;

    // Check for invite in query params: code, host, port, kind.
    final code = params['code']?.trim();
    final host = params['host']?.trim();
    final portStr = params['port']?.trim();
    final kind = params['kind']?.toLowerCase();

    String? inviteString;
    if (code != null && code.isNotEmpty) {
      if (host != null && host.isNotEmpty && portStr != null) {
        final port = int.tryParse(portStr);
        if (port != null) {
          inviteString = '$code@$host:$port';
        }
      } else if (kind == 'online' || (code.length >= 16 && !code.contains('@'))) {
        inviteString = code;
      } else {
        inviteString = code;
      }
    }

    if (inviteString != null && inviteString.isNotEmpty) {
      _initialInviteHandled = true;
      // Defer to next frame so the build is complete and navigation works.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _joinByCodeEntry(inviteString!);
        }
      });
    }
  }

  @override
  void dispose() {
    _rescanTimer?.cancel();
    _discovery?.stop();
    super.dispose();
  }

  void _startClientDiscovery() {
    RoomDiscovery.startClient(
      listener: _LiveDiscoveryListener(onDiscovered: () {
        if (mounted) setState(() {});
      }),
    ).then((discovery) {
      if (mounted) _discovery = discovery;
    });
  }

  /// WebSocket discovery fallback — probes the local subnet(s) for hosts
  /// advertising over the Connect WebSocket on port 8787 (works on hotspots
  /// where UDP broadcast is blocked). Re-runs every few seconds until a room
  /// shows up, so the user never has to tap anything.
  Future<void> _startTcpDiscovery() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final rooms = await probeWsSubnet();
      if (!mounted) return;
      setState(() {
        _tcpRooms = rooms;
        _scanning = false;
      });
      _rescanTimer = Timer(Duration(seconds: rooms.isEmpty ? 4 : 8), () {
        if (mounted) _startTcpDiscovery();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _scanning = false);
      _rescanTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) _startTcpDiscovery();
      });
    }
  }

  /// Manual rescan (tap "Scanning…" / refresh).
  void _rescanNow() {
    _rescanTimer?.cancel();
    _startTcpDiscovery();
  }

  /// Joins a discovered room. Supplies the address from discovery and the
  /// code from the room; display name comes from the device name provider.
  Future<void> _joinDiscovered(RoomDiscoveryRoom room) async {
    final guest = ref.read(liveRoomGuestProvider);
    if (guest.status == LiveRoomStatus.connecting ||
        guest.status == LiveRoomStatus.joining) {
      return;
    }
    final displayName = ref.read(connectDeviceNameProvider);
    await ref.read(liveRoomGuestProvider.notifier).join(
      host: room.ip,
      port: room.port,
      code: room.code,
      displayName: displayName,
    );
    if (mounted) setState(() {});
  }

  /// Opens a live room on this host and starts advertising it over LAN UDP
  /// and TCP discovery.
  Future<void> _openLiveRoom() async {
    await ref.read(connectHostProvider.notifier).openLiveRoom();
    if (mounted) setState(() {});
  }

  /// Ends the open live room.
  Future<void> _closeLiveRoom() async {
    await ref.read(connectHostProvider.notifier).closeLiveRoom();
    if (mounted) setState(() {});
  }

  /// Kicks a room guest by peer id.
  Future<void> _kickGuest(String peerId) async {
    await ref.read(connectHostProvider.notifier).kickRoomGuest(peerId);
    if (mounted) setState(() {});
  }

  /// Toggles "Allow remote friends" setting.
  Future<void> _toggleRemoteFriends() async {
    final store = ref.read(connectStoreProvider);
    final current = await store.loadAllowRemoteFriends();
    await store.setAllowRemoteFriends(!current);
    // The controller's reloadHostSettings will handle starting/stopping online room.
    await ref.read(connectHostProvider.notifier).reloadHostSettings();
    if (mounted) setState(() {});
  }

  /// Joins a room from a typed code, code@ip:port, online invite code, or invite link.
  Future<void> _joinByCodeEntry(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    final guest = ref.read(liveRoomGuestProvider);
    if (guest.status == LiveRoomStatus.connecting ||
        guest.status == LiveRoomStatus.joining) {
      return;
    }
    final displayName = ref.read(connectDeviceNameProvider);

    // 1. Parse via LiveInvite (handles links, legacy forms, bare codes).
    final invite = LiveInvite.parse(trimmed);
    if (invite == null) {
      await _showHostNeededDialog();
      return;
    }

    // 2. If it's a bare LAN code (isLan but no host), check discovered rooms first.
    if (invite.isLan && invite.lanHost == null) {
      final matchedRoom = _allRooms
          .where((r) => r.code.toUpperCase() == invite.code.toUpperCase())
          .firstOrNull;
      if (matchedRoom != null) {
        await _joinDiscovered(matchedRoom);
        return;
      }
      await _showHostNeededDialog();
      return;
    }

    // 3. Handle based on invite type.
    if (invite.isLan) {
      final host = invite.lanHost ?? '';
      final port = invite.lanPort ?? 8787;
      await ref.read(liveRoomGuestProvider.notifier).join(
        host: host,
        port: port,
        code: invite.code,
        displayName: displayName,
      );
      if (mounted) setState(() {});
      return;
    }

    if (invite.isOnline) {
      await ref.read(liveRoomGuestProvider.notifier).joinRemote(
        code: invite.code,
        displayName: displayName,
      );
      if (mounted) setState(() {});
      return;
    }
  }

  /// Explains the required host address when a bare code could not be matched
  /// to a nearby discovered room.
  Future<void> _showHostNeededDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Host address needed'),
        content: const Text(
          'Type the full address as code@ip:port, e.g. '
          'PN5KWK@192.168.1.42:8787, or tap a discovered room nearby. '
          'Or paste an online invite code or invite link.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Copies the LAN code to clipboard.
  void _copyLanCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied LAN code: $code')),
    );
  }

  /// Copies the online invite code to clipboard.
  void _copyOnlineCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied online invite code')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hostState = ref.watch(connectHostProvider);
    final guestState = ref.watch(liveRoomGuestProvider);
    final liveRoom = hostState.liveRoom;

    final isJoined = guestState.status == LiveRoomStatus.joined;

    // Host hint: local file playing while remote (relay) guests are in.
    final playback = hostState.playback;
    final mediaId = playback.mediaId ?? '';
    final currentTrackIsLocal = !mediaId.startsWith('youtube:') &&
        ((playback.trackId ?? 0) > 0 || mediaId.startsWith('local:'));

    // Pick best LAN IP for the QR invite (prefer private ranges).
    final lanHost = _preferredLanHost(hostState.addresses);
    final lanPort = hostState.port;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live rooms'),
        actions: [
          if (liveRoom != null && liveRoom.isOpen)
            IconButton(
              tooltip: 'End room',
              icon: const Icon(Icons.stop_circle),
              onPressed: _closeLiveRoom,
            ),
        ],
      ),
      body: liveRoom != null && liveRoom.isOpen
          ? LiveHostView(
              room: liveRoom,
              currentTrackIsLocal: currentTrackIsLocal,
              onKick: _kickGuest,
              onEnd: _closeLiveRoom,
              onToggleRemote: _toggleRemoteFriends,
              onCopyLanCode: () => _copyLanCode(liveRoom.code),
              onCopyOnlineCode: () => _copyOnlineCode(liveRoom.onlineCode ?? ''),
              onShowQr: () => _showQrSheet(liveRoom, lanHost, lanPort),
              lanHost: lanHost,
              lanPort: lanPort,
            )
          : isJoined
              ? LiveGuestView(state: guestState, onLeave: () {
                  ref.read(liveRoomGuestProvider.notifier).leave();
                  if (mounted) setState(() {});
                })
              : LiveHomeView(
                  rooms: _allRooms,
                  scanning: _scanning,
                  joining:
                      guestState.status == LiveRoomStatus.connecting ||
                      guestState.status == LiveRoomStatus.joining,
                  joinError: guestState.error,
                  onRescan: _rescanNow,
                  onJoin: _joinDiscovered,
                  onOpenRoom: _openLiveRoom,
                  onJoinCode: _joinByCodeEntry,
                  onScanQr: _onScanQr,
                ),
    );
  }

  /// Picks the best LAN IPv4 address for sharing (prefers private ranges).
  String _preferredLanHost(List<String> addresses) {
    String? best;
    var bestRank = 100;
    for (final raw in addresses) {
      final address = raw.trim();
      if (address.isEmpty) continue;
      final rank = _addressRank(address);
      if (rank < bestRank) {
        best = address;
        bestRank = rank;
      }
    }
    return best ?? '';
  }

  int _addressRank(String address) {
    if (address.startsWith('192.168.')) return 0;
    if (address.startsWith('10.')) return 1;
    if (_private172Pattern.hasMatch(address)) return 2;
    if (address.startsWith('169.254.')) return 6;
    if (address.startsWith('127.')) return 7;
    return 3;
  }

  static final RegExp _private172Pattern = RegExp(r'^172\.(1[6-9]|2\d|3[01])\.');

  void _showQrSheet(LiveRoomInfo room, String lanHost, int lanPort) {
    final fileChannel = FileChannel();
    showLiveQrSheet(
      context: context,
      lanCode: room.code,
      lanHost: lanHost.isNotEmpty ? lanHost : null,
      lanPort: lanPort,
      onlineCode: room.onlineCode,
      allowRemote: room.allowRemote,
      fileChannel: fileChannel,
    );
  }

  /// Opens the QR scanner and processes the scanned result.
  Future<void> _onScanQr() async {
    final launcher = ref.read(liveQrScanLauncherProvider);
    final result = await launcher(context);
    if (result != null && mounted) {
      await _joinByCodeEntry(result);
    }
  }
}

/// Listener for client discovery callbacks.
class _LiveDiscoveryListener implements RoomDiscoveryListener {
  _LiveDiscoveryListener({required this.onDiscovered});

  final VoidCallback onDiscovered;

  @override
  void onRoomDiscovered(RoomDiscoveryRoom room) => onDiscovered();

  @override
  void onRoomExpired(String code) {}

  @override
  void onDiscoveryStarted() {}

  @override
  void onDiscoveryStopped() {}
}