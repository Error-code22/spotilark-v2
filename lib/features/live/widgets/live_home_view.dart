/// Home view: empty state, Nearby list, Online rooms list, code entry, "Open your room".
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connect/data/lan_room_discovery.dart';
import '../../../core/auth/account_providers.dart';
import 'live_online_rooms.dart';
import 'live_qr_scanner.dart';

class LiveHomeView extends ConsumerStatefulWidget {
  const LiveHomeView({
    required this.rooms,
    required this.scanning,
    required this.joining,
    required this.joinError,
    required this.onRescan,
    required this.onJoin,
    required this.onOpenRoom,
    required this.onJoinCode,
    required this.onScanQr,
    super.key,
  });

  final List<RoomDiscoveryRoom> rooms;
  final bool scanning;
  final bool joining;
  final String? joinError;
  final VoidCallback onRescan;
  final ValueChanged<RoomDiscoveryRoom> onJoin;
  final VoidCallback onOpenRoom;
  final ValueChanged<String> onJoinCode;
  final VoidCallback onScanQr;

  @override
  ConsumerState<LiveHomeView> createState() => LiveHomeViewState();
}

class LiveHomeViewState extends ConsumerState<LiveHomeView> {
  final _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _joinByCode() {
    final raw = _codeController.text.trim();
    if (raw.isEmpty) return;
    widget.onJoinCode(raw);
  }

  @override
  Widget build(BuildContext context) {
    final isSignedIn = ref.watch(accountGatewayProvider)?.currentUser != null;
    final scanSupported = ref.watch(liveQrScanSupportedProvider);

    final isEmpty = widget.rooms.isEmpty;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        if (widget.joining) ...[
          const Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(child: Text('Joining the room…')),
            ],
          ),
          const SizedBox(height: 16),
        ] else if (widget.joinError != null) ...[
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
                    widget.joinError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        // Empty state — exact copy from M13 §8/§9.
        if (isEmpty) ...[
          _EmptyState(scanning: widget.scanning, onRescan: widget.onRescan),
          const SizedBox(height: 24),
        ] else ...[
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Rooms nearby',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
              if (widget.scanning)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: 'Scan again',
                  icon: const Icon(Icons.refresh),
                  onPressed: widget.onRescan,
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...widget.rooms.map((room) => _NearbyRoomTile(room: room, onTap: () => widget.onJoin(room))),
          const SizedBox(height: 24),
        ],
        // Online rooms section (signed in only).
        if (isSignedIn) ...[
          const Divider(),
          const SizedBox(height: 16),
          LiveOnlineRoomsSection(
            onJoin: widget.onJoinCode,
            nearbyRooms: widget.rooms,
          ),
          const SizedBox(height: 24),
        ],
        const Divider(),
        const SizedBox(height: 16),
        // Join by code, code@ip:port, invite link, or scan QR.
        Row(
          children: [
            if (scanSupported) ...[
              IconButton(
                tooltip: 'Scan QR code',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: widget.onScanQr,
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: TextField(
                controller: _codeController,
                decoration: const InputDecoration(
                  labelText: 'Room code, invite link or code@ip:port',
                  hintText: 'K7M2QX or spotilark://live?code=... or K7M2QX@192.168.1.42:8787',
                  prefixIcon: Icon(Icons.input),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _joinByCode(),
                textCapitalization: TextCapitalization.characters,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _joinByCode,
              child: const Text('Join'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: widget.onOpenRoom,
          icon: const Icon(Icons.add),
          label: const Text('Open your room'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Anyone on the same Wi-Fi can tap Join. No accounts, no codes to type.',
          style: TextStyle(fontSize: 13, color: Colors.grey),
        ),
        if (!isSignedIn) ...[
          const SizedBox(height: 12),
          Text(
            'Sign in to join rooms from anywhere.',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.scanning, required this.onRescan});

  final bool scanning;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.groups, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          const Text(
            'No rooms are live right now',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Open a room for friends to listen with you, '
            'or enter a code if someone invited you.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey),
          ),
          const SizedBox(height: 20),
          if (scanning)
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text(
                  'Looking for rooms nearby…',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ],
            )
          else
            TextButton.icon(
              onPressed: onRescan,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Scan again'),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _NearbyRoomTile extends StatelessWidget {
  const _NearbyRoomTile({
    required this.room,
    required this.onTap,
  });

  final RoomDiscoveryRoom room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final age = now.difference(room.lastSeen).inSeconds;
    final fresh = age < 10;

    return ListTile(
      leading: const Icon(Icons.devices_other, color: Colors.blueGrey),
      title: Text(room.hostName),
      subtitle: Text(
        '${room.nowPlaying ?? 'Live room'}  •  ${room.ip}:${room.port}',
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!fresh) const Icon(Icons.access_time, size: 16, color: Colors.grey),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}