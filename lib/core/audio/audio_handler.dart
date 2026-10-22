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
  PlaybackHandler({this._onTrackStarted, this._onListened}) {
    _bindPlayerToSession();
  }

  final AudioPlayer _player = AudioPlayer();

  /// Called each time playback moves to a NEW queue index (M4 play counting).
  /// Fires on track advance/auto-advance, not on pause/resume.
  final void Function(int trackId)? _onTrackStarted;

  /// Called with actual audible milliseconds (v7 Listening stats). Batched;
  /// never fires more than a few times per track.
  final void Function(int trackId, int deltaMs)? _onListened;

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

  /// Track-id guard so the same emission can't double-count. This must be the
  /// id, not the queue index: reorder/insert/remove shift indices without
  /// changing which song is playing.
  int? _lastCountedTrackId;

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

    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    _lastCountedTrackId = null;

    // just_audio only needs the URI. The MediaItem is kept in the
    // audio_service queue below; attaching it as a source tag made just_audio
    // serialize every MediaItem (5k-track library = seconds in debug) before
    // the first sample could start.
    final sources = items.map((m) => AudioSource.uri(Uri.parse(m.id))).toList();

    // Ignore currentIndex events while the engine and mirror disagree. This
    // also covers the load gap below, where the old queue is still visible.
    _editingQueue = true;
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
      _editingQueue = false;
      return;
    }

    // Start the engine before publishing the full queue mirror. The session
    // queue is a large platform-channel payload on a big library; sending it
    // first used to hold the first note behind thousands of MediaItems.
    try {
      play();
      queue.add(items);
    } finally {
      _editingQueue = false;
    }
    _broadcastState(_player.playbackEvent);
    _announceCurrentItem(_player.currentIndex);
  }

  // ── Queue editing (v7: play next / add / reorder / remove / clear) ───────
  //
  // just_audio owns the source list; audio_service's `queue` is the mirror
  // the notification and QueuePanel read. Every mutation updates BOTH, in
  // the same order, so a stale queue can't desync `queueIndex`.

  AudioSource _sourceFor(MediaItem item) => AudioSource.uri(Uri.parse(item.id));

  /// Set while the engine list and the audio_service mirror are being edited.
  /// currentIndex events can arrive between those two writes; announcing them
  /// against the not-yet-updated mirror would show the wrong song (and count a
  /// play for it). The mutation's `finally` resyncs from the final mirror.
  bool _editingQueue = false;

  /// Inserts [items] after the current track (play next) or at the end.
  Future<void> addToQueue(
    List<MediaItem> items, {
    bool playNext = false,
  }) async {
    if (items.isEmpty) return;
    final current = queue.value;
    final currentIndex = _player.currentIndex;
    final insertAt = playNext && currentIndex != null
        ? (currentIndex + 1).clamp(0, current.length)
        : current.length;

    _flushListening();
    _editingQueue = true;
    try {
      for (var i = 0; i < items.length; i++) {
        await _player.insertAudioSource(insertAt + i, _sourceFor(items[i]));
      }
      final updated = [...current]..insertAll(insertAt, items);
      queue.add(updated);
    } finally {
      _finishQueueEdit();
    }
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    final current = queue.value;
    if (index < 0 || index >= current.length) return;
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;

    final wasCurrent = _player.currentIndex == index;
    final wasPlaying = _player.playing;
    _editingQueue = true;
    try {
      await _player.removeAudioSourceAt(index);

      final updated = [...current]..removeAt(index);
      queue.add(updated);

      if (updated.isEmpty) {
        _lastCountedTrackId = null;
        return;
      }

      // Removing the active row can leave just_audio stopped at the boundary;
      // continue with the track that slid into its place.
      if (wasCurrent) {
        final next = index.clamp(0, updated.length - 1);
        await _player.seek(Duration.zero, index: next);
        if (wasPlaying) await _player.play();
      }
    } finally {
      _finishQueueEdit();
    }
  }

  /// [newIndex] is the FINAL index (ReorderableListView.onReorderItem, not the
  /// legacy onReorder contract that needs the removed row compensated).
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {
    final current = queue.value;
    if (oldIndex < 0 || oldIndex >= current.length) return;
    final target = newIndex;
    if (target < 0 || target >= current.length || target == oldIndex) return;

    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    _editingQueue = true;
    try {
      await _player.moveAudioSource(oldIndex, target);
      final updated = [...current];
      final item = updated.removeAt(oldIndex);
      updated.insert(target, item);
      queue.add(updated);
    } finally {
      _finishQueueEdit();
    }
  }

  Future<void> clearQueue() async {
    _flushListening();
    _editingQueue = true;
    try {
      await _player.stop();
      await _player.clearAudioSources();
      queue.add(const []);
      _lastCountedTrackId = null;
    } finally {
      _finishQueueEdit();
    }
  }

  // ── Speed (v7) ───────────────────────────────────────────────────────────

  double get speed => _player.speed;

  @override
  Future<void> setSpeed(double speed) =>
      _player.setSpeed(speed.clamp(0.5, 2.0));

  // ── Listening-time accumulation (v7) ─────────────────────────────────────
  int? _listenIndex;
  Duration? _lastListenPosition;
  int _pendingListenedMs = 0;

  void _finishQueueEdit() {
    _editingQueue = false;
    _listenIndex = null;
    _lastListenPosition = null;
    if (queue.value.isEmpty) {
      mediaItem.add(null);
    } else {
      _announceCurrentItem(_player.currentIndex);
    }
  }

  /// Adds the delta since the previous playback event, but only while the
  /// player is actually running and only for plausible tick-sized jumps.
  /// Seeking to the end must not count as listening.
  void _trackListening(PlaybackEvent event) {
    if (_editingQueue) return;
    final index = event.currentIndex;
    if (index == null) {
      _flushListening();
      _listenIndex = null;
      _lastListenPosition = null;
      return;
    }
    if (index != _listenIndex) {
      _flushListening();
      _listenIndex = index;
      _lastListenPosition = event.updatePosition;
      return;
    }

    final last = _lastListenPosition;
    _lastListenPosition = event.updatePosition;
    if (!_player.playing || last == null) return;

    final delta = event.updatePosition - last;
    if (delta > Duration.zero && delta <= const Duration(seconds: 2)) {
      _pendingListenedMs += delta.inMilliseconds;
    }
    if (_pendingListenedMs >= 10000) _flushListening();
  }

  void _flushListening() {
    final pending = _pendingListenedMs;
    _pendingListenedMs = 0;
    if (pending <= 0) return;
    final index = _listenIndex;
    final items = queue.value;
    if (index == null || index < 0 || index >= items.length) return;
    final id = int.tryParse(Uri.parse(items[index].id).pathSegments.last);
    if (id != null) _onListened?.call(id, pending);
  }

  // ── Player → session ─────────────────────────────────────────────────────

  void _bindPlayerToSession() {
    // Keep the notification's play/pause + position in sync with the player.
    _player.playbackEventStream.listen((event) {
      _trackListening(event);
      _broadcastState(event);
    });

    // When the current index moves, announce the new MediaItem. Queue edits
    // announce the final state themselves once both lists agree.
    _player.currentIndexStream.listen((index) {
      if (_editingQueue) return;
      _announceCurrentItem(index);
    });
  }

  void _announceCurrentItem(int? index) {
    final items = queue.value;
    if (index == null || index < 0 || index >= items.length) return;
    mediaItem.add(items[index]);

    // Play counting: a NEW track id means a song actually started (advance or
    // auto-advance). Using the id instead of the queue index is essential now
    // that queue edits shift indices without changing the song. Replays of the
    // same track don't recount — a deliberate v1 simplification vs Lark's
    // counter (M4 design §2).
    final id = int.tryParse(Uri.parse(items[index].id).pathSegments.last);
    if (id != null && id != _lastCountedTrackId) {
      _lastCountedTrackId = id;
      _onTrackStarted?.call(id);
    }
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
  Future<void> pause() async {
    await _player.pause();
    _flushListening();
    _lastListenPosition = _player.position;
  }

  @override
  Future<void> seek(Duration position) async {
    _flushListening();
    _lastListenPosition = position;
    await _player.seek(position);
  }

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
  Future<void> skipToNext() async {
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    await _player.seekToNext(); // no-op when !hasNext
  }

  @override
  Future<void> skipToPrevious() async {
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    await _player.seekToPrevious(); // when !hasPrevious
  }

  /// Used by Android Auto / queue taps (and the queue screen).
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    await _player.seek(Duration.zero, index: index);
  }

  @override
  Future<void> stop() async {
    _flushListening();
    await _player.stop();
    _listenIndex = null;
    _lastListenPosition = null;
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
  void Function(int trackId, int deltaMs)? onListened,
}) {
  return AudioService.init(
    builder: () =>
        PlaybackHandler(onTrackStarted: onTrackStarted, onListened: onListened),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.spotilark.app.audio',
      androidNotificationChannelName: 'Music playback',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
}
