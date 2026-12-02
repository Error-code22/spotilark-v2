// M7 — the video control layer: a 1:1 transcription of Lark's
// `cl_video_ope` group (Screen-Spec §7.1):
//
//   cl_head_bar    : iv_back + tv_title + iv_speed (0.5×…2.0×) + Rotate +
//                    iv_more (M8e) + ll_lock
//   center cluster : iv_play_previous / iv_play / iv_play_next
//   video_ope_group: pgs_current + seekbar + pgs_total
//   ll_unlock      : when locked, the unlock pill is the ONLY visible thing
//
// Pure state/callback widget — the screen owns the engine, the orientation
// and the auto-hide timer; widget tests drive this layer directly.

import 'package:flutter/material.dart';

import '../../../../core/utils/format.dart';

/// Lark's playback-speed ladder (§7.1 iv_speed: 0.5× … 2.0×).
const List<double> kVideoSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// Human label for a speed step: 1.0 → "1.0", 0.75 → "0.75".
String videoSpeedLabel(double rate) =>
    rate == rate.roundToDouble() ? rate.toStringAsFixed(1) : '$rate';

class VideoControlsOverlay extends StatelessWidget {
  const VideoControlsOverlay({
    super.key,
    required this.title,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.rate,
    required this.locked,
    required this.canGoPrevious,
    required this.canGoNext,
    required this.onBack,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onRateCycle,
    required this.onRotate,
    required this.onMore,
    required this.onLock,
    required this.onUnlock,
    required this.onSeekStart,
    required this.onSeekUpdate,
    required this.onSeekEnd,
    required this.onPictureInPicture,
  });

  final String title;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final double rate;
  final bool locked;
  final bool canGoPrevious;
  final bool canGoNext;

  final VoidCallback onBack;
  final VoidCallback onPlayPause;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onRateCycle;

  /// Lark's `ll_switch_orientation` — portrait ↔ landscape.
  final VoidCallback onRotate;

  /// M12 — Picture-in-Picture. Only available on Android 8.0+.
  final VoidCallback onPictureInPicture;

  /// Lark's `iv_more` — aspect-ratio sheet.
  final VoidCallback onMore;

  final VoidCallback onLock;
  final VoidCallback onUnlock;

  /// Scrub lifecycle: start anchors the drag, update is the live value
  /// (libmpv seeks are cheap — Lark scrubs live too), end commits.
  final ValueChanged<Duration> onSeekStart;
  final ValueChanged<Duration> onSeekUpdate;
  final ValueChanged<Duration> onSeekEnd;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      // Lark's ll_unlock: locked state shows nothing but the unlock pill.
      return SafeArea(
        child: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, top: 8),
            child: Material(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(1000),
              child: InkWell(
                key: const ValueKey('video-unlock'),
                borderRadius: BorderRadius.circular(1000),
                onTap: onUnlock,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_open, size: 16, color: Colors.white),
                      SizedBox(width: 6),
                      Text(
                        'Unlock',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final ms = duration.inMilliseconds;
    final sliderValue = ms == 0
        ? 0.0
        : (position.inMilliseconds / ms).clamp(0.0, 1.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Head bar (cl_head_bar) over a scrim, bottom row (video_ope_group)
        // over its own scrim — the middle stays clear for the video.
        Column(
          children: [
            _Scrim(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('video-back'),
                        onPressed: onBack,
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      // iv_speed — Lark cycles the ladder on tap.
                      InkWell(
                        key: const ValueKey('video-speed'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: onRateCycle,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text(
                            '${videoSpeedLabel(rate)}×',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: const ValueKey('video-rotate'),
                        tooltip: 'Rotate',
                        onPressed: onRotate,
                        icon: const Icon(
                          Icons.screen_rotation,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('video-pip'),
                        tooltip: 'Picture-in-picture',
                        onPressed: onPictureInPicture,
                        icon: const Icon(
                          Icons.picture_in_picture,
                          color: Colors.white,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('video-more'),
                        tooltip: 'More',
                        onPressed: onMore,
                        icon: const Icon(Icons.more_vert, color: Colors.white),
                      ),
                      IconButton(
                        key: const ValueKey('video-lock'),
                        onPressed: onLock,
                        icon: const Icon(
                          Icons.lock_outline,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            _Scrim(
              flip: true,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Text(
                        formatClockHms(position),
                        key: const ValueKey('video-position'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 7,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 14,
                            ),
                            inactiveTrackColor: Colors.white24,
                            activeTrackColor: Colors.white,
                            thumbColor: Colors.white,
                            overlayColor: Colors.white.withValues(alpha: 0.2),
                          ),
                          child: Slider(
                            key: const ValueKey('video-seek'),
                            value: sliderValue,
                            onChanged: ms == 0
                                ? null
                                : (v) => onSeekUpdate(
                                    Duration(milliseconds: (v * ms).round()),
                                  ),
                            onChangeStart: ms == 0
                                ? null
                                : (v) => onSeekStart(
                                    Duration(milliseconds: (v * ms).round()),
                                  ),
                            onChangeEnd: ms == 0
                                ? null
                                : (v) => onSeekEnd(
                                    Duration(milliseconds: (v * ms).round()),
                                  ),
                          ),
                        ),
                      ),
                      Text(
                        formatDurationHms(duration),
                        key: const ValueKey('video-total'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        // Center transport cluster (iv_play_previous / iv_play / iv_play_next).
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const ValueKey('video-prev'),
                onPressed: canGoPrevious ? onPrevious : null,
                iconSize: 40,
                icon: Icon(
                  Icons.skip_previous,
                  color: canGoPrevious ? Colors.white : Colors.white38,
                ),
              ),
              const SizedBox(width: 24),
              IconButton(
                key: const ValueKey('video-play'),
                onPressed: onPlayPause,
                iconSize: 64,
                icon: Icon(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 24),
              IconButton(
                key: const ValueKey('video-next'),
                onPressed: canGoNext ? onNext : null,
                iconSize: 40,
                icon: Icon(
                  Icons.skip_next,
                  color: canGoNext ? Colors.white : Colors.white38,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Top/bottom black gradient scrim so head and pgs rows stay readable over
/// bright video frames (Lark's view_background).
class _Scrim extends StatelessWidget {
  const _Scrim({required this.child, this.flip = false});

  final Widget child;
  final bool flip;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: flip ? Alignment.bottomCenter : Alignment.topCenter,
          end: flip ? Alignment.topCenter : Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.65), Colors.transparent],
        ),
      ),
      child: child,
    );
  }
}
