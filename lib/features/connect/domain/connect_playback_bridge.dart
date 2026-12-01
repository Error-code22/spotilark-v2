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

  /// Plays a track from any source (local, youtube, spotify, url) on the host.
  /// [peerId] is the connected peer's id, used to mint/get the media token for
  /// local track URLs. Returns a requestId for correlation with failure replies.
  Future<String> playTrack(ConnectPlayTrack request, {required String peerId});

  /// Delegates one audio extraction to the host's backend. This is the
  /// desktop yt-dlp path used by later "Send to PC" work; v1 only exposes it
  /// over the protocol.
  Future<ConnectMediaResolution> resolve(ConnectResolve request);
}
