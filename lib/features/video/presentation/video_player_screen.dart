// M7 — Lark's `MainProcessVideoPlayerActivity` (Screen-Spec §7.1):
// portrait-first + immersive (Rotate flips to landscape, like Lark's
// un-oriented activity), gesture-driven, control layer from widgets/
// video_controls.dart.
//
// One media_kit engine per screen, created in initState and killed in
// dispose. The music engine is only paused before the first frame — the two
// engines never overlap (PLAN §2.3).
//
// Session-architecture note: PlayerShell renders ABOVE the Navigator, so a
// fullscreen route must flip [shellHiddenProvider] or the music minibar
// floats over the video. initState hides it; dispose restores it.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../../core/db/app_database.dart';
import '../../../core/utils/format.dart';
import '../../../core/platform/system_providers.dart';
import '../../library/data/library_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/online_search.dart';
import '../../streaming/stream_models.dart';
import '../../streaming/streaming_providers.dart';
import '../data/video_engine.dart';
import '../data/video_source_expiry.dart';
import '../../../core/ui/app_toast.dart';
import 'widgets/video_controls.dart';
import 'widgets/video_more_sheet.dart';

/// Navigation arguments for the /video route: the Videos tab hands over its
/// full sorted list + index so prev/next walks the tab's own order. For online
/// YouTube playback, pass [onlineVideoId] instead and leave [videos] empty.
class VideoArgs {
  const VideoArgs({
    required this.videos,
    required this.initialIndex,
    this.onlineVideoId,
    this.localFilePath,
    this.localTitle,
    this.onStarted,
  });

  /// Defensive default for hand-typed deep links — renders the error state.
  static const empty = VideoArgs(videos: [], initialIndex: 0);

  /// Local videos from the library tab. Empty for online playback.
  final List<Track> videos;

  /// Index into [videos] to start at. Ignored for online playback.
  final int initialIndex;

  /// YouTube video id for online playback. When set, [videos] is ignored and
  /// the screen resolves a stream URL via NewPipe / yt-dlp before opening.
  final String? onlineVideoId;

  /// A downloaded video file (offline copy). Mutually exclusive with
  /// [videos] and [onlineVideoId].
  final String? localFilePath;

  /// Display title for [localFilePath] (the saved track's title).
  final String? localTitle;

  /// Fired once whenever a video is opened (first one or a prev/next move).
  /// The library grid supplies this to count plays without the player
  /// importing the database layer; deep links simply pass null.
  final void Function(int videoId)? onStarted;
}

class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key, required this.args});

  final VideoArgs args;

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  late final VideoEngine _engine;
  late int _index = widget.args.initialIndex;

  // Playback state mirrored from the engine's streams.
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  double _rate = 1.0;
  String? _error;

  /// When the current video source was resolved. Signed YouTube URLs expire
  /// ~6 h; local file paths never expire.
  DateTime? _sourceResolvedAt;

  /// The current video quality setting for online playback.
  VideoQuality _videoQuality = VideoQuality.p720;

  /// Playback position when the user paused, so we can seek back after
  /// re-resolving an expired URL.
  Duration? _pausePosition;

  /// The current video path/URL being played. Local file paths never expire;
  /// online URLs do.
  String _currentPath = '';

  /// Auto-pauses playback at ~5 h 30 m so the signed URL never expires mid-
  /// stream. Only active for online video sources; local files never expire.
  Timer? _autoPauseTimer;

  /// Guards the stale-resume path so rapid play taps cannot start two
  /// re-resolutions (and two engine opens) at once.
  bool _refreshing = false;

  /// First real duration seen = surface ready (Lark's loading spinner
  /// equivalent; libmpv reports 0 until the demuxer knows the length).
  bool _ready = false;

  bool _locked = false;
  bool _controlsVisible = true;

  /// M8e — source-aspect mode (iv_more, default = Lark's letterbox) and the
  /// portrait↔landscape toggle (`ll_switch_orientation`). The player opens
  /// portrait; the Rotate control is the explicit way to go landscape.
  BoxFit _fit = BoxFit.contain;
  bool _portrait = true;

  /// M8e — the last double-tap's position decides seek-left / play / seek-right.
  Offset _lastDoubleTap = Offset.zero;
  _SeekRipple? _ripple;
  int _rippleSeq = 0;

  Timer? _hideTimer;
  final _subs = <StreamSubscription<dynamic>>[];

  /// Captured so lifecycle hooks can flip it OUTSIDE the build phase —
  /// Riverpod 3 asserts on provider writes during build, and dispose-time
  /// `ref` is already unmounting. A post-frame callback lands at the end of
  /// the CURRENT frame: before paint (same-frame hide under the pushing
  /// route, no minibar flash) and always with a live root container —
  /// widget-test teardown pumps a clearing frame before the container's
  /// addTearDown runs. The catch is the backstop for the reverse ordering.
  late final ShellHiddenController _shellHidden;

  void _setShellHidden(bool hidden) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        _shellHidden.set(hidden);
      } catch (_) {
        // Root scope already disposed (widget-test teardown ordering) —
        // nothing left to unhide.
      }
    });
  }

  // Edge-gesture bookkeeping: left edge = brightness, right edge = volume
  // (Lark §7.1 wiring); horizontal drag anywhere = scrub.
  int _edge = 0; // -1 brightness, +1 volume, 0 none
  double _startBrightness = -1; // seeded async; <0 = not ready yet
  double _startVolume = 0;
  _GestureKind? _indicatorKind;
  double _indicatorValue = 0;

  static const _portraitOrientations = [DeviceOrientation.portraitUp];
  static const _landscapeOrientations = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  Track get _current => widget.args.videos[_index];

  /// The online track being played (null for local library videos).
  OnlineTrack? _onlineTrack;

  /// MediaStore DATA → absolute path, reconstructed from the scanner's
  /// folderPath/fileName (the DB deliberately stores no path column, M0).
  static String _pathFor(Track t) {
    if (t.folderPath.isEmpty || t.folderPath == '/') return '/${t.fileName}';
    return '${t.folderPath.replaceAll(RegExp(r'/+$'), '')}/${t.fileName}';
  }

  /// The title to show in controls: online track title, saved download title
  /// or local track title.
  String get _currentTitle {
    if (_onlineTrack != null) return _onlineTrack!.title;
    final local = widget.args.localTitle;
    if (local != null && local.isNotEmpty) return local;
    return widget.args.videos.isEmpty ? 'Video' : _current.title;
  }

  /// The YouTube video id for online playback, or null for local videos.
  String? get _onlineVideoId {
    if (_onlineTrack != null) return _onlineTrack!.videoId;
    return widget.args.onlineVideoId;
  }

  @override
  void initState() {
    super.initState();
    _engine = ref.read(videoEngineFactoryProvider)();

    _subs.addAll([
      _engine.positionStream.listen((p) => setState(() => _position = p)),
      _engine.durationStream.listen((d) {
        if (d != Duration.zero) _ready = true;
        setState(() => _duration = d);
      }),
      _engine.playingStream.listen((p) => setState(() => _isPlaying = p)),
      _engine.completedStream.listen((c) {
        if (c) _skip(1);
      }),
      // Error overlay only for real failures (nothing decoded yet) — libmpv
      // also emits late warnings after playback started, which Lark ignores
      // too (its error overlay is open-failure only).
      _engine.errorStream.listen((e) {
        if (!_ready) setState(() => _error = e);
      }),
    ]);

    _shellHidden = ref.read(shellHiddenProvider.notifier);
    _setShellHidden(true);
    _enterVideoMode();
    // Restore persisted video quality before opening.
    _videoQuality = ref.read(videoQualityProvider);
    if (widget.args.videos.isEmpty &&
        widget.args.onlineVideoId == null &&
        widget.args.localFilePath == null) {
      _error = 'No video selected';
    } else {
      _openCurrent();
      ref.read(audioHandlerProvider).pause();
    }
    _restartHideTimer();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _hideTimer?.cancel();
    _cancelAutoPauseTimer();
    _engine.dispose();
    _setShellHidden(false);
    // Back to the music app's world: portrait + Flutter's default manual
    // system-UI mode (the app sets no mode of its own — verified M7).
    SystemChrome.setPreferredOrientations(_portraitOrientations);
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    // Brightness was only ever changed by a left-edge gesture.
    unawaited(
      ScreenBrightness.instance.resetApplicationScreenBrightness().catchError(
        (_) {},
      ),
    );
    super.dispose();
  }

  void _enterVideoMode() {
    // Unawaited on purpose: platform-channel futures never resolve in
    // `flutter test` (documented trap) and nothing blocks on them.
    // Portrait first; Rotate is the explicit landscape choice (Lark's
    // activity declares no screenOrientation, unlike the old landscape lock).
    SystemChrome.setPreferredOrientations(_portraitOrientations);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _openCurrent({bool countPlay = true}) async {
    setState(() {
      _error = null;
      _ready = false;
      _position = Duration.zero;
      _duration = Duration.zero;
    });

    if (widget.args.onlineVideoId != null) {
      // Online YouTube video: resolve the stream URL, then open media_kit.
      // Signed URLs expire ~6 h, so resolve fresh each time — never cache.
      final resolver = ref.read(streamResolverProvider);
      try {
        final resolved = await resolver.resolveVideo(
          widget.args.onlineVideoId!,
          quality: _videoQuality,
        );
        final video = resolved.video;
        if (video == null) {
          setState(() => _error = 'No playable video stream.');
          return;
        }
        if (!mounted) return;
        // The route only carries the video id; seed the display metadata from
        // the extraction so the controls show a title instead of "Video".
        final seed =
            _onlineTrack ??
            OnlineTrack(videoId: widget.args.onlineVideoId!, title: 'Video');
        setState(() {
          _onlineTrack = seed.copyWith(
            title: resolved.extraction.title.isNotEmpty
                ? resolved.extraction.title
                : seed.title,
            uploader: resolved.extraction.uploader.isNotEmpty
                ? resolved.extraction.uploader
                : seed.uploader,
            duration: resolved.extraction.duration > Duration.zero
                ? resolved.extraction.duration
                : seed.duration,
            thumbnailUrl: resolved.extraction.thumbnailUrl,
          );
          // Age the source from the URLs' mint time, not from "screen opened":
          // a cached extraction can already be hours old when handed over.
          _sourceResolvedAt = resolved.extraction.fetchedAt;
          _currentPath = video.url;
        });
        await _engine.open(video.url, play: true, headers: video.headers);
        // Wait for the new media to load before attaching external audio.
        // libmpv drops audio-add/select issued before the media is ready,
        // which left video-only (DASH) renditions silent (e.g. 480p).
        await _engine.waitForReady();
        // Attach external audio if the video rendition is video-only (DASH).
        if (!video.isMuxed &&
            resolved.audio != null &&
            resolved.audio!.url.isNotEmpty) {
          await _engine.setExternalAudio(resolved.audio!.url);
        } else {
          // Muxed video or no separate audio: ensure no stale external track.
          await _engine.clearExternalAudio();
        }
        _startAutoPauseTimer();
      } on StreamResolutionException catch (e) {
        setState(() => _error = e.message);
      } catch (e) {
        setState(() => _error = 'Could not resolve video stream.');
      }
      return;
    }

    // Offline download: the file is already on disk, no resolution needed.
    final localFile = widget.args.localFilePath;
    if (localFile != null && localFile.isNotEmpty) {
      _sourceResolvedAt = DateTime.now();
      _currentPath = localFile;
      await _engine.open(localFile);
      return;
    }

    // Local library video.
    // Videos now count toward "Most played" too (the Video folders sheet and
    // the media-info sheet both read playCount). Recents/stats filter videos
    // out, so this cannot pollute the music smart lists. Retry after an open
    // failure must not count as a second play.
    if (countPlay) widget.args.onStarted?.call(_current.id);
    _sourceResolvedAt = DateTime.now();
    _currentPath = _pathFor(_current);
    await _engine.open(_currentPath);
    _startAutoPauseTimer();
  }

  void _togglePlayPause() {
    if (_isPlaying) {
      _engine.pause();
      _pausePosition = _engine.position;
    } else if (_onlineVideoId != null &&
        isVideoSourceStale(_sourceResolvedAt, now: DateTime.now())) {
      // The signed URL may already be dead after a long pause. Re-resolve
      // instead of handing it back to the engine; _refreshVideoSource seeks
      // to the paused position and resumes.
      unawaited(_refreshVideoSource());
    } else {
      _engine.play();
    }
    _restartHideTimer();
  }

  /// Re-resolves the current online video's stream URL, reopens the engine,
  /// seeks back to the paused position and resumes. Local files are never
  /// refreshed (their paths never expire).
  Future<void> _refreshVideoSource() async {
    final videoId = _onlineVideoId;
    if (videoId == null || videoId.isEmpty || _refreshing) return;

    _refreshing = true;
    final resumeAt = _pausePosition ?? _engine.position;
    if (mounted) {
      setState(() {
        _error = null;
        _ready = false;
        _duration = Duration.zero;
      });
    }

    try {
      final resolver = ref.read(streamResolverProvider);
      final resolved = await resolver.resolveVideo(
        videoId,
        quality: _videoQuality,
        forceRefresh: true,
      );
      final video = resolved.video;
      if (video == null) return;

      if (!mounted) return;
      _sourceResolvedAt = resolved.extraction.fetchedAt;
      _currentPath = video.url;
      // Open paused, seek, then play: opening with autoplay would briefly
      // restart from zero before the seek lands.
      await _engine.open(video.url, play: false, headers: video.headers);
      // Wait for the new media to load before attaching external audio.
      await _engine.waitForReady();
      // Attach external audio if the video rendition is video-only (DASH).
      if (!video.isMuxed &&
          resolved.audio != null &&
          resolved.audio!.url.isNotEmpty) {
        await _engine.setExternalAudio(resolved.audio!.url);
      } else {
        // Muxed video or no separate audio: ensure no stale external track.
        await _engine.clearExternalAudio();
      }
      if (resumeAt > Duration.zero) await _engine.seek(resumeAt);
      await _engine.play();
      _pausePosition = resumeAt;
      _startAutoPauseTimer();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            'Could not refresh the video stream. Check your connection and '
            'try again.',
      );
    } finally {
      _refreshing = false;
    }
  }

  /// Error-overlay retry: re-resolve online sources (they fail on network and
  /// expiry, not on bad files) or reopen local files.
  Future<void> _retryCurrent() {
    if (_onlineVideoId != null) return _refreshVideoSource();
    return _openCurrent(countPlay: false);
  }

  /// Starts the auto-pause timer. Fires at ~5 h 30 m so the signed URL never
  /// expires mid-stream. Only armed for online video sources.
  void _startAutoPauseTimer() {
    _autoPauseTimer?.cancel();
    if (!_currentPath.startsWith('http')) return;
    _autoPauseTimer = Timer(videoAutoPauseAfter, () async {
      await _engine.pause();
      _pausePosition = _engine.position;
    });
  }

  /// Cancels the auto-pause timer.
  void _cancelAutoPauseTimer() {
    _autoPauseTimer?.cancel();
    _autoPauseTimer = null;
  }

  /// prev/next within the tab's list; auto-advance stops at the last item
  /// (Lark queue behaviour at list end).
  void _skip(int delta) {
    if (widget.args.videos.isEmpty) return;
    final next = (_index + delta).clamp(0, widget.args.videos.length - 1);
    if (next == _index) return;
    setState(() => _index = next);
    _cancelAutoPauseTimer();
    _openCurrent();
  }

  void _cycleRate() {
    final i = kVideoSpeeds.indexOf(_rate);
    final next = kVideoSpeeds[(i + 1) % kVideoSpeeds.length];
    setState(() => _rate = next);
    _engine.setRate(next);
    _restartHideTimer();
  }

  void _seekTo(Duration to) {
    final clamped = Duration(
      milliseconds: to.inMilliseconds.clamp(0, _duration.inMilliseconds),
    );
    _engine.seek(clamped);
    // A paused scrub is the position the next resume must return to (and the
    // stale-refresh path seeks back to).
    if (!_isPlaying) _pausePosition = clamped;
    setState(() => _position = clamped);
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying && !_locked) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _restartHideTimer();
    } else {
      _hideTimer?.cancel();
    }
  }

  /// M12 — Picture-in-Picture. Only works on Android 8.0+.
  Future<void> _enterPictureInPicture() async {
    final ok = await ref.read(systemChannelProvider).enterPictureInPicture();
    if (!ok && mounted) {
      showPillToast(
        context,
        'Picture-in-picture not available on this device.',
      );
    }
  }

  // ── M8e: rotate, aspect ratio, double-tap seek ──────────────────────────

  /// Lark's `ll_switch_orientation` ("Rotate"): the screen opens portrait
  /// (letterboxed video); the button flips to landscape and back. dispose()
  /// always restores portrait for the library UI.
  void _toggleOrientation() {
    setState(() => _portrait = !_portrait);
    SystemChrome.setPreferredOrientations(
      _portrait ? _portraitOrientations : _landscapeOrientations,
    );
    _restartHideTimer();
  }

  void _setFit(BoxFit fit) {
    setState(() => _fit = fit);
    _engine.setFit(fit);
  }

  void _openMore() {
    // The sheet owns the screen while open; stop the auto-hide timer so the
    // controls do not vanish behind it, and re-arm when it closes.
    _hideTimer?.cancel();
    showVideoMoreSheet(
      context,
      fit: _fit,
      onFit: _setFit,
      onPlayAsAudio: _playAsAudio,
      videoQuality: _videoQuality,
      onQualityChanged: _setVideoQuality,
    ).whenComplete(() {
      if (mounted) _restartHideTimer();
    });
  }

  /// Changes the video quality for online playback: re-resolves the stream URL
  /// at the new quality, reopens media_kit, and seeks back to the current
  /// position. Local files are unaffected (no online URL).
  Future<void> _setVideoQuality(VideoQuality quality) async {
    _videoQuality = quality;

    // Persist the choice.
    ref.read(videoQualityProvider.notifier).set(quality);

    // Only re-resolve for online video sources.
    final videoId = _onlineVideoId;
    if (videoId == null || videoId.isEmpty || _refreshing) return;

    // A quality change must preserve the user's play/pause choice: resume only
    // if the old rendition was playing, and seek before any playback starts.
    final wasPlaying = _isPlaying;
    final resumeAt = _engine.position;
    _refreshing = true;

    try {
      final resolver = ref.read(streamResolverProvider);
      final resolved = await resolver.resolveVideo(videoId, quality: quality);
      final video = resolved.video;
      if (video == null) return;

      if (!mounted) return;
      _sourceResolvedAt = resolved.extraction.fetchedAt;
      _currentPath = video.url;
      await _engine.open(video.url, play: false, headers: video.headers);
      // Wait for the new media to load before attaching external audio.
      await _engine.waitForReady();
      // Attach external audio if the video rendition is video-only (DASH).
      if (!video.isMuxed &&
          resolved.audio != null &&
          resolved.audio!.url.isNotEmpty) {
        await _engine.setExternalAudio(resolved.audio!.url);
      } else {
        // Muxed video or no separate audio: ensure no stale external track.
        await _engine.clearExternalAudio();
      }
      if (resumeAt > Duration.zero) await _engine.seek(resumeAt);
      if (wasPlaying) {
        await _engine.play();
      } else {
        _pausePosition = resumeAt;
      }
      _startAutoPauseTimer();
    } catch (e) {
      // Quality change failed — keep playing with the current URL.
      if (wasPlaying) _engine.play();
    } finally {
      _refreshing = false;
    }
  }

  /// Switch from the video engine to just_audio so the video's audio track
  /// keeps playing in the background (lock screen / notification) after the
  /// video screen is popped.
  Future<void> _playAsAudio() async {
    // Only a library video has a Track to hand to the music player; online and
    // downloaded-video playback have no Track row.
    if (widget.args.videos.isEmpty) {
      showPillToast(context, 'Audio-only mode is for library videos.');
      return;
    }
    await playVideoAsAudio(ref, _current, from: _position);
    if (mounted) Navigator.of(context).maybePop();
  }

  /// Lark's double-tap zones: the 40% edges seek ∓10 s (with the arc ripple);
  /// the middle 20% keeps M7's play/pause.
  void _onDoubleTap() {
    if (_locked) return;
    final w = MediaQuery.sizeOf(context).width;
    final x = _lastDoubleTap.dx / w;
    if (x < 0.4) {
      _seekBy(const Duration(seconds: -10), forward: false);
    } else if (x > 0.6) {
      _seekBy(const Duration(seconds: 10), forward: true);
    } else {
      _togglePlayPause();
    }
  }

  void _seekBy(Duration delta, {required bool forward}) {
    _seekTo(_position + delta);
    setState(() {
      _ripple = _SeekRipple(forward: forward, seq: ++_rippleSeq);
    });
    _restartHideTimer();
  }

  void _clearRipple() {
    if (mounted) setState(() => _ripple = null);
  }

  // ── Gestures (§7.1 wiring) ──────────────────────────────────────────────

  static const _edgeZone = 0.25;

  void _onVerticalDragStart(DragStartDetails d) {
    if (_locked) return;
    final w = MediaQuery.sizeOf(context).width;
    final x = d.localPosition.dx / w;
    _edge = x < _edgeZone ? -1 : (x > 1 - _edgeZone ? 1 : 0);
    if (_edge == -1) {
      // Seed the brightness baseline async; drops the first few updates if
      // the drag beats the channel (a few ms — invisible).
      _startBrightness = -1;
      unawaited(
        ScreenBrightness.instance.application
            .then((b) {
              if (mounted) setState(() => _startBrightness = b);
            })
            .catchError((_) {}),
      );
    } else if (_edge == 1) {
      _startVolume = _engine.volume / 100.0;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails d) {
    if (_locked || _edge == 0) return;
    final h = MediaQuery.sizeOf(context).height;
    final delta = -(d.primaryDelta ?? 0) / h; // drag up = more
    if (_edge == -1) {
      if (_startBrightness < 0) return;
      final v = (_startBrightness + delta).clamp(0.0, 1.0);
      unawaited(
        ScreenBrightness.instance
            .setApplicationScreenBrightness(v)
            .catchError((_) {}),
      );
      setState(() {
        _indicatorKind = _GestureKind.brightness;
        _indicatorValue = v;
      });
    } else {
      final v = (_startVolume + delta).clamp(0.0, 1.0);
      _engine.setVolume(v * 100);
      setState(() {
        _indicatorKind = _GestureKind.volume;
        _indicatorValue = v;
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails d) {
    _edge = 0;
    if (mounted) setState(() => _indicatorKind = null);
    _restartHideTimer();
  }

  void _onHorizontalDragStart(DragStartDetails d) {
    if (_locked || _duration == Duration.zero) return;
    setState(() {
      _indicatorKind = _GestureKind.scrub;
      _indicatorValue = _position.inMilliseconds / _duration.inMilliseconds;
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails d) {
    if (_locked || _duration == Duration.zero) return;
    final w = MediaQuery.sizeOf(context).width;
    final deltaMs = ((d.primaryDelta ?? 0) / w * _duration.inMilliseconds)
        .round();
    final target = (_position.inMilliseconds + deltaMs).clamp(
      0,
      _duration.inMilliseconds,
    );
    final to = Duration(milliseconds: target);
    _engine.seek(to);
    setState(() {
      _position = to;
      _indicatorValue = target / _duration.inMilliseconds;
    });
  }

  void _onHorizontalDragEnd(DragEndDetails d) {
    if (mounted) setState(() => _indicatorKind = null);
    _restartHideTimer();
  }

  // ── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // The surface + gesture layer. Outer detector = drags (edge
          // brightness/volume, horizontal scrub); inner = taps (single =
          // controls, double = play/pause). The gesture arena resolves them:
          // movement wins drags, the double-tap timeout resolves taps.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: _onVerticalDragStart,
            onVerticalDragUpdate: _onVerticalDragUpdate,
            onVerticalDragEnd: _onVerticalDragEnd,
            onHorizontalDragStart: _onHorizontalDragStart,
            onHorizontalDragUpdate: _onHorizontalDragUpdate,
            onHorizontalDragEnd: _onHorizontalDragEnd,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              key: const ValueKey('video-surface'),
              onTap: () {
                if (!_locked) _toggleControls();
              },
              onDoubleTapDown: (d) => _lastDoubleTap = d.localPosition,
              onDoubleTap: _onDoubleTap,
              child: _error == null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(
                        videoSurfaceRadius(!_portrait),
                      ),
                      child: _engine.buildSurface(),
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(
                        videoSurfaceRadius(!_portrait),
                      ),
                      child: const ColoredBox(color: Colors.black),
                    ),
            ),
          ),
          if (!_ready && _error == null)
            const Center(
              child: SizedBox(
                width: 36,
                height: 36,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 3,
                ),
              ),
            ),
          if (_indicatorKind != null)
            Center(
              child: _GesturePill(
                kind: _indicatorKind!,
                value: _indicatorValue,
              ),
            ),
          if (_ripple != null)
            _SeekRippleOverlay(
              key: ValueKey(_ripple!.seq),
              forward: _ripple!.forward,
              onDone: _clearRipple,
            ),
          if (_error != null)
            _ErrorOverlay(
              message: _error!,
              onRetry:
                  widget.args.onlineVideoId == null &&
                      widget.args.videos.isEmpty
                  ? null
                  : _retryCurrent,
            ),
          AnimatedOpacity(
            opacity: _controlsVisible && _error == null ? 1 : 0,
            duration: kThemeAnimationDuration,
            child: IgnorePointer(
              ignoring: !_controlsVisible || _error != null,
              child: VideoControlsOverlay(
                title: _currentTitle,
                position: _position,
                duration: _duration,
                isPlaying: _isPlaying,
                rate: _rate,
                locked: _locked,
                canGoPrevious: _index > 0,
                canGoNext: _index < widget.args.videos.length - 1,
                onBack: () => Navigator.of(context).maybePop(),
                onPlayPause: _togglePlayPause,
                onPrevious: () => _skip(-1),
                onNext: () => _skip(1),
                onRateCycle: _cycleRate,
                onPlayAsAudio: _playAsAudio,
                onRotate: _toggleOrientation,
                onMore: _openMore,
                onLock: () => setState(() => _locked = true),
                onUnlock: () {
                  setState(() {
                    _locked = false;
                    _controlsVisible = true;
                  });
                  _restartHideTimer();
                },
                onPictureInPicture: _enterPictureInPicture,
                onSeekStart: _seekTo,
                onSeekUpdate: _seekTo,
                onSeekEnd: _seekTo,
                isLandscape: !_portrait,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _GestureKind { brightness, volume, scrub }

/// The gesture feedback pill (Lark shows arc ripples + Lottie — M8 polish
/// upgrades; the pill carries the same information).
class _GesturePill extends StatelessWidget {
  const _GesturePill({required this.kind, required this.value});

  final _GestureKind kind;
  final double value;

  @override
  Widget build(BuildContext context) {
    final IconData icon;
    final String label;
    switch (kind) {
      case _GestureKind.brightness:
        icon = Icons.brightness_high;
        label = '${(value * 100).round()}%';
      case _GestureKind.volume:
        icon = Icons.volume_up;
        label = '${(value * 100).round()}%';
      case _GestureKind.scrub:
        icon = Icons.fast_forward;
        label = formatDuration(Duration(milliseconds: (value * 1000).round()));
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 28),
          const SizedBox(height: 8),
          // The bar shows the level; scrub shows the fraction scrubbed.
          SizedBox(
            width: 4,
            height: 72,
            child: RotatedBox(
              quarterTurns: 3,
              child: LinearProgressIndicator(
                value: value.clamp(0.0, 1.0),
                backgroundColor: Colors.white24,
                color: Colors.white,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Lark's player_error_overlay: honest failure + retry (re-open) — local
/// files fail on corrupt/unsupported containers, not on networks.
class _ErrorOverlay extends StatelessWidget {
  const _ErrorOverlay({required this.message, this.onRetry});

  final String message;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black87,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Colors.white70, size: 48),
          const SizedBox(height: 16),
          const Text(
            "Can't play this video",
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const ValueKey('video-retry'),
              onPressed: () => onRetry!(),
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}

/// One double-tap ripple in flight. [seq] keys the widget so a second tap
/// restarts the animation instead of inheriting the first one's progress.
class _SeekRipple {
  const _SeekRipple({required this.forward, required this.seq});

  final bool forward;
  final int seq;
}

/// Lark's seek ripple: an expanding arc on the tapped side with the ±10 s
/// label, gone once the 550 ms animation completes. Ignores pointers, so the
/// gesture surface underneath stays usable while it fades.
class _SeekRippleOverlay extends StatefulWidget {
  const _SeekRippleOverlay({
    super.key,
    required this.forward,
    required this.onDone,
  });

  final bool forward;
  final VoidCallback onDone;

  @override
  State<_SeekRippleOverlay> createState() => _SeekRippleOverlayState();
}

class _SeekRippleOverlayState extends State<_SeekRippleOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Align(
        alignment: widget.forward
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 48),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              return Opacity(
                opacity: (1 - t).clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.8 + 0.45 * Curves.easeOut.transform(t),
                  child: SizedBox(
                    width: 96,
                    height: 96,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size.square(96),
                          painter: _ArcPainter(
                            progress: t,
                            forward: widget.forward,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.forward
                                  ? Icons.fast_forward_rounded
                                  : Icons.fast_rewind_rounded,
                              color: Colors.white,
                              size: 30,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.forward ? '+10s' : '-10s',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A faint full ring plus a bright ~270° sweep that grows with the animation
/// (direction mirrors the seek). Same information as Lark's Lottie ripple,
/// without shipping an animation asset.
class _ArcPainter extends CustomPainter {
  _ArcPainter({required this.progress, required this.forward});

  final double progress;
  final bool forward;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 4;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white24,
    );

    final sweep = 4.7 * Curves.easeOutCubic.transform(progress); // ~270°
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(
        alpha: (1 - progress * 0.5).clamp(0.0, 1.0),
      );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      forward ? -math.pi / 2 : math.pi / 2,
      forward ? sweep : -sweep,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ArcPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.forward != forward;
}
