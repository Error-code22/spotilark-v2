/// Guest room view: now-playing, "Live in `host`'s room", listeners, leave.
library;

import 'package:flutter/material.dart';

import '../../connect/domain/live_room_guest_controller.dart';

class LiveGuestView extends StatelessWidget {
  const LiveGuestView({
    required this.state,
    required this.onLeave,
    super.key,
  });

  final LiveRoomGuestState state;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final roomState = state.latestRoomState;
    final track = roomState.track;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        // Now-playing card.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.live_tv, color: Colors.red),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Live in ${state.hostName}\'s room',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (track != null) ...[
                Text(
                  track.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  track.artist,
                  style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else ...[
                const Text(
                  'Waiting for host to start...',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // Syncing chip while correcting drift.
              if (state.syncing)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text('Syncing…', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              // Banner for remote guest + local track.
              if (state.isRemote && state.silentForLocalTrack)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blue.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.blue.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.wifi_off, color: Colors.blue),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Local file on the host\'s device. Only guests on '
                          'the host\'s Wi-Fi can hear it; if you are on that '
                          'Wi-Fi, join the room under Rooms nearby.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Listeners (${state.listeners.length})',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        ...state.listeners.map((l) => ListTile(
              leading: Icon(
                l.isHost ? Icons.computer : Icons.person,
                color: l.isHost ? Colors.red : null,
              ),
              title: Text(l.name),
              trailing: l.isHost ? Text('Host', style: TextStyle(fontSize: 12)) : null,
            )),
        const SizedBox(height: 24),
        // Transport disabled — host is the single source of truth.
        const ListTile(
          leading: Icon(Icons.pause_circle, color: Colors.grey),
          title: Text('Only the host can change what\'s playing.'),
          subtitle: Text('Transport controls are disabled while in a room.'),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: onLeave,
          icon: const Icon(Icons.logout),
          label: const Text('Leave room'),
        ),
      ],
    );
  }
}