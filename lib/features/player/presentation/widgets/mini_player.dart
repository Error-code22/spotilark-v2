// Mini player — bottom bar, always visible
// Ported from spotilark-app v1 — ADD DON'T DELETE
//
// Desktop: left (cover+title+like), center (waveform+controls), volume, right (controls)
// Mobile: progress bar + cover + title/artist + play/next, swipe up → now playing
//
// Uses v2's playback providers: mediaItemProvider, playbackStateProvider,
// positionTickerProvider, playbackDurationProvider, playModeProvider,
// audioHandlerProvider. Some wiring (like toggle, dominant color) is
// placeholder to be completed during the UI/UX session.

import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/lark_theme.dart';
import '../../../playback/data/playback_providers.dart';
import '../../../library/presentation/widgets/cover_art_widget.dart';

/// Formats a duration as MM:SS or H:MM:SS.
String _formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
}

/// Simple debounce timer to prevent rapid re-triggers within 500ms.
class _DebounceTimer {
  DateTime? _lastTime;

  bool canFire() {
    final now = DateTime.now();
    if (_lastTime != null &&
        now.difference(_lastTime!) < const Duration(milliseconds: 500)) {
      return false;
    }
    _lastTime = now;
    return true;
  }
}

/// Scrolls text back and forth when it overflows, like a news ticker.
class _MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle style;

  const _MarqueeText({required this.text, required this.style});

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  bool _needsScroll = false;
  double _textWidth = 0;
  double _containerWidth = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _animation = Tween<double>(begin: 0, end: 0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(_MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _controller.stop();
      _needsScroll = false;
      _textWidth = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  void _measure() {
    if (!mounted) return;
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    _textWidth = painter.width;
    painter.dispose();

    final containerBox = context.findRenderObject() as RenderBox?;
    if (containerBox == null) return;
    _containerWidth = containerBox.size.width;

    final shouldScroll = _textWidth > _containerWidth + 4;

    if (shouldScroll != _needsScroll) {
      _needsScroll = shouldScroll;
      if (_needsScroll) {
        final scrollDistance = _textWidth - _containerWidth;
        _animation = Tween<double>(begin: 0, end: -scrollDistance).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
        );
        _controller
          ..reset()
          ..repeat(reverse: true, period: const Duration(seconds: 8));
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(_needsScroll ? _animation.value : 0, 0),
            child: child,
          );
        },
        child: Text(
          widget.text,
          style: widget.style,
          maxLines: 1,
          overflow: TextOverflow.visible,
          softWrap: false,
        ),
      ),
    );
  }
}

/// Bottom mini player, 80px tall, always visible above the navigation.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const SizedBox(
      height: 80,
      child: _MiniPlayerContent(),
    );
  }
}

/// Stateful content of the mini player.
class _MiniPlayerContent extends ConsumerWidget {
  const _MiniPlayerContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDesktop =
        Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    final larkExt = theme.extension<LarkThemeExtension>();
    final defaultBg = larkExt?.miniPlayerBg ?? theme.cardColor;

    final Color bgColor;
    if (isDesktop) {
      final dominantColor = ref.watch(dominantColorProvider);
      final base = dominantColor != null
          ? Color.lerp(dominantColor, defaultBg, 0.4) ?? defaultBg
          : defaultBg;
      final hsl = HSLColor.fromColor(base);
      bgColor = hsl.withLightness(
        theme.brightness == Brightness.dark
            ? hsl.lightness.clamp(0.0, 0.38).toDouble()
            : hsl.lightness.clamp(0.6, 1.0).toDouble(),
      ).toColor();
    } else {
      bgColor = theme.brightness == Brightness.dark
          ? const Color(0xFF1E1E1E)
          : Colors.white;
    }

    final debounce = _DebounceTimer();
    final isDark = theme.brightness == Brightness.dark;

    // Skeleton state — no track loaded. Show shimmer placeholders instead of
    // real content; the bar stays visible either way.
    final item = ref.watch(mediaItemProvider).value;
    if (item == null) {
      if (isDesktop) {
        return _DesktopSkeleton(theme: theme);
      }
      return _MobileSkeleton(
        theme: theme,
        base: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFE0E0E0),
        highlight: isDark ? const Color(0xFF3A3A3A) : const Color(0xFFF0F0F0),
      );
    }

    Future<void> _openNowPlaying() async {
      if (!debounce.canFire()) return;
      if (!context.mounted) return;
      await Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 350),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (context, animation, secondaryAnimation) =>
              const _NowPlayingPlaceholder(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curve = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(curve),
              child: child,
            );
          },
        ),
      );
    }

    return Listener(
      onPointerMove: isDesktop
          ? null
          : (details) {
              if (details.delta.dy < -8) {
                _openNowPlaying();
              }
            },
      child: GestureDetector(
        onHorizontalDragEnd: isDesktop
            ? null
            : (details) {
                if (details.primaryVelocity == null) return;
                final handler = ref.read(audioHandlerProvider);
                if (details.primaryVelocity! < -300) {
                  handler.skipToPrevious();
                } else if (details.primaryVelocity! > 300) {
                  handler.skipToNext();
                }
              },
        child: Container(
          height: 80,
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              top: BorderSide(
                color: theme.dividerColor,
                width: 0.5,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 16,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: isDesktop
              ? _buildDesktopLayout(context, theme, ref)
              : _buildMobileLayout(context, theme, ref, _openNowPlaying),
        ),
      ),
    );
  }

  // ─── DESKTOP LAYOUT ──────────────────────────────────────────────────────
  Widget _buildDesktopLayout(
      BuildContext context, ThemeData theme, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox(
            width: 260,
            child: GestureDetector(
              onTap: () {
                // Open now playing — handled by mobile layout callback
              },
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  _TrackInfoLeft(theme: theme),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Consumer(
                      builder: (context, ref, child) {
                        final item = ref.watch(mediaItemProvider).value;
                        if (item == null) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _MarqueeText(
                              text: item.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.9),
                              ),
                            ),
                            Text(
                              item.artist ?? 'Unknown Artist',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _DesktopCenter(theme: theme, ref: ref),
              ),
            ),
          ),
          const SizedBox(width: 16),
          _DesktopControls(theme: theme, ref: ref),
          const SizedBox(width: 4),
          _VolumeSlider(theme: theme, ref: ref),
        ],
      ),
    );
  }

  // ─── MOBILE LAYOUT ───────────────────────────────────────────────────────
  Widget _buildMobileLayout(
      BuildContext context, ThemeData theme, WidgetRef ref,
      Future<void> Function() openNowPlaying) {
    final isDark = theme.brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subTextColor = isDark ? Colors.white54 : Colors.black45;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 4),
            child: Consumer(
              builder: (context, ref, child) {
                final positionAsync = ref.watch(positionTickerProvider);
                final durationAsync = ref.watch(playbackDurationProvider);
                final position = positionAsync.value ?? Duration.zero;
                final total = durationAsync.value ?? Duration.zero;
                if (total.inMilliseconds <= 0) {
                  return const SizedBox(height: 3);
                }
                final progress =
                    position.inMilliseconds / total.inMilliseconds;
                return SizedBox(
                  height: 3,
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    backgroundColor: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      theme.colorScheme.primary,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: openNowPlaying,
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    children: [
                      _TrackInfoLeft(
                        theme: theme,
                        textColor: textColor,
                        subTextColor: subTextColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Consumer(
                              builder: (context, ref, child) {
                                final item = ref.watch(mediaItemProvider).value;
                                return Text(
                                  item?.title ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: textColor,
                                  ),
                                );
                              },
                            ),
                            Consumer(
                              builder: (context, ref, child) {
                                final item = ref.watch(mediaItemProvider).value;
                                return Text(
                                  item?.artist ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: subTextColor,
                                    fontWeight: FontWeight.w500,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Consumer(
                builder: (context, ref, child) {
                  final state = ref.watch(playbackStateProvider).value;
                  final item = ref.watch(mediaItemProvider).value;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _PlayPauseButton(
                        isPlaying: state?.playing ?? false,
                        ref: ref,
                      ),
                      _SkipButton(
                        icon: Icons.skip_next,
                        onTap: item != null
                            ? () => ref.read(audioHandlerProvider).skipToNext()
                            : null,
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── DESKTOP SKELETON ────────────────────────────────────────────────────
  Widget _DesktopSkeleton({required ThemeData theme}) {
    final isDark = theme.brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF2A2A2A) : const Color(0xFFE0E0E0);
    final highlight =
        isDark ? const Color(0xFF3A3A3A) : const Color(0xFFF0F0F0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          SizedBox(
            width: 260,
            child: Row(
              children: [
                _ShimmerBox(
                  size: 48,
                  radius: 10,
                  base: base,
                  highlight: highlight,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ShimmerLine(
                        widthFraction: 0.72,
                        height: 18,
                        base: base,
                        highlight: highlight,
                      ),
                      const SizedBox(height: 6),
                      _ShimmerLine(
                        widthFraction: 0.55,
                        height: 14,
                        base: base,
                        highlight: highlight,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ShimmerBox(
                      size: 44,
                      radius: 22,
                      base: base,
                      highlight: highlight,
                    ),
                    const SizedBox(height: 8),
                    _ShimmerLine(
                      widthFraction: 1.0,
                      height: 3,
                      base: base,
                      highlight: highlight,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ShimmerBox(
                size: 28,
                radius: 14,
                base: base,
                highlight: highlight,
              ),
              const SizedBox(width: 8),
              _ShimmerBox(
                size: 28,
                radius: 14,
                base: base,
                highlight: highlight,
              ),
              const SizedBox(width: 8),
              _ShimmerBox(
                size: 28,
                radius: 14,
                base: base,
                highlight: highlight,
              ),
            ],
          ),
          const SizedBox(width: 4),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ShimmerBox(
                size: 28,
                radius: 14,
                base: base,
                highlight: highlight,
              ),
              const SizedBox(height: 6),
              _ShimmerLine(
                widthFraction: 1.0,
                height: 3,
                base: base,
                highlight: highlight,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── MOBILE SKELETON ─────────────────────────────────────────────────────
  Widget _MobileSkeleton({
    required ThemeData theme,
    required Color base,
    required Color highlight,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 4),
            child: _ShimmerLine(
              widthFraction: 1.0,
              height: 3,
              base: base,
              highlight: highlight,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    _ShimmerBox(
                      size: 48,
                      radius: 10,
                      base: base,
                      highlight: highlight,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ShimmerLine(
                            widthFraction: 0.72,
                            height: 18,
                            base: base,
                            highlight: highlight,
                          ),
                          const SizedBox(height: 6),
                          _ShimmerLine(
                            widthFraction: 0.55,
                            height: 14,
                            base: base,
                            highlight: highlight,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ShimmerBox(
                    size: 44,
                    radius: 22,
                    base: base,
                    highlight: highlight,
                  ),
                  const SizedBox(width: 8),
                  _ShimmerBox(
                    size: 36,
                    radius: 18,
                    base: base,
                    highlight: highlight,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

// ─── TRACK INFO LEFT ────────────────────────────────────────────────────────
class _TrackInfoLeft extends ConsumerWidget {
  final ThemeData theme;
  final Color? textColor;
  final Color? subTextColor;

  const _TrackInfoLeft({
    required this.theme,
    this.textColor,
    this.subTextColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(mediaItemProvider).value;
    if (item == null) {
      return CoverArt(
        url: null,
        size: 48,
        borderRadius: 8,
      );
    }
    return CoverArt(
      url: item.artUri?.toString(),
      size: 48,
      borderRadius: 8,
      localFilePath: null,
    );
  }
}

// ─── DESKTOP CENTER (controls + waveform) ──────────────────────────────────
class _DesktopCenter extends ConsumerWidget {
  final ThemeData theme;
  final WidgetRef ref;

  const _DesktopCenter({required this.theme, required this.ref});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final positionAsync = ref.watch(positionTickerProvider);
    final durationAsync = ref.watch(playbackDurationProvider);
    final position = positionAsync.value ?? Duration.zero;
    final duration = durationAsync.value ?? Duration.zero;
    final item = ref.watch(mediaItemProvider).value;

    if (item == null) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _SkipButton(
              icon: Icons.replay_10,
              onTap: () {
                final handler = ref.read(audioHandlerProvider);
                final target = position - const Duration(seconds: 10);
                handler.seek(target < Duration.zero ? Duration.zero : target);
              },
            ),
            _SkipButton(
              icon: Icons.skip_previous,
              onTap: () =>
                  ref.read(audioHandlerProvider).skipToPrevious(),
            ),
            _PlayPauseButton(
              isPlaying: ref.watch(playbackStateProvider).value?.playing ?? false,
              ref: ref,
            ),
            _SkipButton(
              icon: Icons.skip_next,
              onTap: () =>
                  ref.read(audioHandlerProvider).skipToNext(),
            ),
            _SkipButton(
              icon: Icons.forward_10,
              onTap: () {
                final handler = ref.read(audioHandlerProvider);
                final target = position + const Duration(seconds: 10);
                handler.seek(target > duration ? duration : target);
              },
            ),
          ],
        ),
        const SizedBox(height: 2),
        if (duration.inMilliseconds > 0)
          Row(
            children: [
              Text(
                _formatDuration(position),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _MiniWaveform(
                  currentTime: position,
                  duration: duration,
                  trackId: item.id,
                  onSeek: (d) =>
                      ref.read(audioHandlerProvider).seek(d),
                  height: 32,
                  barCount: 200,
                  barGap: 0.5,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _formatDuration(duration),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

// ─── DESKTOP CONTROLS (like / shuffle / repeat) ────────────────────────────
class _DesktopControls extends ConsumerWidget {
  final ThemeData theme;
  final WidgetRef ref;

  const _DesktopControls({required this.theme, required this.ref});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playMode = ref.watch(playModeProvider);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(
            Icons.favorite_border,
            size: 18,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          onPressed: () {
            // Like toggle — wired during UI/UX session
          },
        ),
        IconButton(
          icon: Icon(
            playMode == PlayMode.shuffle ? Icons.shuffle : Icons.shuffle_outlined,
            size: 18,
            color: playMode == PlayMode.shuffle
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface.withValues(alpha: 0.45),
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          onPressed: () =>
              ref.read(playModeProvider.notifier).cycle(),
        ),
        IconButton(
          icon: Icon(
            playMode == PlayMode.single
                ? Icons.repeat_one
                : (playMode == PlayMode.all ? Icons.repeat : Icons.repeat_outlined),
            size: 18,
            color: playMode != PlayMode.all
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface.withValues(alpha: 0.45),
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          onPressed: () =>
              ref.read(playModeProvider.notifier).cycle(),
        ),
      ],
    );
  }
}

// ─── VOLUME SLIDER (inline, CustomPaint) ───────────────────────────────────
class _VolumeSlider extends ConsumerWidget {
  final ThemeData theme;
  final WidgetRef ref;

  const _VolumeSlider({required this.theme, required this.ref});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Volume control — wired during UI/UX session.
    // ref.read(audioHandlerProvider).volume / setVolume() available on handler.
    final volume = 1.0;

    return GestureDetector(
      onHorizontalDragStart: (details) {
        _updateVolume(context, ref, details.globalPosition);
      },
      onHorizontalDragUpdate: (details) {
        _updateVolume(context, ref, details.globalPosition);
      },
      child: SizedBox(
        width: 120,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              volume <= 0
                  ? Icons.volume_off
                  : volume < 0.5
                      ? Icons.volume_down
                      : Icons.volume_up,
              size: 16,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return CustomPaint(
                      size: Size(constraints.maxWidth, 3),
                      painter: _VolumeBarPainter(
                        value: volume,
                        activeColor: theme.colorScheme.primary,
                        inactiveColor: theme.colorScheme.onSurface
                            .withValues(alpha: 0.15),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _updateVolume(BuildContext context, WidgetRef ref, Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final localX = box.globalToLocal(globalPosition).dx;
    final sliderWidth = box.size.width - 32;
    final fraction = ((localX - 24) / sliderWidth).clamp(0.0, 1.0);
    // Volume setter — wired during UI/UX session
    // ref.read(audioHandlerProvider).setVolume(fraction);
  }
}

class _VolumeBarPainter extends CustomPainter {
  final double value;
  final Color activeColor;
  final Color inactiveColor;

  _VolumeBarPainter({
    required this.value,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      const Radius.circular(2),
    );
    canvas.drawRRect(rrect, Paint()..color = inactiveColor);

    final activeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width * value, size.height),
      const Radius.circular(2),
    );
    canvas.drawRRect(activeRect, Paint()..color = activeColor);

    final thumbX = size.width * value;
    canvas.drawCircle(
      Offset(thumbX, size.height / 2),
      5,
      Paint()..color = activeColor,
    );
  }

  @override
  bool shouldRepaint(covariant _VolumeBarPainter old) =>
      old.value != value ||
      old.activeColor != activeColor;
}

// ─── PLAYBACK CONTROLS ──────────────────────────────────────────────────────
class _PlayPauseButton extends ConsumerWidget {
  final bool isPlaying;
  final WidgetRef ref;

  const _PlayPauseButton({required this.isPlaying, required this.ref});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return IconButton(
      icon: Icon(
        isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
        size: 40,
      ),
      color: theme.colorScheme.onSurface,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      onPressed: () async {
        final handler = ref.read(audioHandlerProvider);
        if (isPlaying) {
          await handler.pause();
        } else {
          await handler.play();
        }
      },
    );
  }
}

class _SkipButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _SkipButton({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      icon: Icon(icon, size: 28),
      color: theme.colorScheme.onSurface.withValues(
        alpha: onTap != null ? 0.6 : 0.25,
      ),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      onPressed: onTap,
    );
  }
}

// ─── MINI WAVEFORM (simplified for mini player) ─────────────────────────────
class _MiniWaveform extends StatefulWidget {
  final Duration currentTime;
  final Duration duration;
  final String trackId;
  final ValueChanged<Duration> onSeek;
  final double height;
  final int barCount;
  final double barGap;

  const _MiniWaveform({
    required this.currentTime,
    required this.duration,
    required this.trackId,
    required this.onSeek,
    this.height = 32.0,
    this.barCount = 180,
    this.barGap = 1.0,
  });

  @override
  State<_MiniWaveform> createState() => _MiniWaveformState();
}

class _MiniWaveformState extends State<_MiniWaveform> {
  late List<double> _barHeights;

  @override
  void initState() {
    super.initState();
    _barHeights = _generateWaveform(widget.trackId, widget.barCount);
  }

  List<double> _generateWaveform(String trackId, int count) {
    final hash = trackId.hashCode;
    final rng = math.Random(hash);
    return List.generate(count, (index) {
      final envelope = math.sin(index / count * math.pi);
      final rawHeight = 0.15 + rng.nextDouble() * 0.85;
      return (rawHeight * 0.6 + envelope * 0.4).clamp(0.1, 1.0);
    });
  }

  double get _currentProgress {
    if (widget.duration.inMilliseconds <= 0) return 0.0;
    return (widget.currentTime.inMilliseconds /
            widget.duration.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  void _seekTo(double fraction) {
    if (widget.duration.inMilliseconds <= 0) return;
    final targetMs = (fraction * widget.duration.inMilliseconds).toInt();
    widget.onSeek(Duration(milliseconds: targetMs));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            final fraction =
                (details.localPosition.dx / width).clamp(0.0, 1.0);
            _seekTo(fraction);
          },
          onHorizontalDragUpdate: (details) {
            final fraction =
                (details.localPosition.dx / width).clamp(0.0, 1.0);
            _seekTo(fraction);
          },
          child: SizedBox(
            height: widget.height,
            width: width,
            child: CustomPaint(
              painter: _WaveformProgressBarPainter(
                barHeights: _barHeights,
                progress: _currentProgress,
                hoverRatio: null,
                activeColor: Theme.of(context).colorScheme.primary,
                inactiveColor: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.18),
                gap: widget.barGap,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformProgressBarPainter extends CustomPainter {
  final List<double> barHeights;
  final double progress;
  final double? hoverRatio;
  final Color activeColor;
  final Color inactiveColor;
  final double gap;

  _WaveformProgressBarPainter({
    required this.barHeights,
    required this.progress,
    required this.hoverRatio,
    required this.activeColor,
    required this.inactiveColor,
    required this.gap,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final barCount = barHeights.length;
    final totalGap = (barCount - 1) * gap;
    final barWidth = math.max(1.0, (size.width - totalGap) / barCount);

    final playedX = size.width * progress;

    final paint = Paint();

    for (int i = 0; i < barCount; i++) {
      final x = i * (barWidth + gap);
      final amp = barHeights[i];
      final barH = math.max(2.0, amp * (size.height - 4));
      final y = (size.height - barH) / 2;

      final barMid = x + barWidth / 2;
      final played = barMid < playedX;

      paint.color = played
          ? activeColor.withValues(alpha: 0.95)
          : inactiveColor;

      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, barWidth, barH),
        const Radius.circular(2),
      );
      canvas.drawRRect(rrect, paint);
    }

    if (progress > 0) {
      paint.color = Colors.white.withValues(alpha: 0.85);
      canvas.drawRect(
        Rect.fromLTWH(playedX - 1, 0, 2, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformProgressBarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.hoverRatio != hoverRatio ||
        oldDelegate.activeColor != activeColor;
  }
}

class _NowPlayingPlaceholder extends StatelessWidget {
  const _NowPlayingPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Now Playing')),
      body: const Center(
        child: Text('Now Playing screen — wired during UI/UX session'),
      ),
    );
  }
}

/// Placeholder provider for dominant color on desktop mini player.
final dominantColorProvider = Provider<Color?>((ref) => null);

/// Shimmer box — animated placeholder box for skeleton state.
class _ShimmerBox extends StatefulWidget {
  final double size;
  final double radius;
  final Color base;
  final Color highlight;

  const _ShimmerBox({
    required this.size,
    required this.radius,
    required this.base,
    required this.highlight,
  });

  @override
  State<_ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<_ShimmerBox>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1, milliseconds: 500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final value = _controller.value;
        return CustomPaint(
          size: Size(widget.size, widget.size),
          painter: _ShimmerPainter(
            progress: value,
            base: widget.base,
            highlight: widget.highlight,
            radius: widget.radius,
          ),
        );
      },
    );
  }
}

/// Shimmer line — animated placeholder line for skeleton text/progress.
class _ShimmerLine extends StatefulWidget {
  final double widthFraction;
  final double height;
  final Color base;
  final Color highlight;

  const _ShimmerLine({
    required this.widthFraction,
    required this.height,
    required this.base,
    required this.highlight,
  });

  @override
  State<_ShimmerLine> createState() => _ShimmerLineState();
}

class _ShimmerLineState extends State<_ShimmerLine>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1, milliseconds: 500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth * widget.widthFraction;
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final value = _controller.value;
            return CustomPaint(
              size: Size(width, widget.height),
              painter: _ShimmerPainter(
                progress: value,
                base: widget.base,
                highlight: widget.highlight,
                radius: widget.height / 2,
              ),
            );
          },
        );
      },
    );
  }
}

/// Paints a sweeping gradient highlight across a base color — the skeleton
/// shimmer effect.
class _ShimmerPainter extends CustomPainter {
  @override
  bool shouldRepaint(covariant _ShimmerPainter old) =>
      old.progress != progress;
  final double progress;
  final Color base;
  final Color highlight;
  final double radius;

  _ShimmerPainter({
    required this.progress,
    required this.base,
    required this.highlight,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Base rect
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(radius),
      ),
      Paint()..color = base,
    );

    // Sweeping highlight — a lighter band moving left to right
    const sweepWidth = 0.4; // 40% of width
    final center = progress * (1.0 + sweepWidth) - sweepWidth / 2;
    if (center > -sweepWidth / 2 && center < 1.0 + sweepWidth / 2) {
      final sweepLeft = (center - sweepWidth / 2) * size.width;
      final sweepRight = (center + sweepWidth / 2) * size.width;
      final sweepPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            highlight.withValues(alpha: 0.0),
            highlight,
            highlight.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.5, 1.0],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ).createShader(Rect.fromLTWH(sweepLeft, 0, sweepRight - sweepLeft, size.height));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(sweepLeft, 0, sweepRight - sweepLeft, size.height),
          Radius.circular(radius),
        ),
        sweepPaint,
      );
    }
  }
}
