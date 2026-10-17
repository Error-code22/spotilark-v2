import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

/// The one audio engine for the whole app (PLAN.md §2.3).
///
/// Wraps a single [AudioPlayer] and bridges it to Android's MediaSession via
/// [audio_service], so lock-screen / notification / Android-Auto controls all
/// work. `just_audio_background` is deliberately NOT used (decision 6) — it
/// fights this handler over the same MediaSession.
///
/// Position is exposed through the [playbackState] stream (never a 4Hz
/// notifyListeners), per PLAN.md §2.4.
class PlaybackHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  PlaybackHandler({this._onTrackStarted}) {
    _bindPlayerToSession();
  }

  final AudioPlayer _player = AudioPlayer();

  /// Called each time playback moves to a NEW queue index (M4 play counting).
  /// Fires on track advance/auto-advance, not on pause/resume.
  final void Function(int trackId)? _onTrackStarted;

  /// Current Android audio session id — the attach point for the M6
  /// Equalizer/BassBoost/Virtualizer effects. null until ExoPlayer reports one.
  int? get androidAudioSessionId => _player.androidAudioSessionId;

  /// Narrow [Stream] seam over the session's `mediaItem` subject for
  /// subscribers that must NOT be pausable by Riverpod's element-pause
  /// semantics (M8a sleep timer — it survives even when no provider
  /// listens). Typed as [Stream] so test fakes can implement it without
  /// touching rxdart types.
  Stream<MediaItem?> get mediaItemStream => mediaItem;

  /// Replays the current id immediately, then every change (just_audio backs
  /// it with a BehaviorSubject, so a late listener still sees the live id).
  Stream<int?> get androidAudioSessionIdStream =>
      _player.androidAudioSessionIdStream;

  /// Index-change guard so the same emission can't double-count.
  int? _lastCountedIndex;

  /// MediaStore content URI built by the caller from a track id. This is what
  /// just_audio actually plays, and it doubles as the MediaItem.id.
  static Uri sourceForTrackId(int id) =>
      Uri.parse('content://media/external/audio/media/$id');

  /// Sets the whole queue and starts playback from [startIndex].
  ///
  /// Uses AudioPlayer.setAudioSources (the non-deprecated replacement for
  /// wrapping sources in a ConcatenatingAudioSource).
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    if (items.isEmpty) return;

    // Tell the OS what's coming (notification next/prev + queue UI).
    queue.add(items);

    final sources = items
        .map((m) => AudioSource.uri(Uri.parse(m.id), tag: m))
        .toList();

    try {
      await _player.setAudioSources(
        sources,
        initialIndex: startIndex.clamp(0, sources.length - 1),
      );
    } on PlayerException catch (e) {
      // A single unreadable file must not kill the whole session. The player
      // surfaces this via processingState; the UI can show a toast.
      // (Kept simple in M2; richer per-file error UI lands in M3.)
      // ignore: avoid_print
      print('[audio] source failed: ${e.code} ${e.message}');
      return;
    }

    play();
  }

  // ── Player → session ─────────────────────────────────────────────────────

  void _bindPlayerToSession() {
    // Keep the notification's play/pause + position in sync with the player.
    _player.playbackEventStream.listen(_broadcastState);

    // When the current index moves, announce the new MediaItem.
    _player.currentIndexStream.listen((index) {
      final items = queue.value;
      if (index != null && index >= 0 && index < items.length) {
        mediaItem.add(items[index]);

        // Play counting: a NEW index means a track actually started (advance
        // or auto-advance). Replays of the same track don't recount — a
        // deliberate v1 simplification vs Lark's counter (M4 design §2).
        if (index != _lastCountedIndex) {
          _lastCountedIndex = index;
          // MediaItem.id is the MediaStore content URI — the path segment is
          // the track id our DB uses as primary key.
          final id = int.tryParse(Uri.parse(items[index].id).pathSegments.last);
          if (id != null) _onTrackStarted?.call(id);
        }
      }
    });
  }

  /// Mirrors just_audio's state into the MediaSession. This is the single
  /// place the notification learns what to show.
  void _broadcastState(PlaybackEvent event) {
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (_player.playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        // Up to 3 controls appear in Android's collapsed notification.
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[event.processingState]!,
        playing: _player.playing,
        // PlaybackState.copyWith auto-stamps updateTime = now.
        updatePosition: event.updatePosition,
        bufferedPosition: event.bufferedPosition,
        speed: _player.speed,
        queueIndex: event.currentIndex,
        // Mirror just_audio's modes into the session so the notification's
        // shuffle/repeat affordances stay truthful (M3 mode cycle).
        shuffleMode: _player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: const {
          LoopMode.off: AudioServiceRepeatMode.none,
          LoopMode.one: AudioServiceRepeatMode.one,
          LoopMode.all: AudioServiceRepeatMode.all,
        }[_player.loopMode]!,
      ),
    );
  }

  // ── Session → player ─────────────────────────────────────────────────────

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  // ── Repeat / shuffle (M3 mode cycle: shuffle → all → single → shuffle) ──
  // just_audio owns the real behaviour (LoopMode.one repeats the current
  // source; shuffle reorders seekToNext/Previous via effectiveIndices).

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      // none → off; all/group → shuffled (group is unimplemented upstream).
      _player.setShuffleModeEnabled(
        shuffleMode != AudioServiceShuffleMode.none,
      );

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _player.setLoopMode(
        const {
          AudioServiceRepeatMode.none: LoopMode.off,
          AudioServiceRepeatMode.one: LoopMode.one,
          AudioServiceRepeatMode.all: LoopMode.all,
          // REPEAT_MODE_GROUP is unimplemented in audio_service; map to all.
          AudioServiceRepeatMode.group: LoopMode.all,
        }[repeatMode]!,
      );

  // ── Queue navigation ─────────────────────────────────────────────────────
  // BaseAudioHandler ships EMPTY no-op bodies for these three (0.18.19:
  // `Future<void> skipToNext() async {}`), and QueueHandler only re-routes
  // them into skipToQueueItem() — whose doc says it "should be overridden to
  // actually move the player". Overriding all three here is what makes the
  // notification's prev/next buttons do anything at all.
  //
  // just_audio is the source of truth for position-in-playlist, so delegate
  // straight to it. NO super calls: QueueHandler's chain would re-dispatch
  // back into these overrides and double-advance.
  // After each seek, just_audio emits a playback event → _broadcastState
  // refreshes queueIndex/position, and currentIndexStream announces the new
  // MediaItem — so no manual announcement is needed here.

  @override
  Future<void> skipToNext() => _player.seekToNext(); // no-op when !hasNext

  @override
  Future<void> skipToPrevious() => _player.seekToPrevious(); // when !hasPrevious

  /// Used by Android Auto / queue taps (and the future queue screen, M6).
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    await _player.seek(Duration.zero, index: index);
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  /// Releases the underlying player. Not an override — BaseAudioHandler has
  /// no dispose hook — call this from the app teardown if needed.
  Future<void> disposePlayer() => _player.dispose();
}

/// Init point, called once from `main()` before `runApp`. [onTrackStarted]
/// wires play counting into drift (M4) without the handler knowing about the
/// database.
Future<PlaybackHandler> initAudioService({
  void Function(int trackId)? onTrackStarted,
}) {
  return AudioService.init(
    builder: () => PlaybackHandler(onTrackStarted: onTrackStarted),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.spotilark.app.audio',
      androidNotificationChannelName: 'Music playback',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
}
