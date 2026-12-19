// Mini player — bottom bar, always visible
// Ported from spotilark-app v1 — ADD DON'T DELETE
//
// Desktop: left (cover+title+like), center (transport above waveform + times),
// right (now-playing toggle)
// Mobile: progress bar + cover + title/artist + play/next, swipe up → now playing
//
// Uses v2's playback providers: mediaItemProvider, playbackStateProvider,
// positionTickerProvider, playbackDurationProvider, playModeProvider,
// audioHandlerProvider. The pill is tinted with the cover's dominant color
// via coverColorProvider.

import 'dart:async';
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
import '../../../library/data/online_favorites.dart';
import '../../../connect/data/connect_providers.dart';
import '../../../connect/domain/live_room_guest_controller.dart';
import '../../../live/live_providers.dart';
import '../../../../core/theme/lark_tokens.dart';
import 'add_to_playlist.dart';
import 'now_playing_landscape.dart' show ThinWaveformSeekBar;
import 'track_waveform.dart';

/// Minimum pill width for the desktop waveform layout. Below it the pill keeps
/// the single-row cover/title/transport layout so narrow windows never overflow.
const double kMiniPlayerDesktopWaveformMinWidth = 700;

/// Pill body height for the single-row layouts.
const double kMiniPlayerPillHeight = 68;

/// Taller desktop pill that holds the transport row above the waveform.
const double kMiniPlayerDesktopStackedPillHeight = 96;

/// Vertical breathing room above and below the pill body inside [MiniPlayer].
const double kMiniPlayerPillVerticalPadding = 6;

/// Whether the desktop pill uses the stacked transport-above-waveform layout.
bool miniPlayerUsesStackedDesktopPill({
  required bool isDesktop,
  required double screenWidth,
}) => isDesktop && screenWidth - 32 >= kMiniPlayerDesktopWaveformMinWidth;

/// Body height of the pill (the widget itself adds vertical padding on top).
double miniPlayerPillHeight({
  required bool isDesktop,
  required double screenWidth,
}) =>
    miniPlayerUsesStackedDesktopPill(
      isDesktop: isDesktop,
      screenWidth: screenWidth,
    )
    ? kMiniPlayerDesktopStackedPillHeight
    : kMiniPlayerPillHeight;

/// Requests the player shell to expand from the minibar to the full player panel.
class ShellExpandNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void requestExpand() => state = true;

  void clear() => state = false;
}

final shellExpandProvider = NotifierProvider<ShellExpandNotifier, bool>(
  ShellExpandNotifier.new,
);

/// Whether the desktop right-side now-playing panel is open. Toggled from the
/// button on the desktop mini-player pill; the panel's own zoom button expands
/// the shell into the full-screen landscape player.
class DesktopNowPlayingPanelNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setOpen(bool open) => state = open;

  void toggle() => state = !state;

  void close() => state = false;
}

final desktopNowPlayingPanelProvider =
    NotifierProvider<DesktopNowPlayingPanelNotifier, bool>(
      DesktopNowPlayingPanelNotifier.new,
    );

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
  Timer? _scrollTimer;
  bool _scrollingForward = true;
  bool _needsScroll = false;
  double _textWidth = 0;
  double _containerWidth = 0;

  /// Low-frequency tick for the ticker scroll (12.5 fps instead of a 60 fps
  /// repeating AnimationController, which would keep the whole window
  /// repainting on every vsync for as long as the title overflows).
  static const _scrollTick = Duration(milliseconds: 80);
  static const _scrollDurationMs = 8000.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _animation = Tween<double>(
      begin: 0,
      end: 0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(_MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _stopScroll();
      _controller.stop();
      _needsScroll = false;
      _textWidth = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  void _startScroll() {
    if (_scrollTimer != null) return;
    final step = _scrollTick.inMilliseconds / _scrollDurationMs;
    _scrollTimer = Timer.periodic(_scrollTick, (_) {
      if (!mounted) return;
      var next = _controller.value + (_scrollingForward ? step : -step);
      if (next >= 1.0) {
        next = 1.0;
        _scrollingForward = false;
      } else if (next <= 0.0) {
        next = 0.0;
        _scrollingForward = true;
      }
      _controller.value = next;
    });
  }

  void _stopScroll() {
    _scrollTimer?.cancel();
    _scrollTimer = null;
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
        _controller.value = 0;
        _scrollingForward = true;
        _startScroll();
      } else {
        _stopScroll();
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _stopScroll();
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
  int _lastSkipDirection =
      0; // -1 = previous (swipe right), 1 = next (swipe left), 0 = unknown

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
  static const double _kMaxDragDistance =
      60.0; // Max horizontal drag offset (dp)
  static const double _kDragCommitThreshold =
      40.0; // Distance to commit skip (dp)
  static const double _kVelocityThreshold =
      300.0; // Velocity to commit skip (px/s)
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

    final shouldSkipNext =
        velocity < -_kVelocityThreshold ||
        dragDistance < -_kDragCommitThreshold;
    final shouldSkipPrevious =
        velocity > _kVelocityThreshold || dragDistance > _kDragCommitThreshold;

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
        wide: isDesktop,
        child: const _EmptyPillPlaceholder(),
      );
    }

    // Cover tint
    final rawAlbumId = item.extras?['albumId'];
    final albumId = rawAlbumId is int
        ? rawAlbumId
        : ref.watch(currentTrackProvider).value?.albumId;
    final coverColor = albumId == null
        ? null
        : ref.watch(coverColorProvider(albumId)).value;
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

    // The stacked transport + waveform layout needs the taller pill. The bar
    // spans screenWidth - 32 (16dp breathing margin each side), matching the
    // LayoutBuilder inside the pill.
    final tallPill = miniPlayerUsesStackedDesktopPill(
      isDesktop: isDesktop,
      screenWidth: MediaQuery.sizeOf(context).width,
    );

    // Pill is now static (no outer transform). The drag transform is applied
    // only to the inner content in _buildMobileLayout.
    final pillChild = RepaintBoundary(
      child: _pill(
        theme: theme,
        bgColor: bgColor,
        wide: isDesktop,
        height: tallPill
            ? kMiniPlayerDesktopStackedPillHeight
            : kMiniPlayerPillHeight,
        child: isDesktop
            ? _buildDesktopLayout(context, theme, ref, item)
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
      onHorizontalDragUpdate: isDesktop ? null : _handleDragUpdate,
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
    bool wide = false,
    double height = kMiniPlayerPillHeight,
  }) {
    // Desktop pill spans side-to-side (with a 16dp breathing margin from the
    // window edges) while the phone pill keeps its centered 720dp cap.
    // Margin lives on the outer Padding so the keyed animated container is
    // the actual rounded bar for layout assertions.
    // Height snaps between the single-row and stacked layouts; animating it
    // would overflow the transport + waveform column mid-transition. The
    // AnimatedContainer still animates the cover-tint colour.
    final bar = SizedBox(
      height: height,
      child: AnimatedContainer(
        key: const ValueKey('mini-pill'),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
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
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: kMiniPlayerPillVerticalPadding,
      ),
      child: Center(
        child: wide
            ? bar
            : ConstrainedBox(
                // 720dp cap including the 16dp margins on each side.
                constraints: const BoxConstraints(maxWidth: 688),
                child: bar,
              ),
      ),
    );
  }

  // ─── DESKTOP LAYOUT ──────────────────────────────────────────────────────
  Widget _buildDesktopLayout(
    BuildContext context,
    ThemeData theme,
    WidgetRef ref,
    MediaItem item,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // The waveform/times need real horizontal room; below that the pill
        // keeps cover/title/transport so narrow desktop windows never overflow.
        final showWaveform = width >= kMiniPlayerDesktopWaveformMinWidth;
        final ultraNarrow = width < 420;

        if (ultraNarrow) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                _TrackInfoLeft(theme: theme, size: 34, borderRadius: 8),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _DesktopPillControls(theme: theme, item: item),
                  ),
                ),
              ],
            ),
          );
        }

        if (!showWaveform) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _TrackInfoLeft(theme: theme, size: 38, borderRadius: 8),
                const SizedBox(width: 10),
                Expanded(child: _buildTrackInfoColumn(theme, item)),
                const SizedBox(width: 10),
                _DesktopPillControls(theme: theme, item: item),
              ],
            ),
          );
        }

        // Waveform view: transport sits centred directly above the waveform
        // (spotilark-app's desktop bar pattern). Both wings are equal Expanded
        // so the centre column stays anchored to the pill centre: track info +
        // heart fill the left wing, add-to-playlist + the now-playing toggle
        // sit at the far right.
        const horizontalPad = 12.0;
        const wingGap = 14.0;
        final innerWidth = width - horizontalPad * 2;
        final waveWidth = (innerWidth * 0.28).clamp(200.0, 340.0);
        // The inline time labels flank the wave; reserve both gutters in the
        // centre column so the waveform itself stays at [waveWidth] and
        // centred in the pill.
        final centreWidth =
            waveWidth +
            (ThinWaveformSeekBar.inlineLabelWidth +
                    ThinWaveformSeekBar.inlineLabelGap) *
                2;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: horizontalPad),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    _TrackInfoLeft(theme: theme, size: 60, borderRadius: 10),
                    const SizedBox(width: 10),
                    Expanded(child: _buildTrackInfoColumn(theme, item)),
                    const SizedBox(width: 6),
                    _DesktopPillFavorite(
                      key: const ValueKey('desktop-pill-favorite'),
                      theme: theme,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: wingGap),
              SizedBox(
                width: centreWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _DesktopPillControls(
                      theme: theme,
                      item: item,
                      showFavorite: false,
                      showPanelToggle: false,
                      showAddToPlaylist: false,
                    ),
                    const SizedBox(height: 2),
                    _DesktopPillWaveform(item: item),
                  ],
                ),
              ),
              const SizedBox(width: wingGap),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _DesktopPillAddButton(theme: theme, item: item),
                      const SizedBox(width: 2),
                      _DesktopPillPanelToggle(theme: theme),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ─── MOBILE LAYOUT ───────────────────────────────────────────────────────
  Widget _buildMobileLayout(
    BuildContext context,
    ThemeData theme,
    WidgetRef ref,
    String itemId,
  ) {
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
          track.artist?.isNotEmpty == true ? track.artist! : 'Unknown Artist',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
          ),
        ),
        const _LiveBadge(),
      ],
    );
  }
}

// ─── DESKTOP PILL TRANSPORT ─────────────────────────────────────────────────
/// Waveform + position/duration labels moved from the right-side panel into
/// the bottom pill. Watches the 4 Hz position ticker itself so the pill shell
/// and track title do not rebuild on every tick.
class _DesktopPillWaveform extends ConsumerWidget {
  const _DesktopPillWaveform({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final live = ref.watch(playbackDurationProvider).value;
    final duration = live != null && live > Duration.zero
        ? live
        : (item.duration ?? Duration.zero);
    final samples = ref.watch(trackWaveformProvider(item.id));

    return ThinWaveformSeekBar(
      key: const ValueKey('desktop-pill-waveform'),
      position: position,
      duration: duration,
      samples: samples,
      height: 22,
      inlineLabels: true,
      onSeek: (target) => ref.read(audioHandlerProvider).seek(target),
    );
  }
}

/// Favorite heart for the desktop pill. Lives left of the centred waveform
/// when it is visible, and inside the right-side controls otherwise.
class _DesktopPillFavorite extends ConsumerWidget {
  const _DesktopPillFavorite({super.key, required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = theme.colorScheme;
    final item = ref.watch(mediaItemProvider).value;
    final track = ref.watch(currentTrackProvider).value;
    final onlineTrack = item == null ? null : onlineTrackFromMediaItem(item);
    final onlineFavorites = onlineTrack == null
        ? const <OnlineFavorite>[]
        : ref.watch(onlineFavoritesProvider);
    final onlineFavorite =
        onlineTrack != null &&
        containsOnlineFavorite(onlineFavorites, onlineTrack.videoId);
    final isFavorite = track?.isFavorite ?? onlineFavorite;
    final controlColor = cs.onSurface.withValues(alpha: 0.72);
    return _DesktopPillIconButton(
      icon: isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      tooltip: isFavorite ? 'Unlike' : 'Like',
      color: isFavorite ? cs.primary : controlColor,
      onTap: track == null && onlineTrack == null
          ? null
          : () {
              if (track != null) {
                ref
                    .read(libraryRepositoryProvider)
                    .setTrackFavorite(track.id, favorite: !track.isFavorite);
                return;
              }
              ref
                  .read(onlineFavoritesProvider.notifier)
                  .setFavorite(onlineTrack!, favorite: !onlineFavorite);
            },
    );
  }
}

/// Transport (previous / ±10 s / play-pause / next), favorite, and the panel
/// toggle in the desktop pill.
class _DesktopPillControls extends ConsumerWidget {
  const _DesktopPillControls({
    required this.theme,
    required this.item,
    this.showFavorite = true,
    this.showPanelToggle = true,
    this.showAddToPlaylist = true,
  });

  final ThemeData theme;
  final MediaItem item;

  /// False when the heart is rendered separately to the left of the wave.
  final bool showFavorite;

  /// False when the centre column only carries the transport controls; the
  /// toggle then renders in the right wing.
  final bool showPanelToggle;

  /// False when the add-to-playlist button is rendered in the right wing.
  final bool showAddToPlaylist;

  Duration _readPosition(WidgetRef ref) {
    try {
      final tick = ref.read(positionTickerProvider).value;
      if (tick != null) return tick;
    } catch (_) {
      // Ticker unavailable in a minimal harness — use the handler clock.
    }
    try {
      return ref.read(audioHandlerProvider).position;
    } catch (_) {
      return Duration.zero;
    }
  }

  void _seekRelative(WidgetRef ref, Duration delta) {
    final handler = ref.read(audioHandlerProvider);
    final live = ref.read(playbackDurationProvider).value;
    final duration = live != null && live > Duration.zero
        ? live
        : (item.duration ?? Duration.zero);
    var target = _readPosition(ref) + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    handler.seek(target);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = this.theme;
    final cs = theme.colorScheme;
    final playing = ref.watch(playbackStateProvider).value?.playing ?? false;
    final controlColor = cs.onSurface.withValues(alpha: 0.72);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DesktopPillIconButton(
          key: const ValueKey('desktop-pill-back10'),
          icon: Icons.replay_10_rounded,
          tooltip: 'Back 10 seconds',
          color: controlColor,
          onTap: () => _seekRelative(ref, const Duration(seconds: -10)),
        ),
        _DesktopPillIconButton(
          key: const ValueKey('desktop-pill-prev'),
          icon: Icons.skip_previous_rounded,
          tooltip: 'Previous',
          color: controlColor,
          onTap: () => ref.read(audioHandlerProvider).skipToPrevious(),
        ),
        _PlayPauseButton(
          key: const ValueKey('desktop-pill-play'),
          isPlaying: playing,
          ref: ref,
        ),
        _DesktopPillIconButton(
          key: const ValueKey('desktop-pill-next'),
          icon: Icons.skip_next_rounded,
          tooltip: 'Next',
          color: controlColor,
          onTap: () => ref.read(audioHandlerProvider).skipToNext(),
        ),
        _DesktopPillIconButton(
          key: const ValueKey('desktop-pill-forward10'),
          icon: Icons.forward_10_rounded,
          tooltip: 'Forward 10 seconds',
          color: controlColor,
          onTap: () => _seekRelative(ref, const Duration(seconds: 10)),
        ),
        if (showFavorite)
          _DesktopPillFavorite(
            key: const ValueKey('desktop-pill-favorite'),
            theme: theme,
          ),
        if (showAddToPlaylist) _DesktopPillAddButton(theme: theme, item: item),
        // Desktop now-playing panel toggle. The panel is a right-side dock
        // (not permanent); its own button zooms to the full-screen player.
        if (showPanelToggle) _DesktopPillPanelToggle(theme: theme),
      ],
    );
  }
}

/// Adds the current song to a playlist. Lives at the right end of the desktop
/// pill beside the now-playing toggle (and inside the transport row on the
/// narrower single-row desktop layouts).
class _DesktopPillAddButton extends ConsumerWidget {
  const _DesktopPillAddButton({required this.theme, required this.item});

  final ThemeData theme;
  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _DesktopPillIconButton(
      key: const ValueKey('desktop-pill-add-playlist'),
      icon: Icons.add_rounded,
      tooltip: 'Add to playlist',
      color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
      onTap: () => showAddCurrentToPlaylist(context, ref, item: item),
    );
  }
}

/// Toggles the desktop right-side now-playing dock. Lives at the right end of
/// the pill's waveform view and inside the controls row on narrow layouts.
class _DesktopPillPanelToggle extends ConsumerWidget {
  const _DesktopPillPanelToggle({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = theme.colorScheme;
    final open = ref.watch(desktopNowPlayingPanelProvider);
    return IconButton(
      key: const ValueKey('desktop-now-playing-toggle'),
      tooltip: open ? 'Hide now playing panel' : 'Show now playing panel',
      iconSize: 26,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      color: cs.onSurface.withValues(alpha: 0.7),
      onPressed: () =>
          ref.read(desktopNowPlayingPanelProvider.notifier).toggle(),
      icon: Icon(
        open
            ? Icons.keyboard_arrow_down_rounded
            : Icons.keyboard_arrow_up_rounded,
      ),
    );
  }
}

class _DesktopPillIconButton extends StatelessWidget {
  const _DesktopPillIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 24),
      color: color,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      onPressed: onTap,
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
              const _LiveBadge(),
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
                          final slideAnimation =
                              Tween<Offset>(
                                begin: beginOffset,
                                end: Offset.zero,
                              ).animate(
                                CurvedAnimation(
                                  parent: animation,
                                  curve: Curves.easeOutCubic,
                                ),
                              );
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
            _PlayPauseButton(isPlaying: state?.playing ?? false, ref: ref),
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
    final progress = (position.inMilliseconds / duration.inMilliseconds).clamp(
      0.0,
      1.0,
    );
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
                color: cs.onSurface.withValues(alpha: isDark ? 0.10 : 0.08),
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
              icon: Icon(Icons.play_arrow, color: cs.onSurface, size: 30),
              onPressed: hasRecent ? () => _playRecent(ref) : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── LIVE BADGE ───────────────────────────────────────────────────────────────
/// Small "Live" badge shown on the mini pill while hosting or in a room.
/// Uses the theme's accent color — never a literal hex.
class _LiveBadge extends ConsumerWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hostState = ref.watch(connectHostProvider);
    final guestState = ref.watch(liveRoomGuestProvider);

    final isLive =
        (hostState.liveRoom != null && hostState.liveRoom!.isOpen) ||
            guestState.status == LiveRoomStatus.joined;

    if (!isLive) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: cs.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: Colors.red,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          const Text(
            'Live',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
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

  const _PlayPauseButton({
    super.key,
    required this.isPlaying,
    required this.ref,
  });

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
    _barHeights = waveformForTrack(widget.trackId, count: widget.barCount);
  }

  @override
  void didUpdateWidget(covariant _MiniWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackId != widget.trackId ||
        oldWidget.barCount != widget.barCount) {
      _barHeights = waveformForTrack(widget.trackId, count: widget.barCount);
    }
  }

  double get _currentProgress {
    if (widget.duration.inMilliseconds <= 0) return 0.0;
    return (widget.currentTime.inMilliseconds / widget.duration.inMilliseconds)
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
            final fraction = (details.localPosition.dx / width).clamp(0.0, 1.0);
            _seekTo(fraction);
          },
          onHorizontalDragUpdate: (details) {
            final fraction = (details.localPosition.dx / width).clamp(0.0, 1.0);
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
                inactiveColor: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.18),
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
      canvas.drawRect(Rect.fromLTWH(playedX - 1, 0, 2, size.height), paint);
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
  bool shouldRepaint(covariant _ShimmerPainter old) => old.progress != progress;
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
        ..shader =
            LinearGradient(
              colors: [
                highlight.withValues(alpha: 0.0),
                highlight,
                highlight.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.5, 1.0],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ).createShader(
              Rect.fromLTWH(sweepLeft, 0, sweepRight - sweepLeft, size.height),
            );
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
