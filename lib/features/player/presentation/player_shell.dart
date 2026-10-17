import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../playback/data/playback_providers.dart';
import 'widgets/full_controls.dart';
import 'widgets/inline_lyric.dart';
import 'widgets/lyrics_page.dart';
import 'widgets/mini_controls.dart';
import 'widgets/player_seek_bar.dart';
import 'widgets/queue_panel.dart';

/// The player shell: minibar ⇄ full player as ONE widget tree driven by a
/// single AnimationController (t: 0 = minibar, 1 = full player) — the Flutter
/// mapping prescribed by Screen-Spec §4/§5 for Lark's MotionLayout player.
///
/// Lives in `MaterialApp.builder`, above the router: the minibar is app-wide
/// and the expanded player covers every route (Lark hosts the player fragment
/// in the activity, not inside a tab).
///
/// Motion values are the decoded scene's (Screen-Spec §5.1):
///   expand 600 ms Cubic(0.56, 1.25, 0.6, 1) — y>1 = the overshoot spring
///   queue  400 ms Cubic(0.2, 0, 0.4, 1)
///   cover play/pause scale 0.90↔1.00, 300 ms (in _MorphLayer)
///   button press scale 0.80, 150 ms (PressScale)
///
/// Rebuild discipline (PLAN §2.4): this widget watches media/playback/mode
/// providers only in its `build()`. The position ticker is consumed by two
/// leaf widgets at the bottom of this file, so nothing here ticks at 4 Hz.
class PlayerShell extends ConsumerStatefulWidget {
  const PlayerShell({super.key, required this.child});

  /// The router's content, shown under the minibar and (while expanded)
  /// behind the player.
  final Widget child;

  /// Lark minibar content-row height (dp), excluding the bottom safe inset.
  static const double miniBarHeight = 64;

  @override
  ConsumerState<PlayerShell> createState() => _PlayerShellState();
}

class _PlayerShellState extends ConsumerState<PlayerShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// The morph controller. 0 = minibar, 1 = full player.
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600), // `show` transition
    reverseDuration: const Duration(milliseconds: 600),
  );

  /// Queue panel slide (0 = closed, 1 = open). `show_playing_list`.
  late final AnimationController _queue = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    reverseDuration: const Duration(milliseconds: 400),
  );

  /// Lyrics page slide (0 = closed, 1 = open). `show_lyrics` — same motion
  /// values as the queue (M5).
  late final AnimationController _lyrics = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    reverseDuration: const Duration(milliseconds: 400),
  );

  /// Lark's expand curve — the overshoot spring (y peak 1.25).
  static const _expandCurve = Cubic(0.56, 1.25, 0.6, 1);

  /// Panel curve — flat ease-in shared by every detail→page transition.
  static const _panelCurve = Cubic(0.2, 0, 0.4, 1);

  bool get _expanded => _t.value > 0.5;
  bool get _queueOpen => _queue.value > 0.5;
  bool get _lyricsOpen => _lyrics.value > 0.5;

  @override
  void initState() {
    super.initState();
    // Back is intercepted at the BINDING level: this shell lives above the
    // Navigator (MaterialApp.builder), outside every route — and PopScope
    // registers via ModalRoute.of(context), which is null up here, making a
    // shell-level PopScope a silent no-op (device-proven, session 11).
    // didPopRoute runs in observer REGISTRATION order: WidgetsApp's router
    // dispatch registers first (nested routes get first chance to close),
    // then this shell (queue → collapse), and only when EVERY observer
    // returns false does the framework exit via SystemNavigator.pop.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t.dispose();
    _queue.dispose();
    _lyrics.dispose();
    super.dispose();
  }

  /// System back — Lark's `onBackPressed` chain: close the topmost page
  /// (lyrics, then queue), then collapse to the minibar; returning false
  /// hands the press onward (route pop under the player, or app exit when
  /// nothing else wants it).
  @override
  Future<bool> didPopRoute() async {
    if (_lyricsOpen) {
      _lyrics.reverse();
      return true;
    }
    if (_queueOpen) {
      _queue.reverse();
      return true;
    }
    if (_expanded) {
      _setExpanded(false);
      return true;
    }
    return false;
  }

  // ── gestures ─────────────────────────────────────────────────────────────

  /// One mapping serves both directions: dragging UP on the minibar and
  /// dragging DOWN on the full player both move t by −dy / screenHeight.
  /// The controller notifies its listeners (the AnimatedBuilder), so no
  /// setState is needed here.
  void _onDragUpdate(DragUpdateDetails d) {
    final height = MediaQuery.sizeOf(context).height;
    _t.value = (_t.value - (d.primaryDelta ?? 0) / height).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond.dy;
    // Lark's start threshold is 10 dp (already implied by following the
    // finger); release snaps by midpoint + fling velocity.
    _setExpanded(v < -300 || (_t.value > 0.5 && v < 300));
  }

  void _setExpanded(bool expand) {
    if (!expand) {
      _queue.reverse();
      _lyrics.reverse();
    }
    _t.animateTo(
      expand ? 1.0 : 0.0,
      // Overshoot on the way up (spring feel); a plain ease on the way down —
      // an undershooting collapse reads as a glitch, not as a spring.
      // (animateTo takes a single curve; it maps progress current→target, so
      // it serves both directions.)
      curve: expand ? _expandCurve : Curves.easeInOutCubic,
    );
  }

  /// Panels are mutually exclusive (Lark's detail state hosts ONE page):
  /// opening one closes the other first.
  void _toggleQueue() {
    if (_queueOpen) {
      _queue.reverse();
    } else {
      _lyrics.reverse();
      _queue.forward();
    }
  }

  void _openLyrics() {
    if (_lyricsOpen) return;
    _queue.reverse();
    _lyrics.forward();
  }

  Future<void> _togglePlayPause() async {
    final handler = ref.read(audioHandlerProvider);
    if (ref.read(isPlayingProvider)) {
      await handler.pause();
    } else {
      await handler.play();
    }
  }

  // ── geometry (the morph) ─────────────────────────────────────────────────

  Rect _coverRect(Size screen, double t, double bottomInset) {
    const inset = 16.0;
    // Mini: 48dp cover centred in the 64dp content row above the safe inset.
    final mini = Rect.fromLTWH(
      inset,
      screen.height - bottomInset - PlayerShell.miniBarHeight + 8,
      48,
      48,
    );
    // Full: big square, centred, upper third. Rect.lerp extrapolates for
    // t > 1 — that IS the overshoot bounce of the spring curve.
    final side = (screen.width - 96).clamp(0.0, 320.0);
    final full = Rect.fromLTWH(
      (screen.width - side) / 2,
      screen.height * 0.16,
      side,
      side,
    );
    return Rect.lerp(mini, full, t)!;
  }

  // ── build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mq = MediaQuery.of(context);
    // All provider watches live HERE, in build() — never inside the
    // AnimatedBuilder closure (documented Riverpod pattern; the closure runs
    // during the child's build pass, not this widget's).
    final mediaItem = ref.watch(mediaItemProvider).value;
    final isPlaying = ref.watch(isPlayingProvider);
    final playMode = ref.watch(playModeProvider);
    final bottomInset = mq.viewPadding.bottom;

    return AnimatedBuilder(
      animation: Listenable.merge([_t, _queue, _lyrics]),
      builder: (context, _) {
        final t = _t.value;
        final screen = mq.size;
        final item = mediaItem;

        // Back is NOT handled here: PopScope registers with
        // ModalRoute.of(context), which is null above the Navigator — a
        // shell-level PopScope is a silent no-op (proven on device, session
        // 11). See didPopRoute in this State instead. The Material below is
        // required for the same reason: the queue's ListTiles need a Material
        // ancestor and no route provides one this far up the tree.
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── app content ──────────────────────────────────────────────
              // Bottom inset is STATIC while a track exists (an animated
              // MediaQuery would rebuild the router subtree every frame for
              // no visible gain — the player covers it when expanded).
              IgnorePointer(
                ignoring: t > 0.05,
                child: item != null
                    ? MediaQuery(
                        data: mq.copyWith(
                          padding: mq.padding.copyWith(
                            bottom: mq.viewPadding.bottom +
                                PlayerShell.miniBarHeight,
                          ),
                        ),
                        child: widget.child,
                      )
                    : widget.child,
              ),

              if (item != null) ...[
                // ── full-player background (decorative, never takes input) ─
                IgnorePointer(
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: ColoredBox(color: theme.colorScheme.surface),
                  ),
                ),

                // ── minibar strip: background + right-side button cluster ──
                // Inert once expanded so its (invisible) buttons can't be
                // ghost-tapped under the full player.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: PlayerShell.miniBarHeight + bottomInset,
                  child: IgnorePointer(
                    ignoring: t >= 0.5,
                    child: Opacity(
                      opacity: (1 - 2 * t).clamp(0.0, 1.0),
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        // Tap empty strip area → expand (Lark top_click_mask).
                        // Taps on the child buttons are claimed by them first.
                        onTap: () => _setExpanded(true),
                        onVerticalDragUpdate: _onDragUpdate,
                        onVerticalDragEnd: _onDragEnd,
                        child: Container(
                          padding: EdgeInsets.only(bottom: bottomInset),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainer,
                            border: Border(
                              top: BorderSide(
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.08),
                              ),
                            ),
                          ),
                          child: const Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: _MiniBarButtons(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── the shared morph elements (cover/title/artist) ─────────
                // ONE set of widgets lerped between mini and full rects —
                // painted above the strip background, transparent to input.
                IgnorePointer(
                  child: _MorphLayer(
                    screen: screen,
                    t: t,
                    bottomInset: bottomInset,
                    item: item,
                    coverRect: _coverRect(screen, t, bottomInset),
                  ),
                ),

                // ── full-player controls (late chrome, fades in 0.35→0.75) ─
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset + 48,
                  child: IgnorePointer(
                    ignoring: t < 0.5,
                    child: Opacity(
                      opacity: ((t - 0.35) / 0.4).clamp(0.0, 1.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 32),
                            child: const _SeekBarBlock(),
                          ),
                          const SizedBox(height: 24),
                          FullControls(
                            isPlaying: isPlaying,
                            playModeIcon: _modeIcon(playMode),
                            onPlayPause: _togglePlayPause,
                            onNext: () =>
                                ref.read(audioHandlerProvider).skipToNext(),
                            onPrevious: () =>
                                ref.read(audioHandlerProvider).skipToPrevious(),
                            onOpenQueue: _toggleQueue,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // ── lyrics tab (Lark `lyrics_tab_container`: iv_lyrics + ──
                // tv_lyrics_tab — a draggable/tappable handle at the player
                // bottom that slides the lyrics page up).
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset + 10,
                  child: IgnorePointer(
                    ignoring: t < 0.5,
                    child: Opacity(
                      opacity: ((t - 0.5) / 0.3).clamp(0.0, 1.0),
                      child: Center(
                        child: GestureDetector(
                          key: const ValueKey('lyrics-tab'),
                          onTap: _openLyrics,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lyrics,
                                  size: 18,
                                  color: theme.colorScheme.onSurface
                                      .withValues(alpha: 0.6),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Lyrics',
                                  style: theme.textTheme.labelMedium
                                      ?.copyWith(
                                    color: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── drag surface for collapse (over the whole screen) ──────
                // Above the content and strip but below the handle/queue; a
                // tap on the cover does nothing (decompile: no listener).
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: t < 0.02,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragUpdate: _onDragUpdate,
                      onVerticalDragEnd: _onDragEnd,
                    ),
                  ),
                ),

                // ── drag-down handle (Lark `iv_back`, src = drag_down) ─────
                Positioned(
                  top: mq.viewPadding.top,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    ignoring: t < 0.5,
                    child: Opacity(
                      opacity: ((t - 0.5) / 0.3).clamp(0.0, 1.0),
                      child: Center(
                        child: GestureDetector(
                          onTap: () => _setExpanded(false),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Icon(
                              // Placeholder glyph; Lark ships a literal
                              // `drag_down` drawable (§4b: no literal assets).
                              Icons.keyboard_arrow_down,
                              size: 32,
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── queue panel (slides over the lower player face) ────────
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  // Stops just below the artist line so cover+title stay
                  // visible, per the show_playing_list constraint set.
                  height: screen.height * 0.40,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(
                      parent: _queue,
                      curve: _panelCurve,
                    )),
                    child: QueuePanel(
                      currentId: item.id,
                      onSelect: (index) => ref
                          .read(audioHandlerProvider)
                          .skipToQueueItem(index),
                      onDismiss: () => _queue.reverse(),
                    ),
                  ),
                ),

                // ── lyrics page (same slide, `show_lyrics`; taller so the ──
                // list has reading room — cover+title stay visible above).
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: screen.height * 0.55,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(
                      parent: _lyrics,
                      curve: _panelCurve,
                    )),
                    child: LyricsPage(
                      itemId: item.id,
                      onDismiss: () => _lyrics.reverse(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

IconData _modeIcon(PlayMode mode) => switch (mode) {
      PlayMode.shuffle => Icons.shuffle,
      PlayMode.all => Icons.repeat,
      PlayMode.single => Icons.repeat_one,
    };

/// Mini-bar button cluster: the second and last consumer of the position
/// ticker (its progress ring). Kept a leaf so the 4 Hz tick never reaches
/// the shell (PLAN §2.4).
class _MiniBarButtons extends ConsumerWidget {
  const _MiniBarButtons();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playing = ref.watch(isPlayingProvider);
    final mode = ref.watch(playModeProvider);
    final item = ref.watch(mediaItemProvider).value;
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final duration = item?.duration ?? Duration.zero;
    final progress = duration > Duration.zero
        ? position.inMicroseconds / duration.inMicroseconds
        : 0.0;

    return MiniControls(
      isPlaying: playing,
      playModeIcon: _modeIcon(mode),
      progress: progress,
      accent: theme.colorScheme.primary,
      onPlayPause: () {
        final handler = ref.read(audioHandlerProvider);
        if (playing) {
          handler.pause();
        } else {
          handler.play();
        }
      },
      onNext: () => ref.read(audioHandlerProvider).skipToNext(),
      onPrevious: () => ref.read(audioHandlerProvider).skipToPrevious(),
      onCycleMode: () => _cycleMode(context, ref),
    );
  }

  /// Lark shows a pill snackbar (radius 1000) anchored above the mini-mode
  /// button on every cycle: shuffle → all → single → shuffle.
  void _cycleMode(BuildContext context, WidgetRef ref) {
    final next = ref.read(playModeProvider.notifier).cycle();
    final barHeight = PlayerShell.miniBarHeight +
        MediaQuery.viewPaddingOf(context).bottom;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(next.label),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1200),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(1000),
          ),
          margin: EdgeInsets.fromLTRB(16, 0, 16, barHeight + 12),
        ),
      );
  }
}

/// The cover/title/artist morph — one instance, rects lerped by t.
///
/// Also owns the play/pause cover scale (0.90 ↔ 1.00, 300 ms, the scene's
/// `pause_anim`/`play_anim`), so it watches isPlaying itself.
class _MorphLayer extends ConsumerWidget {
  const _MorphLayer({
    required this.screen,
    required this.t,
    required this.bottomInset,
    required this.item,
    required this.coverRect,
  });

  final Size screen;
  final double t;
  final double bottomInset;
  final MediaItem item;
  final Rect coverRect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playing = ref.watch(isPlayingProvider);
    // Text follows the morph without extrapolating (only the cover bounces).
    final tc = t.clamp(0.0, 1.0);
    final barTop =
        screen.height - bottomInset - PlayerShell.miniBarHeight;

    final miniTextLeft = 76.0;
    final miniTextWidth = (screen.width - miniTextLeft - 176).clamp(0.0, 999.0);

    final titleRect = Rect.lerp(
      Rect.fromLTWH(miniTextLeft, barTop + 12, miniTextWidth, 22),
      Rect.fromLTWH(24, coverRect.bottom + 24, screen.width - 48, 26),
      tc,
    )!;
    final artistRect = Rect.lerp(
      Rect.fromLTWH(miniTextLeft, barTop + 34, miniTextWidth, 16),
      Rect.fromLTWH(24, coverRect.bottom + 54, screen.width - 48, 18),
      tc,
    )!;

    final side = coverRect.width;
    final radius = BorderRadius.circular(
      Tween<double>(begin: 8, end: 16).transform(tc),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Cover: position/size from the shell's lerp (may overshoot >1),
        // play/pause scale nested inside it.
        Positioned.fromRect(
          rect: coverRect,
          child: Center(
            child: AnimatedScale(
              scale: playing ? 1.0 : 0.90,
              duration: const Duration(milliseconds: 300),
              curve: const Cubic(0.2, 0, 0.4, 1),
              child: Container(
                width: side,
                height: side,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  // Placeholder art until album covers land in M4 (§4b:
                  // Lark's literal cover assets are not shipped).
                  color: theme.colorScheme.surfaceContainerHighest,
                ),
                child: Icon(
                  Icons.music_note,
                  size: side * 0.38,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
        ),

        // Title: single morphing text — alignment lerps (left → centre) via
        // Align so there is never an enum-index jump mid-flight.
        Positioned.fromRect(
          rect: titleRect,
          child: Align(
            alignment: Alignment.lerp(
                  Alignment.centerLeft,
                  Alignment.center,
                  tc,
                ) ??
                Alignment.center,
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: Tween<double>(begin: 14, end: 20).transform(tc),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),

        // Artist.
        Positioned.fromRect(
          rect: artistRect,
          child: Align(
            alignment: Alignment.lerp(
                  Alignment.centerLeft,
                  Alignment.center,
                  tc,
                ) ??
                Alignment.center,
            child: Text(
              item.artist ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: Tween<double>(begin: 12, end: 14).transform(tc),
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),

        // M5 — the inline synced lyric (`tv_lyrics_content`): fades in with
        // the rest of the byline, only on the full player.
        Positioned(
          left: 24,
          right: 24,
          top: artistRect.bottom + 6,
          child: IgnorePointer(
            child: Opacity(
              opacity: ((tc - 0.5) / 0.3).clamp(0.0, 1.0),
              child: InlineLyricLine(
                itemId: item.id,
                width: screen.width - 48,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Seek-bar block fed by the position ticker — the other 4 Hz leaf.
class _SeekBarBlock extends ConsumerWidget {
  const _SeekBarBlock();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final state = ref.watch(playbackStateProvider).value;
    final item = ref.watch(mediaItemProvider).value;

    return PlayerSeekBar(
      position: position,
      duration: item?.duration ?? Duration.zero,
      buffered: state?.bufferedPosition ?? Duration.zero,
      accent: theme.colorScheme.primary,
      onSeek: (target) => ref.read(audioHandlerProvider).seek(target),
    );
  }
}
