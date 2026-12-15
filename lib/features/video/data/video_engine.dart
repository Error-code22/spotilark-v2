// M7 — the video playback engine seam (PLAN.md §2.3: one music engine, one
// video engine — media_kit/libmpv for video, fully separate from the
// just_audio music engine).
//
// The screen talks ONLY to this interface. Widget tests inject a fake via
// [videoEngineFactoryProvider] because a real Player loads native libmpv,
// which does not exist under `flutter test`.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// What the video screen needs from a playback engine: three state streams,
/// one terminal stream, imperative transport, and a rendered surface.
abstract interface class VideoEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get completedStream;

  /// Playback errors. media_kit surfaces these as strings (libmpv messages).
  Stream<String> get errorStream;

  Duration get position;
  Duration get duration;
  bool get playing;
  double get rate;
  double get volume;

  /// How frames fit the surface (Lark's iv_more aspect picker): contain =
  /// Fit, cover = Fill, fill = Stretch. The screen rebuilds its surface after
  /// [setFit], so production just re-renders media_kit's [Video] with the new
  /// fit — no engine restart.
  BoxFit get fit;
  Future<void> setFit(BoxFit fit);

  /// Opens [path]. Pass `play: false` when a caller needs to seek before
  /// playback starts (quality switches and expired-URL refreshes).
  ///
  /// [headers] are required for signed CDN URLs (YouTube's googlevideo):
  /// without them the server answers 403 and libmpv reports "Failed to open".
  Future<void> open(
    String path, {
    bool play = true,
    Map<String, String>? headers,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<void> stop();
  void dispose();

  /// The rendered video surface. Production = media_kit's texture-backed
  /// [Video] widget (letterboxed, no built-in controls — our control layer
  /// is Lark's, not media_kit's). Fakes return a plain box.
  Widget buildSurface();

  /// Attaches an external audio track to the currently playing video.
  /// Used when the selected video rendition is video-only (DASH) and a
  /// separate audio stream must be merged. The [path] is a direct URL to
  /// the audio stream (e.g., a YouTube googlevideo audio URL).
  ///
  /// Call only after the media is loaded ([waitForReady]) — attaching
  /// external audio before the new media is ready in libmpv causes the
  /// audio-add to be silently dropped, leaving video-only renditions silent.
  ///
  /// Note: [AudioTrack.uri] cannot carry custom HTTP headers. YouTube
  /// googlevideo audio URLs normally accept libmpv's default request without
  /// extra headers; if a future source requires signed audio URLs, this
  /// limitation would need a different approach (e.g., a local proxy).
  Future<void> setExternalAudio(String path);

  /// Clears any external audio track, reverting to the video's own audio
  /// (if muxed) or no audio (if video-only). Call when switching to a
  /// muxed rendition so a previous external track cannot linger.
  ///
  /// Call only after the media is loaded ([waitForReady]) for the same
  /// reason as [setExternalAudio].
  Future<void> clearExternalAudio();

  /// Waits until the newly opened media is loaded in libmpv (duration >
  /// zero), or [timeout] elapses. Must be called after [open] and before
  /// [setExternalAudio]/[clearExternalAudio] so the audio track selection
  /// survives the media load. Never throws — on timeout it proceeds anyway
  /// so playback is never blocked.
  Future<void> waitForReady({Duration timeout = const Duration(seconds: 10)});
}

/// libmpv-backed engine: one [Player] + [VideoController] per screen
/// instance, created in the screen's initState, killed in dispose.
///
/// The [Video] widget holds a wakelock ref while playing (media_kit_video
/// default), so the screen stays awake during playback — Lark behaviour with
/// zero extra dependencies of ours.
class MpvVideoEngine implements VideoEngine {
  MpvVideoEngine() : _player = Player() {
    _controller = VideoController(_player);
  }

  final Player _player;
  late final VideoController _controller;

  @override
  Stream<Duration> get positionStream => _player.stream.position;
  @override
  Stream<Duration> get durationStream => _player.stream.duration;
  @override
  Stream<bool> get playingStream => _player.stream.playing;
  @override
  Stream<bool> get completedStream => _player.stream.completed;
  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Duration get position => _player.state.position;
  @override
  Duration get duration => _player.state.duration;
  @override
  bool get playing => _player.state.playing;
  @override
  double get rate => _player.state.rate;
  @override
  double get volume => _player.state.volume;

  BoxFit _fit = BoxFit.contain;

  @override
  BoxFit get fit => _fit;

  @override
  Future<void> setFit(BoxFit fit) async {
    _fit = fit;
  }

  @override
  Future<void> open(
    String path, {
    bool play = true,
    Map<String, String>? headers,
  }) => _player.open(
    Media(
      path,
      httpHeaders: (headers == null || headers.isEmpty) ? null : headers,
    ),
    play: play,
  );

  @override
  Future<void> setExternalAudio(String path) async {
    // AudioTrack.uri cannot carry custom HTTP headers. YouTube googlevideo
    // audio URLs normally accept libmpv's default request without extra
    // headers; if a future source requires signed audio URLs, this limitation
    // would need a different approach (e.g., a local proxy).
    await _player.setAudioTrack(AudioTrack.uri(path));
  }

  @override
  Future<void> clearExternalAudio() async {
    await _player.setAudioTrack(AudioTrack.auto());
  }

  @override
  Future<void> waitForReady({Duration timeout = const Duration(seconds: 10)}) async {
    // libmpv reports duration once the media metadata is loaded. If it's
    // already non-zero, the media is ready — return immediately.
    if (_player.state.duration > Duration.zero) return;

    final completer = Completer<void>();
    late StreamSubscription<Duration> durationSub;
    late StreamSubscription<String> errorSub;

    durationSub = _player.stream.duration.listen((d) {
      if (d > Duration.zero && !completer.isCompleted) {
        completer.complete();
      }
    });
    errorSub = _player.stream.error.listen((e) {
      if (!completer.isCompleted) completer.completeError(Exception(e));
    });

    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      // Media didn't report ready in time — proceed anyway rather than
      // blocking playback. External audio attach may be lost, but that's
      // better than a hung screen.
    } catch (_) {
      // Error stream fired — proceed anyway.
    } finally {
      await durationSub.cancel();
      await errorSub.cancel();
    }
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration to) => _player.seek(to);
  @override
  Future<void> setRate(double rate) => _player.setRate(rate);
  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);
  @override
  Future<void> stop() => _player.stop();
  @override
  void dispose() {
    _player.dispose();
  }

  @override
  Widget buildSurface() => Video(
    controller: _controller,
    controls: NoVideoControls,
    // Default is Lark's source-ratio letterbox; the more sheet can switch
    // to Fill/Stretch (M8e) without recreating the controller.
    fit: _fit,
  );
}

/// The screen obtains its engine through this factory so tests can inject a
/// fake (native libmpv does not exist in `flutter test`).
final videoEngineFactoryProvider = Provider<VideoEngine Function()>((ref) {
  return MpvVideoEngine.new;
});
