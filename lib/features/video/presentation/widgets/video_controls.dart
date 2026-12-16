// M7 — Lark-style video control layer (Screen-Spec §7.1), re-skinned to the
// rounded-surface player from Image 1:
//
//   cl_head_bar    : iv_back + tv_title + [cast / settings / list] top-right
//   center cluster : iv_play_previous / iv_play / iv_play_next (large pills)
//   video_ope_group: pgs_current + seekbar + pgs_total at bottom
//   bottom row     : headphones / speed / lock / playlist (circular buttons)
//
// The video surface itself gets rounded corners (ClipRRect) — portrait keeps
// a modest radius, landscape goes near-full-bleed.
library;

import 'package:flutter/material.dart';

import '../../../../core/theme/lark_tokens.dart';
import '../../../../core/utils/format.dart';

/// Lark's playback-speed ladder (§7.1 iv_speed: 0.5× … 2.0×).
const List<double> kVideoSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// Human label for a speed step: 1.0 → "1.0", 0.75 → "0.75".
String videoSpeedLabel(double rate) =>
    rate == rate.roundToDouble() ? rate.toStringAsFixed(1) : '$rate';

/// Radius for the rounded video surface. Portrait: modest card radius.
/// Landscape: wider, near-full-bleed (handled by the screen via [borderRadius]).
double videoSurfaceRadius(bool isLandscape) =>
    isLandscape ? 12.0 : 20.0;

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
    this.isLandscape = false,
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

  /// Scrub lifecycle.
  final ValueChanged<Duration> onSeekStart;
  final ValueChanged<Duration> onSeekUpdate;
  final ValueChanged<Duration> onSeekEnd;

  /// Whether the device is in landscape (adjusts layout density).
  final bool isLandscape;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      // Locked state: only the unlock pill is visible.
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
        // Head bar over top scrim.
        Column(
          children: [
            _Scrim(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: LarkTokens.pagePadding * 0.75,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('video-back'),
                        onPressed: onBack,
                        icon: const Icon(
                          Icons.arrow_back,
                          color: Colors.white,
                          size: 24,
                        ),
                        constraints: const BoxConstraints.tightFor(
                          width: 40,
                          height: 40,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${videoSpeedLabel(rate)}×',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Top-right action icons: cast / settings / list
                      _TopAction(
                        key: const ValueKey('video-cast'),
                        icon: Icons.cast,
                        onPressed: onPictureInPicture,
                      ),
                      const SizedBox(width: 8),
                      _TopAction(
                        key: const ValueKey('video-more'),
                        icon: Icons.settings,
                        onPressed: onMore,
                      ),
                      const SizedBox(width: 8),
                      _TopAction(
                        key: const ValueKey('video-rotate'),
                        icon: Icons.screen_rotation,
                        onPressed: onRotate,
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        key: const ValueKey('video-lock'),
                        onPressed: onLock,
                        icon: const Icon(
                          Icons.lock_outline,
                          color: Colors.white,
                          size: 24,
                        ),
                        constraints: const BoxConstraints.tightFor(
                          width: 40,
                          height: 40,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            // Bottom progress bar row over bottom scrim.
            _Scrim(
              flip: true,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: LarkTokens.pagePadding * 0.75,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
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
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 8,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 16,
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
                                        Duration(
                                          milliseconds: (v * ms).round(),
                                        ),
                                      ),
                                onChangeStart: ms == 0
                                    ? null
                                    : (v) => onSeekStart(
                                        Duration(
                                          milliseconds: (v * ms).round(),
                                        ),
                                      ),
                                onChangeEnd: ms == 0
                                    ? null
                                    : (v) => onSeekEnd(
                                        Duration(
                                          milliseconds: (v * ms).round(),
                                        ),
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
                      const SizedBox(height: 14),
                      // Bottom action row: headphones / speed / lock / playlist
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _BottomAction(
                            key: const ValueKey('video-headphones'),
                            icon: Icons.headphones,
                            label: 'Audio',
                            onTap: onRateCycle,
                          ),
                          const SizedBox(width: 20),
                          _BottomAction(
                            key: const ValueKey('video-speed'),
                            icon: Icons.speed,
                            label: 'Speed',
                            onTap: onRateCycle,
                          ),
                          const SizedBox(width: 20),
                          _BottomAction(
                            key: const ValueKey('video-lock-bottom'),
                            icon: Icons.lock,
                            label: 'Lock',
                            onTap: onLock,
                          ),
                          const SizedBox(width: 20),
                          _BottomAction(
                            key: const ValueKey('video-playlist'),
                            icon: Icons.playlist_play,
                            label: 'Queue',
                            onTap: onMore,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        // Center transport cluster (prev / pause / next).
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _TransportButton(
                key: const ValueKey('video-prev'),
                onPressed: canGoPrevious ? onPrevious : null,
                icon: Icons.skip_previous,
                enabled: canGoPrevious,
              ),
              const SizedBox(width: 20),
              _TransportButton(
                key: const ValueKey('video-play'),
                onPressed: onPlayPause,
                icon: isPlaying ? Icons.pause : Icons.play_arrow,
                enabled: true,
                isLarge: true,
              ),
              const SizedBox(width: 20),
              _TransportButton(
                key: const ValueKey('video-next'),
                onPressed: canGoNext ? onNext : null,
                icon: Icons.skip_next,
                enabled: canGoNext,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Small top-right icon button (cast / settings / list).
class _TopAction extends StatelessWidget {
  const _TopAction({
    super.key,
    required this.icon,
    required this.onPressed,
  });

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: Icon(icon, color: Colors.white, size: 22),
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
    );
  }
}

/// Bottom action button (icon + label).
class _BottomAction extends StatelessWidget {
  const _BottomAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(1000),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white70, size: 22),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Center transport pill button (prev / play / next).
Widget _TransportButton({
  required Key key,
  required VoidCallback? onPressed,
  required IconData icon,
  required bool enabled,
  bool isLarge = false,
}) {
  final size = isLarge ? 56.0 : 44.0;
  return IconButton(
    key: key,
    onPressed: enabled ? onPressed : null,
    icon: Icon(icon, color: enabled ? Colors.white : Colors.white38, size: isLarge ? 28 : 22),
    style: IconButton.styleFrom(
      backgroundColor: Colors.black54,
      shape: const CircleBorder(),
      minimumSize: Size.square(size),
      maximumSize: Size.square(size),
    ),
    constraints: BoxConstraints.tightFor(width: size, height: size),
  );
}

/// Top/bottom black gradient scrim so head and progress rows stay readable
/// over bright video frames.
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
