/// Online rooms section for the Live home view.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connect/data/connect_providers.dart';
import '../../connect/data/lan_room_discovery.dart';
import '../../connect/data/live_room_relay.dart';
import '../../../core/auth/account_providers.dart';
import '../live_room_matching.dart';

/// Widget that shows the "Live now" online rooms list.
class LiveOnlineRoomsSection extends ConsumerStatefulWidget {
  const LiveOnlineRoomsSection({
    required this.onJoin,
    this.nearbyRooms = const <RoomDiscoveryRoom>[],
    super.key,
  });

  final ValueChanged<String> onJoin;

  /// Rooms discovered on this Wi-Fi. Online rows for the same host are hidden
  /// because the nearby room is the better transport (local files work).
  final List<RoomDiscoveryRoom> nearbyRooms;

  @override
  ConsumerState<LiveOnlineRoomsSection> createState() => LiveOnlineRoomsSectionState();
}

class LiveOnlineRoomsSectionState extends ConsumerState<LiveOnlineRoomsSection> {
  List<LiveRoomListItem> _rooms = const [];
  Timer? _pollTimer;
  bool _loading = false;
  String? _error;
  LiveRoomRelayApi? _relay;

  @override
  void initState() {
    super.initState();
    _initRelay();
    _pollRooms();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) => _pollRooms());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _relay?.dispose();
    super.dispose();
  }

  void _initRelay() {
    final account = ref.read(accountGatewayProvider);
    if (account == null || !account.isConfigured || account.currentUser == null) {
      return;
    }
    _relay = LiveRoomRelay(
      account: account,
      store: ref.read(connectStoreProvider),
    );
  }

  Future<void> _pollRooms() async {
    if (_loading || _relay == null) return;
    if (!mounted) return;

    setState(() => _loading = true);
    try {
      final rooms = await _relay!.browseRooms();
      if (mounted) {
        setState(() {
          _rooms = rooms;
          _error = null;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSignedIn = ref.watch(accountGatewayProvider)?.currentUser != null;

    if (!isSignedIn) {
      return const SizedBox.shrink();
    }

    // A host seen on this Wi-Fi is also listed under "Rooms nearby" (LAN).
    // Hide its relay row here so the same room does not appear twice and the
    // user does not accidentally join the relay transport, where host-local
    // files are silent.
    final visibleRooms = <LiveRoomListItem>[
      for (final room in _rooms)
        if (nearbyRoomForOnlineRoom(room, widget.nearbyRooms) == null) room,
    ];
    final onlyNearbyMatches =
        visibleRooms.isEmpty && _rooms.isNotEmpty && !_loading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Live now',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
            if (_loading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh, size: 20),
                onPressed: _pollRooms,
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Could not load online rooms.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (visibleRooms.isEmpty && !_loading) ...[
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                onlyNearbyMatches
                    ? 'Rooms on your Wi-Fi are listed above.'
                    : 'No online rooms right now.',
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ] else ...[
          ...visibleRooms.map((room) => _OnlineRoomTile(
                room: room,
                onTap: () => widget.onJoin(room.code),
              )),
        ],
      ],
    );
  }
}

class _OnlineRoomTile extends StatelessWidget {
  const _OnlineRoomTile({
    required this.room,
    required this.onTap,
  });

  final LiveRoomListItem room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.public, color: Colors.blue),
      title: Text(room.hostName.isNotEmpty ? room.hostName : 'Online room'),
      subtitle: Text(
        '${room.guestCount} listener${room.guestCount == 1 ? '' : 's'}  •  ${room.name.isNotEmpty ? room.name : 'Live'}',
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}