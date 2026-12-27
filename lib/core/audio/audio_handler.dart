import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import 'media_item_track_id.dart';
import 'resume_policy.dart';

/// Desktop music playback runs through media_kit (just_audio_media_kit), which
/// forwards request headers to libmpv itself. just_audio's built-in localhost
/// proxy is only needed where the native player cannot set headers, and on
/// Windows it hands libmpv a `127.0.0.1` URL that fails to open for signed
/// googlevideo streams. Keep the proxy for mobile, skip it on desktop.
bool get _useHeaderProxy =>
    !(Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Whether [item] is a streamed YouTube source rather than a local file.
bool isOnlineMediaItem(MediaItem? item) => item?.extras?['source'] == 'youtube';

/// Whether [PlaybackHandler.seek] should pause/seek/play around the seek.
///
/// Only local sources that are currently playing need the pause cycle so
/// ExoPlayer can settle on long files. Online streams seek directly to avoid
/// a re-buffer stall ("repeats same second" on mobile data).
bool shouldPauseAroundSeek({
  required bool isOnline,
  required bool wasPlaying,
}) => !isOnline && wasPlaying;

/// Collapses repeated queue-index emissions into real changes.
///
/// just_audio's `currentIndexStream` re-emits the same index on every playback
/// event (buffering progress, position discontinuities), not only when the
/// track changes. Those repeats must not re-run the long-form resume lookup:
/// each repeat seeked the player back to the last checkpoint, making long
/// (10 min+) audios jump/stutter every few seconds once a checkpoint existed.
Stream<int?> distinctIndexChanges(Stream<int?> indexStream) =>
    indexStream.distinct();

/// Whether restoring [saved] still needs a seek from [currentPosition].
///
/// Within this tolerance the player is already where the checkpoint wants it
/// (e.g. a post-resume announcement), so seeking again would only pull
/// playback backward.
bool shouldSeekToResume({
  required Duration currentPosition,
  required Duration saved,
}) => (currentPosition - saved).abs() > const Duration(seconds: 2);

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
  PlaybackHandler({
    this._onTrackStarted,
    this._onListened,
    this._onResumePosition,
    this._onProgress,
    this._onCompleted,
    this.onRefreshSource,
    this.onAutoPaused,
  }) {
    _bindPlayerToSession();
  }

  final AudioPlayer _player = AudioPlayer(
    useProxyForRequestHeaders: _useHeaderProxy,
  );

  /// Called each time playback moves to a NEW queue index (M4 play counting).
  /// Fires on track advance/auto-advance, not on pause/resume.
  final void Function(int trackId)? _onTrackStarted;

  /// Called with actual audible milliseconds (v7 Listening stats). Batched;
  /// never fires more than a few times per track.
  final void Function(int trackId, int deltaMs)? _onListened;

  /// Reads a saved checkpoint for a long-form track. The handler never talks
  /// to drift itself — `main()` supplies the database callback.
  final Future<Duration?> Function(int trackId)? _onResumePosition;

  /// Writes a checkpoint at most every 10 seconds of playback (plus pauses,
  /// seeks and lifecycle flushes). Fire-and-forget: playback must not wait on
  /// SQLite.
  final void Function(int trackId, int positionMs)? _onProgress;

  /// Clears the checkpoint when a track reaches its end, so a finished
  /// narration does not sit at 99% in Continue listening.
  final void Function(int trackId)? _onCompleted;

  /// Refreshes a media item's stream URL when it has expired (~6 h).
  /// Supplied by the streaming layer so core/audio never imports features.
  final Future<MediaItem> Function(MediaItem item)? onRefreshSource;

  /// Fired when the auto-pause timer pauses playback before the URL expires.
  final void Function()? onAutoPaused;

  /// Current Android audio session id — the attach point for the M6
  /// Equalizer/BassBoost/Virtualizer effects. null until ExoPlayer reports one.
  int? get androidAudioSessionId => _player.androidAudioSessionId;

  /// Live engine position.
  ///
  /// The progress UI ticker must read THIS, not `playbackState.value.position`:
  /// the session mirror is assembled from `PlaybackEvent`s and can momentarily
  /// lag behind the engine (a loading/idle event carries position zero), which
  /// made the bar snap back to the start. `_player.position` is the same clock
  /// the audio is actually running on.
  Duration get position => _player.position;

  /// Whether the engine is actually playing audio (not loading/buffering).
  /// Used by the progress ticker to avoid emitting position during source prep.
  bool get isPlayingAudio =>
      _player.playing && _player.processingState == ProcessingState.ready;

  /// Live queue index, or null when nothing is loaded. The progressive
  /// playlist filler uses this to stay one or two tracks ahead instead of
  /// resolving an entire 500-entry playlist up front.
  int? get currentIndex => _player.currentIndex;

  /// Index changes, including skip/auto-advance and queue replacement.
  Stream<int?> get currentIndexStream => _player.currentIndexStream;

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

  /// Engine-reported duration. Preferred over the scanned `MediaItem.duration`
  /// for the progress bar: MediaStore can report zero or a stale value for
  /// VBR files, which pins the bar at zero even while audio advances.
  Stream<Duration?> get durationStream => _player.durationStream;

  /// Track-id guard so the same emission can't double-count. This must be the
  /// id, not the queue index: reorder/insert/remove shift indices without
  /// changing which song is playing.
  int? _lastCountedTrackId;

  /// When the current queue's source URLs were last resolved. Signed YouTube
  /// URLs expire ~6 h; this lets us know when a resume needs a fresh URL.
  DateTime? _sourceResolvedAt;

  /// Playback position when the user paused (or when auto-pause fired), so we
  /// can seek back after re-resolving an expired URL.
  Duration? _pausePosition;

  /// Persisted gapless / skip-silence state (default off).
  bool _gaplessEnabled = false;

  /// Auto-pauses playback at ~5 h 30 m so the signed URL never expires mid-
  /// stream. Cancelled on pause, seek, stop or queue replacement.
  Timer? _autoPauseTimer;

  /// How long before the 6 h URL expiry we auto-pause and force a refresh.
  static const _autoPauseAt = Duration(hours: 5, minutes: 30);
  static const _staleAfter = Duration(hours: 5, minutes: 45);

  /// MediaStore content URI built by the caller from a track id. This is what
  /// just_audio actually plays, and it doubles as the MediaItem.id.
  ///
  /// The URI itself is platform-specific (a content URI on Android, a file
  /// URI on desktop), so it is built by `TrackSourceResolver` — see
  /// `core/audio/track_source.dart`.

  /// Sets the whole queue and starts playback from [startIndex].
  ///
  /// Uses AudioPlayer.setAudioSources (the non-deprecated replacement for
  /// wrapping sources in a ConcatenatingAudioSource).
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    if (items.isEmpty) return;

    _queueRevision++;
    _pendingRestorePlayCount = false;

    // A new queue replaces the current one: park the outgoing track's place
    // before the index/source list changes.
    _saveCurrentProgress(force: true);
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    _lastCountedTrackId = null;
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _progressTrackId = null;
    _lastProgressSaved = null;

    // Remember when these URLs were resolved so we know when to refresh.
    _sourceResolvedAt = DateTime.now();
    _startAutoPauseTimer();

    final start = startIndex.clamp(0, items.length - 1);

    // Let the checkpoint lookup overlap the engine load instead of adding a
    // serial SQLite round-trip before the first note.
    final resumeLookup = _readResumeFor(items[start]);

    // just_audio only needs the URI. The MediaItem is kept in the
    // audio_service queue below; attaching it as a source tag made just_audio
    // serialize every MediaItem (5k-track library = seconds in debug) before
    // the first sample could start.
    //
    // Remote (online) items carry their resolved URL in extras; local items
    // keep using the MediaStore content URI as their id.
    final sources = items.map(_sourceFor).toList();

    // Ignore currentIndex events while the engine and mirror disagree. This
    // also covers the load gap below, where the old queue is still visible.
    _beginQueueEdit();
    try {
      await _player
          .setAudioSources(sources, initialIndex: start)
          // just_audio_media_kit never completes its load future when libmpv
          // rejects a URL, which would leave the play spinner up forever.
          .timeout(const Duration(seconds: 30));
    } on PlayerException catch (e) {
      // A single unreadable file must not kill the whole session. The player
      // surfaces this via processingState; the UI can show a toast.
      // (Kept simple in M2; richer per-file error UI lands in M3.)
      // ignore: avoid_print
      print('[audio] source failed: ${e.code} ${e.message}');
      _endQueueEdit();
      return;
    } on TimeoutException {
      // ignore: avoid_print
      print('[audio] source load timed out');
      _endQueueEdit();
      return;
    }

    // Seek BEFORE play so a resumed narration never leaks its intro.
    final resumed = await resumeLookup;
    if (resumed != null && _player.currentIndex == start) {
      final liveDuration = items[start].duration ?? _player.duration;
      final allowed =
          liveDuration == null ||
          ResumePolicy.canResume(position: resumed, duration: liveDuration);
      if (allowed) {
        try {
          await _player.seek(resumed);
          _lastProgressSaved = resumed;
          _progressTrackId = _trackIdOf(items[start]);
        } catch (_) {
          // A seek failure is not fatal — play from the beginning.
        }
      }
    }

    // Start the engine before publishing the full queue mirror. The session
    // queue is a large platform-channel payload on a big library; sending it
    // first used to hold the first note behind thousands of MediaItems.
    try {
      play();
      queue.add(items);
    } finally {
      _endQueueEdit();
    }
    _broadcastState(_player.playbackEvent);
    _announceCurrentItem(_player.currentIndex);
  }

  /// Attaches cached local cover art to already-queued items after playback has
  /// started, so resolving artwork never delays the first note.
  ///
  /// Matches by the `trackId` extra that [mediaItemForTrack] stores. Items
  /// that already carry an `artUri` are left alone.
  void attachQueueArtwork(Map<int, Uri> artUris) {
    if (artUris.isEmpty) return;
    final items = queue.value;
    if (items.isEmpty) return;
    var changed = false;
    final updated = <MediaItem>[];
    for (final item in items) {
      final trackId = item.extras?['trackId'];
      final art = trackId is int ? artUris[trackId] : null;
      if (item.artUri == null && art != null) {
        updated.add(item.copyWith(artUri: art));
        changed = true;
      } else {
        updated.add(item);
      }
    }
    if (!changed) return;
    queue.add(updated);
    final current = mediaItem.value;
    if (current != null && current.artUri == null) {
      final trackId = current.extras?['trackId'];
      final art = trackId is int ? artUris[trackId] : null;
      if (art != null) mediaItem.add(current.copyWith(artUri: art));
    }
  }

  /// Installs [items] as the paused session queue without starting playback,
  /// used at app relaunch to restore the last-played song into the mini-player.
  ///
  /// Returns false and leaves the session untouched when something is already
  /// active (playing, a non-empty queue, a current media item, or a queue
  /// index), when the sources fail to load, or when a newer queue operation
  /// wins while the load is in flight.
  ///
  /// Restoring deliberately does NOT count a play: the track is announced to
  /// the session paused, and the first user `play()` on it counts once via
  /// [_onTrackStarted] and starts the auto-pause timer.
  Future<bool> restorePausedQueue(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    if (items.isEmpty) return false;
    if (_editingQueue ||
        _player.playing ||
        queue.value.isNotEmpty ||
        mediaItem.value != null ||
        _player.currentIndex != null) {
      return false;
    }

    final revision = ++_queueRevision;
    _pendingRestorePlayCount = false;
    _lastCountedTrackId = null;
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _progressTrackId = null;
    _lastProgressSaved = null;
    _listenIndex = null;
    _lastListenPosition = null;

    final start = startIndex.clamp(0, items.length - 1);
    final sources = items.map(_sourceFor).toList();

    // Read the optional long-form checkpoint before taking the queue-edit
    // guard, so an aborting restore never lingers as an extra edit depth while
    // a newer playback loads.
    final resumed = await _readResumeFor(items[start]);
    if (revision != _queueRevision) return false;

    _beginQueueEdit();
    try {
      await _player
          .setAudioSources(sources, initialIndex: start)
          .timeout(const Duration(seconds: 30));
    } on PlayerException catch (e) {
      // ignore: avoid_print
      print('[audio] restore source failed: ${e.code} ${e.message}');
      _endQueueEdit();
      return false;
    } on TimeoutException {
      // ignore: avoid_print
      print('[audio] restore source load timed out');
      _endQueueEdit();
      return false;
    } catch (_) {
      // Interrupted by a newer queue operation or an unsupported source.
      _endQueueEdit();
      return false;
    }

    try {
      if (revision != _queueRevision) return false;

      // Seek while still paused, so the first play resumes where the
      // narration left off without leaking its intro.
      if (resumed != null && _player.currentIndex == start) {
        final liveDuration = items[start].duration ?? _player.duration;
        final allowed =
            liveDuration == null ||
            ResumePolicy.canResume(position: resumed, duration: liveDuration);
        if (allowed) {
          try {
            await _player.seek(resumed);
            if (revision != _queueRevision) return false;
            _lastProgressSaved = resumed;
            _progressTrackId = _trackIdOf(items[start]);
          } catch (_) {
            // A seek failure is not fatal — play from the beginning.
          }
        }
      }

      if (revision != _queueRevision) return false;
      _sourceResolvedAt = DateTime.now();
      queue.add(items);
      mediaItem.add(items[start]);
      _lastCountedTrackId = null;
      _pendingRestorePlayCount = true;
      // Paused mirror state (playing: false) without touching play counting.
      _broadcastState(_player.playbackEvent);
      return true;
    } finally {
      _endQueueEdit();
    }
  }

  // ── Queue editing (v7: play next / add / reorder / remove / clear) ───────
  //
  // just_audio owns the source list; audio_service's `queue` is the mirror
  // the notification and QueuePanel read. Every mutation updates BOTH, in
  // the same order, so a stale queue can't desync `queueIndex`.

  AudioSource _sourceFor(MediaItem item) {
    final extras = item.extras;
    final streamUrl = extras?['streamUrl'];
    if (streamUrl is String && streamUrl.isNotEmpty) {
      return AudioSource.uri(
        Uri.parse(streamUrl),
        headers: _streamHeaders(extras?['streamHeaders']),
      );
    }
    return AudioSource.uri(Uri.parse(item.id));
  }

  /// Optional signed-CDN request headers carried on online queue items.
  Map<String, String>? _streamHeaders(Object? raw) {
    if (raw is! Map) return null;
    final headers = <String, String>{
      for (final entry in raw.entries)
        if (entry.key != null && entry.value != null)
          entry.key.toString(): entry.value.toString(),
    };
    return headers.isEmpty ? null : headers;
  }

  /// Number of in-flight queue edits. A depth counter (not a bool) keeps an
  /// aborting boot restore from clearing the edit guard of a newer operation.
  int _queueEditDepth = 0;

  /// Set while the engine list and the audio_service mirror are being edited.
  /// currentIndex events can arrive between those two writes; announcing them
  /// against the not-yet-updated mirror would show the wrong song (and count a
  /// play for it). The mutation's `finally` resyncs from the final mirror.
  bool get _editingQueue => _queueEditDepth > 0;

  void _beginQueueEdit() => _queueEditDepth++;

  void _endQueueEdit() {
    if (_queueEditDepth > 0) _queueEditDepth--;
  }

  /// Bumped whenever a queue is installed or cleared. An in-flight
  /// [restorePausedQueue] compares its captured token against this before
  /// publishing anything, so a real playback that started meanwhile wins.
  int _queueRevision = 0;

  /// True after [restorePausedQueue] installed a paused queue and before the
  /// first user `play()` on it. Suppresses counting during the restore/queue
  /// edits and makes that first `play()` announce the restored track once.
  bool _pendingRestorePlayCount = false;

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
    _beginQueueEdit();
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
    _saveCurrentProgress(force: true);
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;

    final wasCurrent = _player.currentIndex == index;
    final wasPlaying = _player.playing;
    _beginQueueEdit();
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

    _saveCurrentProgress(force: true);
    _flushListening();
    _listenIndex = null;
    _lastListenPosition = null;
    _beginQueueEdit();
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
    _queueRevision++;
    _pendingRestorePlayCount = false;
    _saveCurrentProgress(force: true);
    _flushListening();
    _beginQueueEdit();
    try {
      await _player.stop();
      await _player.clearAudioSources();
      queue.add(const []);
      _lastCountedTrackId = null;
      _progressTrackId = null;
      _lastProgressSaved = null;
    } finally {
      _finishQueueEdit();
    }
  }

  // ── Speed (v7) ───────────────────────────────────────────────────────────

  double get speed => _player.speed;

  @override
  Future<void> setSpeed(double speed) =>
      _player.setSpeed(speed.clamp(0.5, 2.0));

  // ── Gapless / skip silence (v12) ─────────────────────────────────────────

  bool get gaplessEnabled => _gaplessEnabled;

  Future<void> setGaplessEnabled(bool enabled) async {
    _gaplessEnabled = enabled;
    try {
      await _player.setSkipSilenceEnabled(enabled);
    } on PlayerException catch (_) {
      // graceful degradation
    }
  }

  // ── Listening-time accumulation (v7) ─────────────────────────────────────
  int? _listenIndex;
  Duration? _lastListenPosition;
  int _pendingListenedMs = 0;

  void _finishQueueEdit() {
    _endQueueEdit();
    _listenIndex = null;
    _lastListenPosition = null;
    if (queue.value.isEmpty) {
      _pendingRestorePlayCount = false;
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
    final id = _trackIdOf(items[index]);
    if (id != null) _onListened?.call(id, pending);
  }

  // ── Long-form resume (v9: narrations + podcasts) ─────────────────────────
  //
  // A checkpoint is written at most every 10 seconds of playback, plus on
  // pause/seek/stop/queue replacement/app background. Restoring is done
  // BEFORE play() for the first track, and immediately after an auto-advance
  // for every subsequent long-form track.

  /// Generation guard: an explicit seek or queue replacement invalidates an
  /// in-flight database lookup so it cannot yank playback back afterwards.
  int _resumeGeneration = 0;

  /// Track id whose checkpoint lookup is in flight. Checkpoint writes are
  /// suppressed meanwhile, otherwise a tick at position 0 could clear the very
  /// row the lookup is about to restore.
  int? _resumePendingTrackId;

  int? _progressTrackId;
  Duration? _lastProgressSaved;

  /// The library track id behind a queue item.
  ///
  /// The id travels in `extras['trackId']` because the source URI is
  /// platform-specific: a content URI ends in the numeric MediaStore id on
  /// Android, but a desktop `file://` URI ends in the file NAME, so the URI
  /// cannot be parsed for the id. The URI is still parsed as a fallback for
  /// items built before this existed.
  static int? _trackIdOf(MediaItem item) => trackIdFromMediaItem(item);

  MediaItem? _itemAt(int? index) {
    if (index == null) return null;
    final items = queue.value;
    if (index < 0 || index >= items.length) return null;
    return items[index];
  }

  int? _trackIdAt(int? index) {
    final item = _itemAt(index);
    return item == null ? null : _trackIdOf(item);
  }

  Future<Duration?> _readResumeFor(MediaItem item) async {
    final callback = _onResumePosition;
    if (callback == null) return null;
    final duration = item.duration;
    if (duration != null && !ResumePolicy.isLongForm(duration)) return null;
    final id = _trackIdOf(item);
    if (id == null) return null;
    try {
      return await callback(id);
    } catch (_) {
      return null;
    }
  }

  void _startResume(int? index, int generation) {
    final callback = _onResumePosition;
    if (callback == null) return;
    final item = _itemAt(index);
    if (item == null) return;
    final duration = item.duration;
    if (duration != null && !ResumePolicy.isLongForm(duration)) return;
    final id = _trackIdOf(item);
    if (id == null || index == null) return;

    _resumePendingTrackId = id;
    unawaited(_applyResume(callback, item, index, generation));
  }

  Future<void> _applyResume(
    Future<Duration?> Function(int trackId) callback,
    MediaItem item,
    int index,
    int generation,
  ) async {
    final id = _trackIdOf(item);
    if (id == null) return;
    try {
      final saved = await callback(id);
      if (saved == null) return;
      if (generation != _resumeGeneration || _resumePendingTrackId != id) {
        return;
      }
      if (_player.currentIndex != index) return;

      final liveDuration = item.duration ?? _player.duration;
      if (liveDuration != null &&
          !ResumePolicy.canResume(position: saved, duration: liveDuration)) {
        return;
      }
      if (!shouldSeekToResume(
        currentPosition: _player.position,
        saved: saved,
      )) {
        _lastProgressSaved = saved;
        _progressTrackId = id;
        return;
      }
      await _player.seek(saved);
      _lastProgressSaved = saved;
      _progressTrackId = id;
    } catch (_) {
      // Resume is a convenience; playback keeps working without it.
    } finally {
      if (_resumePendingTrackId == id) _resumePendingTrackId = null;
    }
  }

  /// Writes a checkpoint from the ongoing playback event stream.
  void _trackResumeProgress(PlaybackEvent event) {
    if (_editingQueue) return;
    final index = event.currentIndex;
    final id = _trackIdAt(index);
    if (id == null) {
      _progressTrackId = null;
      _lastProgressSaved = null;
      return;
    }
    if (_progressTrackId != id) {
      _progressTrackId = id;
      _lastProgressSaved = null;
    }

    if (event.processingState == ProcessingState.completed) {
      // A completed event normally belongs to the track at the old index. Do
      // not clear the NEXT track's checkpoint if the index has already moved
      // on and the position is back at zero.
      final completedDuration = _itemAt(index)?.duration ?? _player.duration;
      final atEnd =
          completedDuration == null ||
          event.updatePosition >=
              completedDuration - const Duration(seconds: 2);
      if (atEnd) {
        _lastProgressSaved = null;
        _onCompleted?.call(id);
      }
      return;
    }

    if (_resumePendingTrackId == id) return;
    final duration = _itemAt(index)?.duration ?? _player.duration;
    if (!ResumePolicy.isLongForm(duration)) return;

    final position = event.updatePosition;
    if (!ResumePolicy.canResume(position: position, duration: duration!)) {
      return;
    }
    final last = _lastProgressSaved;
    if (last != null && (position - last).abs() < const Duration(seconds: 10)) {
      return;
    }
    _lastProgressSaved = position;
    _onProgress?.call(id, position.inMilliseconds);
  }

  /// Saves the current position. [force] bypasses the 10-second interval and
  /// also lets the database clear a row that is now too early/near the end.
  void _saveCurrentProgress({bool force = false}) {
    if (_editingQueue) return;
    final index = _player.currentIndex;
    final id = _trackIdAt(index);
    if (id == null || _resumePendingTrackId == id) return;
    final duration = _itemAt(index)?.duration ?? _player.duration;
    if (!ResumePolicy.isLongForm(duration)) return;

    final position = _player.position;
    if (!force) {
      if (!ResumePolicy.canResume(position: position, duration: duration!)) {
        return;
      }
      final last = _lastProgressSaved;
      if (last != null &&
          (position - last).abs() < const Duration(seconds: 10)) {
        return;
      }
    }
    _lastProgressSaved = position;
    _onProgress?.call(id, position.inMilliseconds);
  }

  /// Persists an explicit seek target immediately (not the player's stale
  /// position) and clears the row when the target is the beginning/end.
  void _saveProgressAt(Duration position) {
    if (_editingQueue) return;
    final index = _player.currentIndex;
    final id = _trackIdAt(index);
    if (id == null) return;
    final duration = _itemAt(index)?.duration ?? _player.duration;
    if (!ResumePolicy.isLongForm(duration)) return;
    _lastProgressSaved = position;
    _onProgress?.call(id, position.inMilliseconds);
  }

  /// App-lifecycle flush (PlayerShell calls this when the app backgrounds).
  /// The row only moves if the database considers the position valid.
  void flushResume() => _saveCurrentProgress(force: true);

  // ── Player → session ─────────────────────────────────────────────────────

  void _bindPlayerToSession() {
    // Keep the notification's play/pause + position in sync with the player.
    _player.playbackEventStream.listen((event) {
      _trackListening(event);
      _trackResumeProgress(event);
      _broadcastState(event);
    });

    // When the current index moves, announce the new MediaItem and restore a
    // long-form checkpoint. Queue edits announce the final state themselves
    // once both lists agree and must NOT re-trigger a resume seek. The index
    // stream repeats the same index on playback events, so filter to real
    // changes before treating it as a track switch.
    distinctIndexChanges(_player.currentIndexStream).listen(_handleIndexChange);
  }

  void _handleIndexChange(int? index) {
    if (_editingQueue) return;
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _announceCurrentItem(index);
    _startResume(index, _resumeGeneration);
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
    final id = _trackIdOf(items[index]);
    if (id != null && id != _lastCountedTrackId) {
      // A restored paused queue is announced (mediaItem only) without counting;
      // the first user play() counts the restored current track once.
      if (_pendingRestorePlayCount) return;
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
  Future<void> play() async {
    // Signed YouTube URLs expire ~6 h. If the source is stale and the user
    // resumes (pause → play, lock-screen play, notification play), fetch a
    // fresh URL, re-open the source, and seek back to where we were.
    if (onRefreshSource != null &&
        _sourceResolvedAt != null &&
        DateTime.now().difference(_sourceResolvedAt!) > _staleAfter) {
      await _refreshCurrentSource();
    }
    if (_pendingRestorePlayCount) {
      final index = _player.currentIndex;
      final item = _itemAt(index);
      // Guard safely if play() fires before the restored queue mirror landed.
      if (item != null) {
        _pendingRestorePlayCount = false;
        final id = _trackIdOf(item);
        if (id != null && id != _lastCountedTrackId) {
          _lastCountedTrackId = id;
          _onTrackStarted?.call(id);
        }
        _startAutoPauseTimer();
      }
    }
    return _player.play();
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    _pausePosition = _player.position;
    _autoPauseTimer?.cancel();
    _flushListening();
    _saveCurrentProgress(force: true);
    _lastListenPosition = _player.position;
  }

  @override
  Future<void> seek(Duration position) async {
    // An explicit seek wins over any checkpoint lookup still in flight.
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _flushListening();
    _lastListenPosition = position;
    _pausePosition = position;

    // Detect if the current source is an online (YouTube) stream. Online
    // sources use a direct HTTP URL with headers and buffer through ExoPlayer's
    // network loader; pausing before seeking forces a re-buffer on mobile data,
    // causing the "repeats same second" stutter on long tracks. Local long-form
    // sources (MP3/audiobooks via content://) benefit from pause/seek/play to
    // let ExoPlayer settle.
    final isOnline = isOnlineMediaItem(mediaItem.value);
    final wasPlaying = _player.playing;

    if (shouldPauseAroundSeek(isOnline: isOnline, wasPlaying: wasPlaying)) {
      // Local while playing: pause, seek, then resume to let ExoPlayer settle
      // on long files.
      await _player.pause();
      await _player.seek(position);
      await _player.play();
    } else {
      // Online (no pause to avoid re-buffering) or local while paused.
      await _player.seek(position);
    }
    _saveProgressAt(position);
  }

  /// Re-resolves the current item's stream URL, re-opens the source, and
  /// seeks back to the paused position. Used when a signed URL has expired
  /// after a long pause.
  Future<void> _refreshCurrentSource() async {
    final current = mediaItem.value;
    if (current == null || onRefreshSource == null) return;

    _pausePosition = _player.position;

    try {
      final fresh = await onRefreshSource!(current);
      final items = List<MediaItem>.from(queue.value);
      final currentIndex = _player.currentIndex ?? 0;
      if (currentIndex < 0 || currentIndex >= items.length) return;

      items[currentIndex] = fresh;
      _sourceResolvedAt = DateTime.now();

      await setQueueAndPlay(items, startIndex: currentIndex);

      if (_pausePosition != null && _pausePosition! > Duration.zero) {
        await _player.seek(_pausePosition!);
      }

      _startAutoPauseTimer();
    } catch (e) {
      // Refresh failed — fall back to playing with the existing (possibly
      // expired) URL rather than leaving the user with no resume path.
    }
  }

  /// Starts the auto-pause timer. Fires at ~5 h 30 m so the signed URL never
  /// expires mid-stream; the user taps resume to re-resolve and continue.
  void _startAutoPauseTimer() {
    _autoPauseTimer?.cancel();
    _autoPauseTimer = Timer(_autoPauseAt, () async {
      await pause();
      onAutoPaused?.call();
    });
  }

  /// Cancels the auto-pause timer. Called on pause, stop, seek, or queue
  /// replacement so the timer never fires when the user is actively in
  /// control.
  void _cancelAutoPauseTimer() {
    _autoPauseTimer?.cancel();
    _autoPauseTimer = null;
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

  // ── Volume ────────────────────────────────────────────────────────────────
  // just_audio owns the real volume (linear 0.0 → 1.0).
  double get volume => _player.volume;

  Future<void> setVolume(double volume) => _player.setVolume(volume);

  // ── Shuffle / Repeat ──────────────────────────────────────────────────────
  // Expose engine state so the miniplayer window can read it without touching
  // the engine directly.
  AudioServiceShuffleMode get shuffleMode =>
      _player.shuffleModeEnabled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none;

  AudioServiceRepeatMode get repeatMode =>
      const {
        LoopMode.off: AudioServiceRepeatMode.none,
        LoopMode.one: AudioServiceRepeatMode.one,
        LoopMode.all: AudioServiceRepeatMode.all,
      }[_player.loopMode] ?? AudioServiceRepeatMode.none;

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
    _saveCurrentProgress(force: true);
    _flushListening();
    _cancelAutoPauseTimer();
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _listenIndex = null;
    _lastListenPosition = null;
    await _player.seekToNext(); // no-op when !hasNext
    _startAutoPauseTimer();
  }

  @override
  Future<void> skipToPrevious() async {
    _saveCurrentProgress(force: true);
    _flushListening();
    _cancelAutoPauseTimer();
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _listenIndex = null;
    _lastListenPosition = null;
    await _player.seekToPrevious(); // when !hasPrevious
    _startAutoPauseTimer();
  }

  /// Used by Android Auto / queue taps (and the queue screen).
  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    _saveCurrentProgress(force: true);
    _flushListening();
    _cancelAutoPauseTimer();
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _listenIndex = null;
    _lastListenPosition = null;
    await _player.seek(Duration.zero, index: index);
    _startAutoPauseTimer();
  }

  @override
  Future<void> stop() async {
    _queueRevision++;
    _pendingRestorePlayCount = false;
    _saveCurrentProgress(force: true);
    _flushListening();
    _cancelAutoPauseTimer();
    await _player.stop();
    _listenIndex = null;
    _lastListenPosition = null;
    _resumeGeneration++;
    _resumePendingTrackId = null;
    _progressTrackId = null;
    _lastProgressSaved = null;
    await super.stop();
  }

  /// Releases the underlying player. Not an override — BaseAudioHandler has
  /// no dispose hook — call this from the app teardown if needed.
  Future<void> disposePlayer() {
    _cancelAutoPauseTimer();
    return _player.dispose();
  }
}

/// Init point, called once from `main()` before `runApp`. The callbacks wire
/// play counting, listening stats and long-form resume into drift without the
/// handler knowing about the database. `onRefreshSource` is supplied by the
/// streaming layer so core/audio never imports features/streaming.
Future<PlaybackHandler> initAudioService({
  void Function(int trackId)? onTrackStarted,
  void Function(int trackId, int deltaMs)? onListened,
  Future<Duration?> Function(int trackId)? onResumePosition,
  void Function(int trackId, int positionMs)? onProgress,
  void Function(int trackId)? onCompleted,
  Future<MediaItem> Function(MediaItem)? onRefreshSource,
  void Function()? onAutoPaused,
}) {
  return AudioService.init(
    builder: () => PlaybackHandler(
      onTrackStarted: onTrackStarted,
      onListened: onListened,
      onResumePosition: onResumePosition,
      onProgress: onProgress,
      onCompleted: onCompleted,
      onRefreshSource: onRefreshSource,
      onAutoPaused: onAutoPaused,
    ),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.spotilark.app.audio',
      androidNotificationChannelName: 'Music playback',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
}
