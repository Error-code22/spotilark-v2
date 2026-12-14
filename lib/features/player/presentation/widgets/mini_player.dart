// Mini player — bottom bar, always visible
// Ported from spotilark-app v1 — ADD DON'T DELETE
//
// Desktop: left (cover+title+like), center (waveform+controls), volume, right (controls)
// Mobile: progress bar + cover + title/artist + play/next, swipe up → now playing
//
// Uses v2's playback providers: mediaItemProvider, playbackStateProvider,
// positionTickerProvider, playbackDurationProvider, playModeProvider,
// audioHandlerProvider. The pill is tinted with the cover's dominant color
// via coverColorProvider.

import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/presentation/tabs/songs_tab.dart';
import '../../../library/presentation/widgets/album_art.dart';
import '../../../library/presentation/widgets/cover_color.dart';
import '../../../playback/data/playback_providers.dart';
import '../../../library/data/library_providers.dart';
import '../../../../core/theme/lark_tokens.dart';

/// Requests the player shell to expand from the minibar to the full player panel.
class ShellExpandNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void requestExpand() => state = true;

  void clear() => state = false;
}

final shellExpandProvider = NotifierProvider<ShellExpandNotifier, bool>(ShellExpandNotifier.new);

/// Whether the pill should use the desktop row layout. Overridable so widget
/// tests (which run on a desktop host) can exercise the phone layout.
final miniPlayerDesktopProvider = Provider<bool>(
  (ref) => Platform.isWindows || Platform.isMacOS || Platform.isLinux,
);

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

/// Bottom mini player, 52px tall, always visible above the navigation.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const _MiniPlayerContent();
  }
}

/// Stateful content of the mini player.
class _MiniPlayerContent extends ConsumerStatefulWidget {
  const _MiniPlayerContent();

  @override
  ConsumerState<_MiniPlayerContent> createState() => _MiniPlayerContentState();
}

class _MiniPlayerContentState extends ConsumerState<_MiniPlayerContent>
    with SingleTickerProviderStateMixin {
  // Horizontal drag animation controller
  late final AnimationController _dragController;

  // Persistent so rapid swipes cannot re-trigger expand while one is pending.
  final _DebounceTimer _debounce = _DebounceTimer();

  // Track the drag direction for animated switcher
  int _lastSkipDirection = 0; // -1 = previous (swipe right), 1 = next (swipe left), 0 = unknown

  @override
  void initState() {
    super.initState();
    _dragController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    // No curve: the pill must follow the finger 1:1 while dragging. The
    // animateTo calls below apply their own curves for release/return.
  }

  @override
  void dispose() {
    _dragController.dispose();
    super.dispose();
  }

  // Constants for gesture thresholds
  static const double _kMaxDragDistance = 60.0; // Max horizontal drag offset (dp)
  static const double _kDragCommitThreshold = 40.0; // Distance to commit skip (dp)
  static const double _kVelocityThreshold = 300.0; // Velocity to commit skip (px/s)
  static const Duration _kCommitAnimationDuration = Duration(milliseconds: 150);
  static const Duration _kReturnAnimationDuration = Duration(milliseconds: 200);

  void _handleDragStart(DragStartDetails details) {
    _dragController.stop();
    _dragController.value = 0.0;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    // Only handle horizontal drag
    if (details.primaryDelta == null) return;
    
    final delta = details.primaryDelta!;
    // Apply rubber-band resistance beyond max distance
    double newValue = _dragController.value + delta / _kMaxDragDistance;
    
    // Clamp with rubber band effect
    if (newValue > 1.0) {
      newValue = 1.0 + (newValue - 1.0) * 0.3;
    } else if (newValue < -1.0) {
      newValue = -1.0 + (newValue + 1.0) * 0.3;
    }
    
    newValue = newValue.clamp(-1.5, 1.5);
    _dragController.value = newValue;
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dx;
    final dragDistance = _dragController.value * _kMaxDragDistance;
    
    final shouldSkipNext = velocity < -_kVelocityThreshold || dragDistance < -_kDragCommitThreshold;
    final shouldSkipPrevious = velocity > _kVelocityThreshold || dragDistance > _kDragCommitThreshold;
    
    if (shouldSkipNext || shouldSkipPrevious) {
      // Commit the skip with animation
      _lastSkipDirection = shouldSkipNext ? 1 : -1;
      _animateCommit(shouldSkipNext);
    } else {
      // Spring back to center
      _animateReturn();
    }
  }

  void _animateCommit(bool isNext) {
    // Animate content fully out of view (±120dp = 2x maxDragDistance) before skip fires.
    final target = isNext ? -2.0 : 2.0;
    _dragController
      ..duration = _kCommitAnimationDuration
      ..animateTo(target, curve: Curves.easeOut).then((_) {
        if (!mounted) return;
        // Trigger the actual skip after content slides out
        final handler = ref.read(audioHandlerProvider);
        if (isNext) {
          handler.skipToNext();
        } else {
          handler.skipToPrevious();
        }
        // Return to center for next drag (new content will slide in via AnimatedSwitcher)
        _animateReturn();
      });
  }

  void _animateReturn() {
    _dragController
      ..duration = _kReturnAnimationDuration
      ..animateTo(0.0, curve: Curves.elasticOut);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = ref.watch(miniPlayerDesktopProvider);
    final isDark = theme.brightness == Brightness.dark;

    // Empty state — no track loaded
    final item = ref.watch(mediaItemProvider).value;
    if (item == null) {
      return _pill(
        theme: theme,
        bgColor: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFF5F5F5),
        child: const _EmptyPillPlaceholder(),
      );
    }

    // Cover tint
    final rawAlbumId = item.extras?['albumId'];
    final albumId = rawAlbumId is int
        ? rawAlbumId
        : ref.watch(currentTrackProvider).value?.albumId;
    final coverColor =
        albumId == null ? null : ref.watch(coverColorProvider(albumId)).value;
    final baseBg = isDark ? const Color(0xFF2A2A2A) : const Color(0xFFF5F5F5);
    final bgColor = coverColor == null
        ? baseBg
        : (isDark
            ? Color.lerp(coverColor, baseBg, 0.55)!
            : Color.lerp(coverColor, baseBg, 0.78)!);

    void requestExpand() {
      if (!_debounce.canFire()) return;
      ref.read(shellExpandProvider.notifier).requestExpand();
    }

    // Pill is now static (no outer transform). The drag transform is applied
    // only to the inner content in _buildMobileLayout.
    final pillChild = RepaintBoundary(
      child: _pill(
        theme: theme,
        bgColor: bgColor,
        child: isDesktop
            ? _buildDesktopLayout(context, theme, ref)
            : _buildMobileLayout(context, theme, ref, item.id),
      ),
    );

    return GestureDetector(
      // Vertical drag for expand (mobile only)
      onVerticalDragStart: isDesktop ? null : (_) {},
      onVerticalDragUpdate: isDesktop
          ? null
          : (details) {
              if (details.primaryDelta != null && details.primaryDelta! < -8) {
                requestExpand();
              }
            },
      onVerticalDragEnd: isDesktop ? null : (_) {},
      onVerticalDragCancel: isDesktop ? null : () {},

      // Horizontal drag for track skip (mobile only)
      onHorizontalDragStart: isDesktop ? null : _handleDragStart,
      onHorizontalDragUpdate:
          isDesktop ? null : _handleDragUpdate,
      onHorizontalDragEnd: isDesktop ? null : _handleDragEnd,
      onHorizontalDragCancel: isDesktop ? null : _animateReturn,

      // Tap to expand (mobile only)
      onTap: isDesktop ? null : requestExpand,

      // Behavior to allow both drag directions
      behavior: HitTestBehavior.opaque,

      child: pillChild,
    );
  }

  // ─── PILL SHELL ──────────────────────────────────────────────────────────
  // The rounded bar itself. Shared by the playing state and the skeleton
  // state so the bar is ALWAYS visible, even with no track loaded.
  Widget _pill({
    required ThemeData theme,
    required Color bgColor,
    required Widget child,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        // Animated so the cover tint cross-fades when the track changes.
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOut,
          height: 68,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: LarkTokens.cardRadius,
            border: Border.all(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.14),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }

  // ─── DESKTOP LAYOUT ──────────────────────────────────────────────────────
  Widget _buildDesktopLayout(
      BuildContext context, ThemeData theme, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Cover art
        GestureDetector(
          onTap: () {
            // Open now playing — handled elsewhere
          },
          behavior: HitTestBehavior.opaque,
          child: _TrackInfoLeft(theme: theme, size: 36, borderRadius: 8),
        ),
        const SizedBox(width: 12),
        // Title + artist
        Expanded(
          child: Consumer(
            builder: (context, ref, child) {
              final track = ref.watch(mediaItemProvider).value;
              if (track == null) return const SizedBox.shrink();
              return _buildTrackInfoColumn(theme, track);
            },
          ),
        ),
        const Spacer(),
        // Controls: prev / play / next
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SkipButton(
              icon: Icons.skip_previous,
              onTap: () =>
                  ref.read(audioHandlerProvider).skipToPrevious(),
            ),
            const SizedBox(width: 6),
            Consumer(
              builder: (context, ref, child) {
                final playing =
                    ref.watch(playbackStateProvider).value?.playing ?? false;
                return _PlayPauseButton(
                  isPlaying: playing,
                  ref: ref,
                );
              },
            ),
            const SizedBox(width: 6),
            _SkipButton(
              icon: Icons.skip_next,
              onTap: () =>
                  ref.read(audioHandlerProvider).skipToNext(),
            ),
          ],
        ),
      ],
    );
  }

  // ─── MOBILE LAYOUT ───────────────────────────────────────────────────────
  Widget _buildMobileLayout(
      BuildContext context, ThemeData theme, WidgetRef ref, String itemId) {
    final isDark = theme.brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subTextColor = isDark ? Colors.white54 : Colors.black45;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Thin progress line (2dp) — matches skeleton position (FIXED, not dragged)
          const _MobileProgressLine(),
          const SizedBox(height: 2),
          // Content area: moving content (cover + title/artist) clipped to pill,
          // with fixed controls (play/next) at the right edge.
          _MobileContentArea(
            theme: theme,
            textColor: textColor,
            subTextColor: subTextColor,
            ref: ref,
            itemId: itemId,
            dragController: _dragController,
            maxDragDistance: _kMaxDragDistance,
            lastSkipDirection: _lastSkipDirection,
            onSkipDirectionChanged: (dir) => _lastSkipDirection = dir,
          ),
        ],
      ),
    );
  }

  Widget _buildTrackInfoColumn(ThemeData theme, MediaItem track) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _MarqueeText(
          text: track.title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.9),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          track.artist?.isNotEmpty == true
              ? track.artist!
              : 'Unknown Artist',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

// ─── MOBILE CONTENT (cover + title/artist only, for AnimatedSwitcher) ─────
/// Contains only the cover, title, and artist. Controls (play/next) are
/// rendered separately in _MobileContentArea and stay fixed during drag.
class _MobileContent extends ConsumerWidget {
  final ThemeData theme;
  final Color textColor;
  final Color subTextColor;
  final WidgetRef ref;

  const _MobileContent({
    super.key,
    required this.theme,
    required this.textColor,
    required this.subTextColor,
    required this.ref,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Cover art
        _TrackInfoLeft(
          theme: theme,
          textColor: textColor,
          subTextColor: subTextColor,
          size: 40,
          borderRadius: 8,
        ),
        const SizedBox(width: 10),
        // Title + artist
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
    );
  }
}

// ─── MOBILE CONTENT AREA (clipped moving content + fixed controls) ────────
/// Wraps the moving content (cover + title/artist) in a ClipRRect with a
/// drag-driven transform, and overlays fixed controls (play/next) at the right.
class _MobileContentArea extends ConsumerWidget {
  final ThemeData theme;
  final Color textColor;
  final Color subTextColor;
  final WidgetRef ref;
  final String itemId;
  final AnimationController dragController;
  final double maxDragDistance;
  final int lastSkipDirection;
  final ValueChanged<int> onSkipDirectionChanged;

  const _MobileContentArea({
    required this.theme,
    required this.textColor,
    required this.subTextColor,
    required this.ref,
    required this.itemId,
    required this.dragController,
    required this.maxDragDistance,
    required this.lastSkipDirection,
    required this.onSkipDirectionChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = theme.brightness == Brightness.dark;
    final controlsColor = isDark ? Colors.white : Colors.black87;

    return AnimatedBuilder(
      animation: dragController,
      builder: (context, child) {
        // Allow up to ±2.5 for commit animation (slides content fully out)
        final dragValue = dragController.value.clamp(-2.5, 2.5);
        final dragOffset = dragValue * maxDragDistance;
        final dragProgress = dragValue.abs().clamp(0.0, 1.0);

        // Subtle fade and slight scale for the moving content only
        final opacity = 1.0 - dragProgress * 0.15;
        final scale = 1.0 - dragProgress * 0.03;

        return Stack(
          children: [
            // Moving content area (clipped to the pill's inner rectangle).
            // A rounded clip here would cut the left edge of the 40dp cover,
            // because the pill already provides the only rounded corners.
            ClipRect(
              child: Transform.translate(
                offset: Offset(dragOffset, 0),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.centerLeft,
                  child: Opacity(
                    opacity: opacity,
                    // Reserve room for the fixed controls (prev/play/next) so
                    // the title never slides underneath them.
                    child: Padding(
                      padding: const EdgeInsets.only(right: 128),
                      child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        // Determine slide direction based on last skip
                        Offset beginOffset;
                        if (lastSkipDirection > 0) {
                          // Swiped left (next) - new content slides in from right
                          beginOffset = const Offset(0.3, 0);
                        } else if (lastSkipDirection < 0) {
                          // Swiped right (previous) - new content slides in from left
                          beginOffset = const Offset(-0.3, 0);
                        } else {
                          // Unknown direction (auto-next) - slide from left
                          beginOffset = const Offset(-0.15, 0);
                        }
                        final slideAnimation = Tween<Offset>(
                          begin: beginOffset,
                          end: Offset.zero,
                        ).animate(CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                        ));
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: slideAnimation,
                            child: child,
                          ),
                        );
                      },
                      child: _MobileContent(
                        key: ValueKey(itemId),
                        theme: theme,
                        textColor: textColor,
                        subTextColor: subTextColor,
                        ref: ref,
                      ),
                    ),
                    ),
                  ),
                ),
              ),
            ),
            // Fixed controls (play/next) at right edge — never moves
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: _MobileControls(
                theme: theme,
                color: controlsColor,
                ref: ref,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Fixed controls row (play/pause + next) for mobile mini player.
class _MobileControls extends ConsumerWidget {
  final ThemeData theme;
  final Color color;
  final WidgetRef ref;

  const _MobileControls({
    required this.theme,
    required this.color,
    required this.ref,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Consumer(
      builder: (context, ref, child) {
        final state = ref.watch(playbackStateProvider).value;
        final item = ref.watch(mediaItemProvider).value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SkipButton(
              icon: Icons.skip_previous,
              onTap: item != null
                  ? () => ref.read(audioHandlerProvider).skipToPrevious()
                  : null,
            ),
            const SizedBox(width: 6),
            _PlayPauseButton(
              isPlaying: state?.playing ?? false,
              ref: ref,
            ),
            const SizedBox(width: 6),
            _SkipButton(
              icon: Icons.skip_next,
              onTap: item != null
                  ? () => ref.read(audioHandlerProvider).skipToNext()
                  : null,
            ),
            const SizedBox(width: 4), // Small padding from pill edge
          ],
        );
      },
    );
  }
}

// ─── MOBILE PROGRESS LINE ───────────────────────────────────────────────────
/// Thin 2dp progress line for the mobile mini player.
/// Watches positionTickerProvider (4 Hz) and playbackDurationProvider.
/// Hidden only when duration is null/zero; visible while paused.
class _MobileProgressLine extends ConsumerWidget {
  const _MobileProgressLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final duration = ref.watch(playbackDurationProvider).value;

    // Hide only when duration is null or zero.
    if (duration == null || duration.inMilliseconds <= 0) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final progress = (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final accent = theme.colorScheme.primary;
    final trackColor = theme.colorScheme.onSurface.withValues(alpha: 0.14);

    return Padding(
      padding: const EdgeInsets.only(left: 50, right: 4),
      child: SizedBox(
        height: 2,
        child: Stack(
          key: const ValueKey('mini-progress'),
          children: [
            // Track (background)
            Container(
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
            // Played portion
            FractionallySizedBox(
              widthFactor: progress,
              child: Container(
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty pill state: static "Tap to play" placeholder with no shimmer
/// animation. Tapping it plays the most recent track so new users hear
/// something immediately instead of staring at a blank bar.
class _EmptyPillPlaceholder extends ConsumerWidget {
  const _EmptyPillPlaceholder();

  /// Plays from the most recent song and keeps going: queues the whole
  /// library (not just one item) so playback never stops after one track.
  Future<void> _playRecent(WidgetRef ref) async {
    final recent = ref.read(recentTracksProvider).value ?? const [];
    final all = ref.read(sortedTracksProvider).value ?? const [];
    // Prefer the full sorted library; start on the last-played song so the
    // button still feels like "continue where I left off".
    final queue = all.length > recent.length ? all : recent;
    if (queue.isEmpty) return;

    var startIndex = 0;
    if (recent.isNotEmpty && queue.length > recent.length) {
      final index = queue.indexWhere((t) => t.id == recent.first.id);
      if (index > 0) startIndex = index;
    }

    final handler = ref.read(audioHandlerProvider);
    final items = [for (final track in queue) mediaItemForTrack(track)];
    await handler.setQueueAndPlay(items, startIndex: startIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final recent = ref.watch(recentTracksProvider).value;
    final hasRecent = (recent?.isNotEmpty ?? false);

    return GestureDetector(
      onTap: hasRecent ? () => _playRecent(ref) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Music note icon.
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: cs.onSurface.withValues(
                  alpha: isDark ? 0.10 : 0.08,
                ),
                borderRadius: LarkTokens.thumbRadius,
              ),
              child: Icon(
                Icons.music_note,
                color: cs.onSurface.withValues(alpha: 0.75),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            // "Tap to play" label only — no secondary icons.
            Expanded(
              child: Text(
                'Tap to play',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Play button.
            IconButton(
              icon: Icon(
                Icons.play_arrow,
                color: cs.onSurface,
                size: 30,
              ),
              onPressed: hasRecent ? () => _playRecent(ref) : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── TRACK INFO LEFT ────────────────────────────────────────────────────────
class _TrackInfoLeft extends ConsumerWidget {
  final ThemeData theme;
  final Color? textColor;
  final Color? subTextColor;
  final double size;
  final double borderRadius;

  const _TrackInfoLeft({
    required this.theme,
    this.textColor,
    this.subTextColor,
    this.size = 36,
    this.borderRadius = 8,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(mediaItemProvider).value;
    if (item == null) {
      return AlbumArt(
        albumId: null,
        size: size,
        borderRadius: BorderRadius.circular(borderRadius),
      );
    }

    // Resolve artwork the same way as PlayerShell (lines 1031-1036):
    // read albumId and artUrl from extras, fall back to artUri.
    final rawAlbumId = item.extras?['albumId'];
    final albumId = rawAlbumId is int ? rawAlbumId : null;
    final rawArtUrl = item.extras?['artUrl'];
    final artUrl = (rawArtUrl is String && rawArtUrl.isNotEmpty)
        ? rawArtUrl
        : item.artUri?.toString();
    final rawArtFallback = item.extras?['artFallbackUrl'];
    final artFallbackUrl =
        (rawArtFallback is String && rawArtFallback.isNotEmpty)
        ? rawArtFallback
        : null;

    return AlbumArt(
      albumId: albumId,
      imageUrl: artUrl,
      imageFallbackUrl: artFallbackUrl,
      size: size,
      borderRadius: BorderRadius.circular(borderRadius),
    );
  }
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
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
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
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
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