/// Host view: LAN code chip + copy, "Allow remote friends" card (online code,
/// status, host hint), listeners + kick, end room.
library;

import 'package:flutter/material.dart';

import '../../connect/domain/connect_host_controller.dart';

class LiveHostView extends StatelessWidget {
  const LiveHostView({
    required this.room,
    required this.currentTrackIsLocal,
    required this.onKick,
    required this.onEnd,
    required this.onToggleRemote,
    required this.onCopyLanCode,
    required this.onCopyOnlineCode,
    required this.onShowQr,
    required this.lanHost,
    required this.lanPort,
    super.key,
  });

  final LiveRoomInfo room;

  /// True while the host is playing a library file (not a YouTube track).
  final bool currentTrackIsLocal;

  final ValueChanged<String> onKick;
  final VoidCallback onEnd;
  final VoidCallback onToggleRemote;
  final VoidCallback onCopyLanCode;
  final VoidCallback onCopyOnlineCode;
  final VoidCallback onShowQr;

  /// The host's LAN IPv4 address (empty if not available).
  final String lanHost;

  /// The host's LAN port.
  final int lanPort;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final guests = room.listeners.where((l) => !l.isHost).toList();
    final hasOnlineGuests = guests.any((g) => g.id.startsWith('live:'));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        // Code chip + copy + QR (LAN).
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "You're live",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  // The code is the one thing that must never be clipped, but
                  // on a 320 dp phone the chip plus two icon buttons is wider
                  // than the card. Let the chip take the remaining width and
                  // scale its text down instead of overflowing.
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Text(
                          room.code,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Copy LAN code',
                    icon: const Icon(Icons.copy),
                    onPressed: onCopyLanCode,
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Show QR code & share',
                    icon: const Icon(Icons.qr_code),
                    onPressed: onShowQr,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Anyone on the same Wi-Fi can join from their Live tab.',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // "Allow remote friends" card — always visible so the host can turn
        // the opt-in on or off while the room is open.
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.public,
                    size: 20,
                    color: room.onlineError != null
                        ? cs.error
                        : (room.onlineCode != null
                            ? cs.primary
                            : cs.onSurfaceVariant),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Allow remote friends',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Switch(
                    value: room.allowRemote,
                    onChanged: (_) => onToggleRemote(),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                room.allowRemote
                    ? 'Friends on other Wi-Fi networks can join with your online invite code.'
                    : 'Off. Friends outside your Wi-Fi cannot join. Turn on to let signed-in friends join from anywhere.',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
              if (room.onlineStarting) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Starting online room…',
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ],
              if (room.onlineError != null) ...[
                const SizedBox(height: 10),
                Text(
                  room.onlineError!,
                  style: TextStyle(fontSize: 13, color: cs.error),
                ),
              ],
              if (room.onlineCode != null && room.onlineError == null) ...[
                const SizedBox(height: 12),
                Text(
                  'Friends anywhere with Spotilark can join from Live, or paste this code.',
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          room.onlineCode!,
                          style: const TextStyle(
                            fontSize: 13,
                            fontFamily: 'monospace',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Copy online invite code',
                      icon: const Icon(Icons.copy),
                      onPressed: onCopyOnlineCode,
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Show QR code & share',
                      icon: const Icon(Icons.qr_code),
                      onPressed: onShowQr,
                    ),
                  ],
                ),
              ],
              // Hint: remote guests can't hear local files.
              if (hasOnlineGuests && currentTrackIsLocal) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.tertiaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: cs.onTertiaryContainer),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          "Friends outside your Wi-Fi can't hear local files.",
                          style: TextStyle(
                            fontSize: 13,
                            color: cs.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Listening (${guests.length} guest${guests.length == 1 ? '' : 's'})',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        ...guests.map((guest) => ListTile(
              leading: CircleAvatar(
                child: Text(
                  guest.name.isNotEmpty ? guest.name[0].toUpperCase() : '?',
                ),
              ),
              title: Text(guest.name),
              subtitle: guest.id.startsWith('live:')
                  ? const Text('Online', style: TextStyle(fontSize: 12))
                  : null,
              trailing: IconButton(
                tooltip: 'Kick',
                icon: Icon(Icons.remove_circle_outline, color: cs.error),
                onPressed: () => onKick(guest.id),
              ),
            )),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: onEnd,
          icon: const Icon(Icons.stop),
          label: const Text('End room'),
          style: FilledButton.styleFrom(backgroundColor: cs.error),
        ),
      ],
    );
  }
}
