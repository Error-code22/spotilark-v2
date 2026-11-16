/// The seam between Connect and audio playback.
///
/// The host controller never touches `PlaybackHandler` directly: it asks this
/// bridge for a snapshot and hands it commands. Tests substitute a fake, so
/// the pairing/command state machine can be exercised without just_audio.
library;

import 'connect_models.dart';
import 'connect_protocol.dart';

abstract interface class ConnectPlaybackBridge {
  /// Current host playback, transported in `welcome` and every `state`.
  ConnectPlaybackSnapshot snapshot();

  /// Applies one remote command. Throws when the command cannot run (for
  /// example a seek without a position).
  Future<void> execute(ConnectCommand command);

  /// Resolves and starts an online item on the host, replacing its queue.
  Future<void> playOnline(ConnectPlayOnline request);

  /// Delegates one audio extraction to the host's backend. This is the
  /// desktop yt-dlp path used by later "Send to PC" work; v1 only exposes it
  /// over the protocol.
  Future<ConnectMediaResolution> resolve(ConnectResolve request);
}
