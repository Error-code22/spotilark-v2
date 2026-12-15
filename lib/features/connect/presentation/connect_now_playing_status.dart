/// Phone-side Connect status for the full now-playing screen.
///
/// Exported to `player_shell.dart`. Returns `null` when no Connect client
/// session is active; otherwise reports whether the phone is merely connected
/// to a PC (`connected`) or has handed off playback to it (`playingOnPc`).
///
/// Watching this provider has no socket side effects: it only maps the client
/// controller's live state into a read-only status.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/connect_providers.dart';
import '../domain/connect_models.dart';

enum ConnectNowPlayingKind { connected, playingOnPc }

/// Null when not paired/connected; otherwise the current status.
class ConnectNowPlayingStatus {
  const ConnectNowPlayingStatus({
    required this.kind,
    this.hostName,
  });

  final ConnectNowPlayingKind kind;
  final String? hostName;
}

/// null when not paired/connected; otherwise current status.
final connectNowPlayingStatusProvider =
    Provider<ConnectNowPlayingStatus?>((ref) {
  final client = ref.watch(connectClientProvider);
  if (!client.isConnected || client.hostName == null) return null;
  final kind = client.handoffStatus == ConnectHandoffStatus.playingOnPc
      ? ConnectNowPlayingKind.playingOnPc
      : ConnectNowPlayingKind.connected;
  return ConnectNowPlayingStatus(kind: kind, hostName: client.hostName);
});
