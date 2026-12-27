/// Protocol for IPC between the main Spotilark window and the floating
/// miniplayer window via desktop_multi_window.
///
/// Main window owns PlaybackHandler + just_audio_media_kit + Drift AppDatabase.
/// Miniplayer window is a thin dumb display + remote: no DB, no audio engine,
/// no library scanner.


/// Method channel method names for IPC between main window and miniplayer.
class MiniplayerChannel {
  static const String _prefix = 'spotilark.miniplayer';

  /// Main → Miniplayer: push full state snapshot.
  static const String setState = '$_prefix/setState';

  /// Miniplayer → Main: toggle play/pause.
  static const String togglePlay = '$_prefix/togglePlay';
  /// Miniplayer → Main: skip to next track.
  static const String skipToNext = '$_prefix/skipToNext';
  /// Miniplayer → Main: skip to previous track.
  static const String skipToPrevious = '$_prefix/skipToPrevious';
  /// Miniplayer → Main: seek to position (args: positionMs as int).
  static const String seek = '$_prefix/seek';
  /// Miniplayer → Main: set volume (args: volume as double 0.0-1.0).
  static const String setVolume = '$_prefix/setVolume';
  /// Miniplayer → Main: toggle shuffle.
  static const String toggleShuffle = '$_prefix/toggleShuffle';
  /// Miniplayer → Main: cycle repeat mode.
  static const String toggleRepeat = '$_prefix/toggleRepeat';
  /// Miniplayer → Main: close the miniplayer window.
  static const String closeWindow = '$_prefix/closeWindow';
}

/// State snapshot pushed from main window → miniplayer.
/// Only primitive types so JSON serialization across isolates is trivial.
class MiniplayerStateSnapshot {
  const MiniplayerStateSnapshot({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.artUri,
    required this.isPlaying,
    required this.positionMs,
    required this.durationMs,
    required this.volume,
    required this.shuffleEnabled,
    required this.repeatMode,
  });

  factory MiniplayerStateSnapshot.fromMap(Map<String, dynamic> map) {
    return MiniplayerStateSnapshot(
      trackId: map['trackId'] as String?,
      title: map['title'] as String?,
      artist: map['artist'] as String?,
      artUri: map['artUri'] as String?,
      isPlaying: map['isPlaying'] as bool? ?? false,
      positionMs: map['positionMs'] as int? ?? 0,
      durationMs: map['durationMs'] as int?,
      volume: (map['volume'] as num?)?.toDouble() ?? 1.0,
      shuffleEnabled: map['shuffleEnabled'] as bool? ?? false,
      repeatMode: map['repeatMode'] as String? ?? 'none',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'trackId': trackId,
      'title': title,
      'artist': artist,
      'artUri': artUri,
      'isPlaying': isPlaying,
      'positionMs': positionMs,
      'durationMs': durationMs,
      'volume': volume,
      'shuffleEnabled': shuffleEnabled,
      'repeatMode': repeatMode,
    };
  }

  final String? trackId;
  final String? title;
  final String? artist;
  final String? artUri;
  final bool isPlaying;
  final int positionMs;
  final int? durationMs;
  final double volume;
  final bool shuffleEnabled;
  final String repeatMode; // 'none' | 'one' | 'all'
}
