import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/theme_controller.dart';
import '../../library/data/library_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import 'widgets/eq_panel.dart';
import 'widgets/full_controls.dart';
import 'widgets/inline_lyric.dart';
import 'widgets/lyrics_page.dart';
import 'widgets/marquee_text.dart';
import 'widgets/mini_controls.dart';
import 'widgets/player_seek_bar.dart';
import 'widgets/queue_panel.dart';
import 'widgets/waveform_seek_bar.dart';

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

/// Exposes the shell's back wiring to routes UNDER the Navigator.
///
/// Android predictive back consults the root route's [PopScope] before it
/// dispatches `didPopRoute`; with `canPop: true` the activity can finish
/// without the shell ever seeing the press. The root host therefore reads
/// [canGoBack] and, when set, routes back into [onBack] itself.
class PlayerShellBackScope extends InheritedWidget {
  const PlayerShellBackScope({
    super.key,
    required this.canGoBack,
    required this.onBack,
    required super.child,
  });

  /// True while a sub-page or the full player is open.
  final bool canGoBack;

  /// Consumes one back press. Returns true when it closed something.
  final bool Function() onBack;

  static PlayerShellBackScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<PlayerShellBackScope>();
  }

  @override
  bool updateShouldNotify(PlayerShellBackScope oldWidget) {
    return canGoBack != oldWidget.canGoBack || onBack != oldWidget.onBack;
  }
}

class _PlayerShellState extends ConsumerState<PlayerShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// The morph controller. 0 = minibar, 1 = full player.
  ///
  /// The four controllers are created EAGERLY in initState, not lazily:
  /// M7's hidden-shell early return (fullscreen video) can skip build's
  /// first read, and a `late final` would then be first touched by dispose()
  /// — constructing an AnimationController against a deactivated element
  /// throws (found by the M7 widget test before it ever reached a device).
  late final AnimationController _t;

  /// Queue panel slide (0 = closed, 1 = open). `show_playing_list`.
  late final AnimationController _queue;

  /// Lyrics page slide (0 = closed, 1 = open). `show_lyrics` — same motion
  /// values as the queue (M5).
  late final AnimationController _lyrics;

  /// Equalizer page slide (M6) — identical panel motion; the three panels
  /// are mutually exclusive (Lark's detail state hosts ONE sub-page).
  late final AnimationController _eq;

  /// Lark's expand curve — the overshoot spring (y peak 1.25).
  static const _expandCurve = Cubic(0.56, 1.25, 0.6, 1);

  /// Panel curve — flat ease-in shared by every detail→page transition.
  static const _panelCurve = Cubic(0.2, 0, 0.4, 1);

  bool get _expanded => _t.value > 0.5;
  bool get _queueOpen => _queue.value > 0.5;
  bool get _lyricsOpen => _lyrics.value > 0.5;
  bool get _eqOpen => _eq.value > 0.5;

  /// Sub-page progress 0..1. Panels are mutually exclusive, so the max IS
  /// the open panel's progress — it drives the compact-header morph and the
  /// header/strip fades (dump: cover → top-left thumb while a page is open).
  double get _p {
    final v = _queue.value;
    return _lyrics.value > v
        ? (_eq.value > _lyrics.value ? _eq.value : _lyrics.value)
        : (_eq.value > v ? _eq.value : v);
  }

  @override
  void initState() {
    super.initState();
    // Eager controller construction — see the field docs (a lazy `late
    // final` here gets first-touched by dispose() under the M7 hidden
    // early return and throws).
    _t = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600), // `show` transition
      reverseDuration: const Duration(milliseconds: 600),
    );
    _queue = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      reverseDuration: const Duration(milliseconds: 400),
    );
    _lyrics = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      reverseDuration: const Duration(milliseconds: 400),
    );
    _eq = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      reverseDuration: const Duration(milliseconds: 400),
    );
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
    _eq.dispose();
    super.dispose();
  }

  /// Park the long-form resume checkpoint when Android backgrounds the app.
  /// Playback keeps running, so the next periodic checkpoint is only ~10s
  /// away; this just makes a swipe-away lossless. The fake handlers used by
  /// widget tests route the unknown member through noSuchMethod.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      try {
        ref.read(audioHandlerProvider).flushResume();
      } catch (_) {
        // Pre-init / test harness — nothing to flush.
      }
    }
  }

  /// System back — Lark's `onBackPressed` chain: close the topmost page
  /// (lyrics → equalizer → queue), then collapse to the minibar; returning
  /// false hands the press onward (route pop under the player, or app exit
  /// when nothing else wants it).
  @override
  Future<bool> didPopRoute() async => _handleBack();

  /// Shared with [PlayerShellBackScope]: the root route defers Android back
  /// here so predictive-back can never finish the activity while a panel or
  /// the full player is open (the shell sits above the Navigator, so its
  /// observer never sees a back press the root route already claimed).
  bool _handleBack() {
    if (_lyricsOpen) {
      _lyrics.reverse();
      return true;
    }
    if (_eqOpen) {
      _eq.reverse();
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
      _eq.reverse();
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
  /// opening one closes the others first.
  void _toggleQueue() {
    if (_queueOpen) {
      _queue.reverse();
    } else {
      _lyrics.reverse();
      _eq.reverse();
      _queue.forward();
    }
  }

  void _openLyrics() {
    if (_lyricsOpen) return;
    _queue.reverse();
    _eq.reverse();
    _lyrics.forward();
  }

  void _toggleEq() {
    if (_eqOpen) {
      _eq.reverse();
    } else {
      _queue.reverse();
      _lyrics.reverse();
      _eq.forward();
    }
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

  // Sub-page geometry from the on-device dumps (evidence/dumps/10_detail,
  // 11_eq, 12_lyrics, 13_queue): px ÷ 1.75 = dp on the 720-wide reference
  // phone; y positions are ratios of the dump window (0..1422), which equals
  // the Flutter view on that device. Verified on device at M6 hand-off.
  static const double _panelTopRatio = 0.1561; // 222 px
  static const double _fullTopRatio = 0.0985; // 140 px (dump: NOT 0.16!)
  static const double _thumbTopRatio = 0.0577; // 82 px
  static const double _titleTopRatio = 0.0605; // 86 px
  static const double _artistTopRatio = 0.0851; // 121 px
  static const double _seekTopRatio = 0.1097; // 156 px
  static const double _playTopRatio = 0.0415; // 59 px

  /// The compact-header cover thumb: 112 px ÷ 1.75 = 64 dp at x = 28 ÷ 1.75.
  static const double _thumbSide = 64;
  static const double _thumbLeft = 16;

  /// The expanded-player cover in its detail state (dump `10_player_detail`:
  /// 548 px square, 86 px margins, top 140 px).
  Rect _fullCover(Size screen) {
    final side = (screen.width - 96).clamp(0.0, 320.0);
    return Rect.fromLTWH(
      (screen.width - side) / 2,
      screen.height * _fullTopRatio,
      side,
      side,
    );
  }

  Rect _coverRect(Size screen, double t, double p, double bottomInset) {
    const inset = 16.0;
    // Mini: 56dp cover centred in the 64dp content row above the safe inset.
    final mini = Rect.fromLTWH(
      inset,
      screen.height - bottomInset - PlayerShell.miniBarHeight + 4,
      56,
      56,
    );
    // Full: big square, centred, upper third. Rect.lerp extrapolates for
    // t > 1 — that IS the overshoot bounce of the spring curve.
    final stage = Rect.lerp(mini, _fullCover(screen), t)!;
    if (p <= 0.0) return stage;
    // Sub-page open: detail → top-left thumb, driven by the panel progress
    // (the same frame the page slides in — one MotionLayout in Flutter).
    return Rect.lerp(
      stage,
      Rect.fromLTWH(
        _thumbLeft,
        screen.height * _thumbTopRatio,
        _thumbSide,
        _thumbSide,
      ),
      p.clamp(0.0, 1.0),
    )!;
  }

  // ── build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // The shell sits ABOVE the Navigator (MaterialApp.builder): the app's
    // Overlay is NOT an ancestor here. Session 15 proved the consequence on
    // device — Slider wraps its value indicator in OverlayPortal, and an
    // IconButton with a tooltip resolves RawTooltip; both HARD-CRASH with
    // "No Overlay widget found" anywhere in this subtree. The local Overlay
    // below hosts them. The entry rebuilds through a Consumer on purpose:
    // an OverlayEntry ignores later `initialEntries` (an inline entry would
    // freeze the FIRST build's closures — stale MediaQuery/item forever),
    // while provider watches and MediaQuery reads inside the Consumer stay
    // live. The transparency Material (session 11 — ListTiles need one) now
    // wraps the whole thing, Overlay included.
    return Material(
      type: MaterialType.transparency,
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => Consumer(
              builder: (context, ref, _) => _buildPlayer(context, ref),
            ),
          ),
        ],
      ),
    );
  }

  /// The player subtree — the former [build] body. Runs inside the overlay
  /// entry's Consumer so every `ref.watch`/`MediaQuery.of` registers with a
  /// live element (rotation and provider changes rebuild it).
  Widget _buildPlayer(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mq = MediaQuery.of(context);
    // All provider watches live HERE, in build context — never inside the
    // AnimatedBuilder closure (documented Riverpod pattern; the closure runs
    // during the child's build pass, not this widget's).
    //
    // M7: fullscreen experiences (video player) hide the player chrome via
    // shellHiddenProvider — it renders ABOVE the Navigator, so its minibar
    // would otherwise float over the video. The video screen restores it on
    // dispose.
    //
    // IMPORTANT: "hide" must never remove `widget.child` (the Navigator) from
    // the tree. Doing so disposes the pushed route; GoRouter then rebuilds it
    // from the URL, where `extra` does not exist (e.g. /video loses VideoArgs),
    // and the remounted screen hides the shell again — an endless remount
    // loop. The child stays mounted; only the player chrome is skipped below.
    final hidden = ref.watch(shellHiddenProvider);
    final mediaItem = ref.watch(mediaItemProvider).value;
    final isPlaying = ref.watch(isPlayingProvider);
    final playMode = ref.watch(playModeProvider);
    final speed = ref.watch(playbackSpeedProvider);
    final currentTrack = ref.watch(currentTrackProvider).value;
    final wallpaper = ref.watch(playerWallpaperProvider);
    final bottomInset = mq.viewPadding.bottom;

    return AnimatedBuilder(
      animation: Listenable.merge([_t, _queue, _lyrics, _eq]),
      builder: (context, _) {
        final t = _t.value;
        final p = _p;
        // Curved sub-page progress — matches the SlideTransition's curve so
        // header fades land with the panel arrival, not before it.
        final pc = _panelCurve.transform(p.clamp(0.0, 1.0));
        final screen = mq.size;
        final landscape = mq.orientation == Orientation.landscape;
        // Landscape detail pages start at the top: the compact portrait
        // header (cover thumb + thin seek) has no room in a short viewport,
        // and every panel already owns a dismiss handle.
        final panelTop = landscape
            ? mq.viewPadding.top
            : screen.height * _panelTopRatio;
        // Fullscreen routes hide the minibar/player, not the app content.
        final item = hidden ? null : mediaItem;
        final contentBottomInset =
            mq.viewPadding.bottom +
            (hidden || mediaItem == null ? 0.0 : PlayerShell.miniBarHeight);

        // Back is NOT handled here: PopScope registers with
        // ModalRoute.of(context), which is null above the Navigator — a
        // shell-level PopScope is a silent no-op (proven on device, session
        // 11). See didPopRoute in this State instead. The Material below is
        // required for the same reason: the queue's ListTiles need a Material
        // ancestor and no route provides one this far up the tree.
        //
        // The scope lets the root route defer predictive back while anything
        // here can close, so Android never finishes the activity instead.
        return PlayerShellBackScope(
          canGoBack: _lyricsOpen || _eqOpen || _queueOpen || _expanded,
          onBack: _handleBack,
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              children: [
              // ── app content ──────────────────────────────────────────────
              // STATIC structure: the child must stay at the same element
              // position whether or not a track exists / the shell is hidden.
              // A conditional MediaQuery wrapper around it would reparent the
              // Navigator (routes restart); keep the wrapper, vary the data.
              // The bottom inset is static while a track exists (an animated
              // MediaQuery would rebuild the router subtree every frame for
              // no visible gain — the player covers it when expanded).
              IgnorePointer(
                ignoring: !hidden && t > 0.05,
                child: MediaQuery(
                  data: mq.copyWith(
                    padding: mq.padding.copyWith(bottom: contentBottomInset),
                  ),
                  child: widget.child,
                ),
              ),

              if (item != null) ...[
                // ── full-player background (decorative, never takes input) ─
                IgnorePointer(
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: _PlayerBackground(
                      wallpaperPath: wallpaper,
                      fallback: theme.colorScheme.surface,
                    ),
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
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainer,
                            // Lark's collapsed bar is a rounded sheet flush
                            // with the bottom edge — only the top corners are
                            // visible (device screenshot, session 26).
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(16),
                            ),
                            border: Border(
                              top: BorderSide(
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.08,
                                ),
                              ),
                            ),
                          ),
                          child: Stack(
                            children: [
                              // The reference player's mini line: it floats below
                              // the sheet's top edge (never flush against the
                              // border) and runs the full transport width, from
                              // after the cover to the sheet's own right padding.
                              // It passes above the button glyphs (their top
                              // padding keeps them clear), so it never looks cut
                              // short. Decorative input-wise.
                              const Positioned(
                                top: 6,
                                // Starts a few dp clear of the 56 dp cover
                                // (cover right edge is 16 + 56 = 72).
                                left: 76,
                                right: 12,
                                child: _MiniBarProgressLine(),
                              ),
                              const Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  // Nudges the cluster 4 dp below the row's
                                  // centre (top + bottom padding, centre-aligned)
                                  // so it sits with the cover rather than the line.
                                  padding: EdgeInsets.only(right: 8, top: 8),
                                  child: _MiniBarButtons(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── the shared morph elements (cover/title/artist) ─────────
                // ONE set of widgets lerped between mini → full → thumb rects
                // (t = expand, p = sub-page open) — painted above the strip
                // background, transparent to input. The inline lyric line
                // below is wrapped in its own GestureDetector so taps pass
                // through the morph layer to it.
                IgnorePointer(
                  child: _MorphLayer(
                    screen: screen,
                    t: t,
                    p: pc,
                    bottomInset: bottomInset,
                    item: item,
                    coverRect: _coverRect(screen, t, p, bottomInset),
                    detailCover: _fullCover(screen),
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
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: const _SeekBarBlock(),
                          ),
                          const SizedBox(height: 24),
                          FullControls(
                            isPlaying: isPlaying,
                            isFavorite: currentTrack?.isFavorite ?? false,
                            onPlayPause: _togglePlayPause,
                            onNext: () =>
                                ref.read(audioHandlerProvider).skipToNext(),
                            onPrevious: () =>
                                ref.read(audioHandlerProvider).skipToPrevious(),
                            onToggleFavorite: () {
                              final track = currentTrack;
                              if (track == null) return;
                              ref
                                  .read(libraryRepositoryProvider)
                                  .setTrackFavorite(
                                    track.id,
                                    favorite: !track.isFavorite,
                                  );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // ── bottom tab strip (dump `10_player_detail`, y≈95.9%h): ──
                // [action_eq] … [lyrics_tab centred] … [action_list] [mode].
                // The queue moved here from the transport row (Lark never
                // shows it there — M3 deviation corrected), and the full
                // player gains its mode button (`action_mode_container`).
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset,
                  height: 44,
                  child: IgnorePointer(
                    ignoring: t < 0.5,
                    child: Opacity(
                      opacity: ((t - 0.5) / 0.3).clamp(0.0, 1.0),
                      child: Stack(
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _StripButton(
                                    key: const ValueKey('eq-tab'),
                                    onTap: _toggleEq,
                                    child: Icon(
                                      Icons.equalizer,
                                      size: 24,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  _StripButton(
                                    key: const ValueKey('speed-tab'),
                                    onTap: () =>
                                        _cycleSpeed(context, ref, speed),
                                    child: Text(
                                      _speedLabel(speed),
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: speed == 1.0
                                                ? theme.colorScheme.onSurface
                                                      .withValues(alpha: 0.6)
                                                : theme.colorScheme.primary,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Exactly screen-centred (Stack Center, not Spacers
                          // — the right cluster is wider than the left).
                          Center(
                            child: _StripButton(
                              key: const ValueKey('lyrics-tab'),
                              onTap: _openLyrics,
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
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _StripButton(
                                    key: const ValueKey('queue-tab'),
                                    onTap: _toggleQueue,
                                    child: Icon(
                                      Icons.queue_music,
                                      size: 24,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  _StripButton(
                                    key: const ValueKey('mode-tab'),
                                    onTap: () => _cycleModeSnack(context, ref),
                                    child: Icon(
                                      _modeIcon(playMode),
                                      size: 24,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Landscape full player: a dedicated two-column stage. It
                // crossfades over the portrait morph using the same t, so
                // rotation while expanded lands on a complete layout rather
                // than stretching the 720-wide reference geometry.
                if (landscape && t > 0.01)
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: t < 0.5,
                      child: Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: ColoredBox(
                          color: theme.colorScheme.surface,
                          child: SafeArea(
                            child: _LandscapePlayer(
                              item: item,
                              isPlaying: isPlaying,
                              isFavorite: currentTrack?.isFavorite ?? false,
                              speed: speed,
                              mode: playMode,
                              onPlayPause: _togglePlayPause,
                              onPrevious: () => ref
                                  .read(audioHandlerProvider)
                                  .skipToPrevious(),
                              onNext: () =>
                                  ref.read(audioHandlerProvider).skipToNext(),
                              onToggleFavorite: () {
                                final track = currentTrack;
                                if (track == null) return;
                                ref
                                    .read(libraryRepositoryProvider)
                                    .setTrackFavorite(
                                      track.id,
                                      favorite: !track.isFavorite,
                                    );
                              },
                              onCollapse: () => _setExpanded(false),
                              onEq: _toggleEq,
                              onSpeed: () => _cycleSpeed(context, ref, speed),
                              onLyrics: _openLyrics,
                              onQueue: _toggleQueue,
                              onMode: () => _cycleModeSnack(context, ref),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // ── drag surface for collapse (over the whole screen) ──────
                // Above the content and strip but below the header transport,
                // handle and panels; a tap on the cover does nothing
                // (decompile: no listener). With a panel open, only the
                // compact-header strip above the panel falls through to this.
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

                // ── compact sub-page header transport ───────────────────────
                // Dump `progress_top` (thin seek, no time labels) +
                // `action_play_top` (64dp play/pause, top-right): the ONLY
                // transport while a page covers the main controls. Fades with
                // the panel curve; interactive only once the panel is
                // essentially open.
                if (!landscape && pc > 0.001) ...[
                  Positioned(
                    left: 82,
                    right: 6,
                    top: screen.height * _seekTopRatio,
                    child: IgnorePointer(
                      ignoring: p < 0.5,
                      child: Opacity(opacity: pc, child: const _HeaderSeek()),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: screen.height * _playTopRatio,
                    width: 64,
                    height: 64,
                    child: IgnorePointer(
                      ignoring: p < 0.5,
                      child: Opacity(
                        opacity: pc,
                        child: IconButton(
                          key: const ValueKey('play-top'),
                          iconSize: 44,
                          onPressed: _togglePlayPause,
                          icon: Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],

                // ── queue panel (top-anchored sub-page) ─────────────────────
                // Fills 84.4% of the view from 15.6%h down — dump
                // `13_player_queue`; the compact header above it carries
                // title/seek/play.
                Positioned(
                  left: 0,
                  right: 0,
                  top: panelTop,
                  bottom: 0,
                  child: SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0, 1),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(parent: _queue, curve: _panelCurve),
                        ),
                    child: QueuePanel(
                      currentId: item.id,
                      onSelect: (index) =>
                          ref.read(audioHandlerProvider).skipToQueueItem(index),
                      onDismiss: () => _queue.reverse(),
                    ),
                  ),
                ),

                // ── lyrics page (same slide + geometry, `show_lyrics`) ──────
                Positioned(
                  left: 0,
                  right: 0,
                  top: panelTop,
                  bottom: 0,
                  child: SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0, 1),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(parent: _lyrics, curve: _panelCurve),
                        ),
                    child: LyricsPage(
                      itemId: item.id,
                      onDismiss: () => _lyrics.reverse(),
                    ),
                  ),
                ),

                // ── equalizer page (M6, dump `11_player_eq`) ────────────────
                Positioned(
                  left: 0,
                  right: 0,
                  top: panelTop,
                  bottom: 0,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(parent: _eq, curve: _panelCurve)),
                    child: EqPanel(onDismiss: () => _eq.reverse()),
                  ),
                ),
              ],
            ],
          ),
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

String _speedLabel(double speed) {
  final text = speed == speed.roundToDouble()
      ? speed.toStringAsFixed(1)
      : speed.toString();
  return '${text}x';
}

/// The shell lives above the Navigator, so it cannot host a modal sheet. Tap
/// cycles through the common speeds; the label and a pill snackbar confirm the
/// value. Persisted by [PlaybackSpeedController].
void _cycleSpeed(BuildContext context, WidgetRef ref, double current) {
  const presets = PlaybackSpeedController.presets;
  var index = presets.indexWhere((s) => (s - current).abs() < 0.01);
  if (index < 0) index = presets.indexOf(1.0);
  final next = presets[(index + 1) % presets.length];
  ref.read(playbackSpeedProvider.notifier).set(next);
  final barHeight =
      PlayerShell.miniBarHeight + MediaQuery.viewPaddingOf(context).bottom;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.only(left: 24, right: 24, bottom: barHeight + 8),
        shape: const StadiumBorder(),
        content: Text('Playback speed ${_speedLabel(next)}'),
        duration: const Duration(milliseconds: 1200),
      ),
    );
}

/// The pill snackbar (radius 1000) shown on every mode cycle — anchored
/// above the minibar strip. Shared by the minibar button and the bottom
/// strip's mode entry (M6b).
void _cycleModeSnack(BuildContext context, WidgetRef ref) {
  final next = ref.read(playModeProvider.notifier).cycle();
  final barHeight =
      PlayerShell.miniBarHeight + MediaQuery.viewPaddingOf(context).bottom;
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

/// Bottom-strip hit target (dump `action_eq`/`action_list` boxes ≈40dp).
/// Optional photo behind the expanded player, with a readability scrim. A
/// deleted/moved file falls back to the plain theme surface instead of showing
/// a broken image box.
class _PlayerBackground extends StatelessWidget {
  const _PlayerBackground({
    required this.wallpaperPath,
    required this.fallback,
  });

  final String? wallpaperPath;
  final Color fallback;

  @override
  Widget build(BuildContext context) {
    final path = wallpaperPath;
    if (path == null || path.isEmpty) return ColoredBox(color: fallback);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(
          File(path),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => ColoredBox(color: fallback),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? [
                      Colors.black.withValues(alpha: 0.55),
                      fallback.withValues(alpha: 0.76),
                      fallback,
                    ]
                  : [
                      fallback.withValues(alpha: 0.58),
                      fallback.withValues(alpha: 0.88),
                      fallback,
                    ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The full player in landscape: artwork on the left, title/seek/transport on
/// the right. It shares the portrait callbacks/providers, so play mode, speed,
/// favorite state and panels behave identically after rotation.
class _LandscapePlayer extends StatelessWidget {
  const _LandscapePlayer({
    required this.item,
    required this.isPlaying,
    required this.isFavorite,
    required this.speed,
    required this.mode,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleFavorite,
    required this.onCollapse,
    required this.onEq,
    required this.onSpeed,
    required this.onLyrics,
    required this.onQueue,
    required this.onMode,
  });

  final MediaItem item;
  final bool isPlaying;
  final bool isFavorite;
  final double speed;
  final PlayMode mode;
  final VoidCallback onPlayPause;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggleFavorite;
  final VoidCallback onCollapse;
  final VoidCallback onEq;
  final VoidCallback onSpeed;
  final VoidCallback onLyrics;
  final VoidCallback onQueue;
  final VoidCallback onMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rawAlbumId = item.extras?['albumId'];
    final albumId = rawAlbumId is int ? rawAlbumId : null;
    final rawArtUrl = item.extras?['artUrl'];
    final artUrl = rawArtUrl is String && rawArtUrl.isNotEmpty
        ? rawArtUrl
        : item.artUri?.toString();

    return LayoutBuilder(
      builder: (context, constraints) {
        final artSide = (constraints.maxHeight - 32).clamp(
          96.0,
          constraints.maxWidth * 0.34,
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: AlbumArt(
                  albumId: albumId,
                  imageUrl: artUrl,
                  size: artSide,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (item.artist != null &&
                                  item.artist!.isNotEmpty)
                                Text(
                                  item.artist!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Collapse player',
                          onPressed: onCollapse,
                          icon: const Icon(Icons.keyboard_arrow_down),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const _SeekBarBlock(),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: FullControls(
                        isPlaying: isPlaying,
                        isFavorite: isFavorite,
                        onPlayPause: onPlayPause,
                        onNext: onNext,
                        onPrevious: onPrevious,
                        onToggleFavorite: onToggleFavorite,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Equalizer',
                          onPressed: onEq,
                          icon: const Icon(Icons.equalizer),
                        ),
                        TextButton(
                          onPressed: onSpeed,
                          child: Text(_speedLabel(speed)),
                        ),
                        TextButton.icon(
                          onPressed: onLyrics,
                          icon: const Icon(Icons.lyrics, size: 18),
                          label: const Text('Lyrics'),
                        ),
                        IconButton(
                          tooltip: 'Queue',
                          onPressed: onQueue,
                          icon: const Icon(Icons.queue_music),
                        ),
                        IconButton(
                          tooltip: mode.label,
                          onPressed: onMode,
                          icon: Icon(_modeIcon(mode)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StripButton extends StatelessWidget {
  const _StripButton({super.key, required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(8), child: child),
    );
  }
}

/// The compact header's `progress_top` — a thin seek with NO time labels
/// (dump `12_player_lyrics`), and the shell's last 4 Hz leaf alongside the
/// minibar block (PLAN §2.4: the ticker never reaches the shell itself).
class _HeaderSeek extends ConsumerWidget {
  const _HeaderSeek();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final state = ref.watch(playbackStateProvider).value;
    final item = ref.watch(mediaItemProvider).value;

    return PlayerSeekBar(
      position: position,
      duration: _effectiveDuration(ref, item),
      buffered: state?.bufferedPosition ?? Duration.zero,
      accent: theme.colorScheme.primary,
      showLabels: false,
      onSeek: (target) => ref.read(audioHandlerProvider).seek(target),
    );
  }
}

/// The minibar's thin transport line. It is intentionally a separate leaf from
/// [_MiniBarButtons]: the 4 Hz tick repaints three logical pixels, not the whole
/// control row. It is inset from the sheet's top edge so it reads as a floating
/// pill rather than a compressed sliver pinned to the border.
class _MiniBarProgressLine extends ConsumerWidget {
  const _MiniBarProgressLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final item = ref.watch(mediaItemProvider).value;
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final duration = _effectiveDuration(ref, item);

    final raw = duration.inMicroseconds > 0
        ? position.inMicroseconds / duration.inMicroseconds
        : 0.0;
    final progress = raw.isFinite ? raw.clamp(0.0, 1.0) : 0.0;

    return IgnorePointer(
      child: SizedBox(
        height: 3,
        child: LinearProgressIndicator(
          key: const ValueKey('mini-progress-line'),
          value: progress,
          minHeight: 3,
          color: theme.colorScheme.primary,
          // A quiet track keeps the floating pill legible even at 0:00, so the
          // line never looks clipped by the sheet's edge.
          backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(1.5),
        ),
      ),
    );
  }
}

/// Mini-bar button cluster. It no longer consumes the position ticker (the
/// progress ring is gone); the 4 Hz tick now only repaints the seek block, the
/// compact-header seek and the sheet line, never the shell (PLAN §2.4).
class _MiniBarButtons extends ConsumerWidget {
  const _MiniBarButtons();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(isPlayingProvider);

    return MiniControls(
      isPlaying: playing,
      onPlayPause: () {
        final handler = ref.read(audioHandlerProvider);
        if (playing) {
          handler.pause();
        } else {
          handler.play();
        }
      },
      onNext: () => ref.read(audioHandlerProvider).skipToNext(),
    );
  }
}

/// The cover/title/artist morph — one instance, rects lerped by t (expand)
/// then p (sub-page open → top-left thumb + header byline, dump states).
///
/// Also owns the play/pause cover scale (0.90 ↔ 1.00, 300 ms, the scene's
/// `pause_anim`/`play_anim`), so it watches isPlaying itself.
class _MorphLayer extends ConsumerWidget {
  const _MorphLayer({
    required this.screen,
    required this.t,
    required this.p,
    required this.bottomInset,
    required this.item,
    required this.coverRect,
    required this.detailCover,
  });

  final Size screen;
  final double t;

  /// Curved sub-page progress 0..1 (already curve-transformed by the shell).
  final double p;
  final double bottomInset;
  final MediaItem item;
  final Rect coverRect;

  /// The fixed detail-state cover — title/artist anchors derive from THIS,
  /// not from the live [coverRect] (which is shrinking toward the thumb
  /// while p runs; anchoring to it would double-move the text).
  final Rect detailCover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playing = ref.watch(isPlayingProvider);

    // The shell only sees the MediaItem, never the DB row: the album id is
    // carried on the queue item's extras by _toMediaItem.
    final rawAlbumId = item.extras?['albumId'];
    final albumId = rawAlbumId is int ? rawAlbumId : null;
    final rawArtUrl = item.extras?['artUrl'];
    final artUrl = rawArtUrl is String && rawArtUrl.isNotEmpty
        ? rawArtUrl
        : item.artUri?.toString();

    // Text follows the morph without extrapolating (only the cover bounces).
    final tc = t.clamp(0.0, 1.0);
    final pc = p.clamp(0.0, 1.0);
    final barTop = screen.height - bottomInset - PlayerShell.miniBarHeight;

    // Cover right edge (16 + 56) + 12 dp gap; 96 dp reserves the trailing
    // [44 play] [8 gap] [36 next] cluster plus its 8 dp right padding.
    final miniTextLeft = 84.0;
    final miniTextWidth = (screen.width - miniTextLeft - 96).clamp(0.0, 999.0);

    // Detail byline (under the big cover) → compact header byline (right of
    // the thumb; dump tv_title x=96dp, left-aligned, 72dp reserved for the
    // top-right play button).
    final headerLeft = 96.0;
    final headerWidth = (screen.width - headerLeft - 72).clamp(0.0, 999.0);

    // Detail byline: a long title may use a second line. Measure at the real
    // detail font/width so the artist block (and the inline lyric under it)
    // only moves when the wrap actually happens — short titles keep the
    // original single-line layout exactly.
    final detailTitleStyle = (theme.textTheme.titleMedium ?? const TextStyle())
        .copyWith(fontSize: 20, fontWeight: FontWeight.w600);
    final detailTitlePainter = TextPainter(
      text: TextSpan(text: item.title, style: detailTitleStyle),
      maxLines: 2,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: (screen.width - 48).clamp(1.0, double.infinity));
    final detailTitleTwoLines =
        detailTitlePainter.computeLineMetrics().length > 1;
    final detailTitleHeight = detailTitleTwoLines
        ? detailTitlePainter.height
        : 26.0;
    detailTitlePainter.dispose();

    final detailTitleRect = Rect.fromLTWH(
      24,
      detailCover.bottom + 24,
      screen.width - 48,
      detailTitleHeight,
    );
    final headerTitleRect = Rect.fromLTWH(
      headerLeft,
      screen.height * _PlayerShellState._titleTopRatio,
      headerWidth,
      20,
    );
    final detailArtistRect = Rect.fromLTWH(
      24,
      detailTitleRect.bottom + 4,
      screen.width - 48,
      18,
    );
    final headerArtistRect = Rect.fromLTWH(
      headerLeft,
      screen.height * _PlayerShellState._artistTopRatio,
      headerWidth,
      13,
    );

    final titleRect = Rect.lerp(
      Rect.lerp(
        Rect.fromLTWH(miniTextLeft, barTop + 12, miniTextWidth, 22),
        detailTitleRect,
        tc,
      )!,
      headerTitleRect,
      pc,
    )!;
    final artistRect = Rect.lerp(
      Rect.lerp(
        Rect.fromLTWH(miniTextLeft, barTop + 34, miniTextWidth, 16),
        detailArtistRect,
        tc,
      )!,
      headerArtistRect,
      pc,
    )!;

    // mini left → detail centred → header left (no enum-index jumps).
    final baseAlignment =
        Alignment.lerp(Alignment.centerLeft, Alignment.center, tc) ??
        Alignment.center;
    final alignment =
        Alignment.lerp(baseAlignment, Alignment.centerLeft, pc) ??
        Alignment.centerLeft;

    final side = coverRect.width;
    final radius = BorderRadius.circular(
      Tween<double>(begin: 8, end: 16).transform(tc),
    );

    // Font morph: mini → detail → header (dump tv_title ≈16dp, tv_artist ≈13).
    final titleFontBase = Tween<double>(begin: 14, end: 20).transform(tc);
    final titleFont = titleFontBase + (16.0 - titleFontBase) * pc;
    final artistFontBase = Tween<double>(begin: 12, end: 14).transform(tc);
    final artistFont = artistFontBase + (13.0 - artistFontBase) * pc;

    final titleStyle = (theme.textTheme.titleMedium ?? const TextStyle())
        .copyWith(fontSize: titleFont, fontWeight: FontWeight.w600);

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
              // Real cover art (M4's AlbumArt) instead of M3's placeholder.
              // The same widget covers minibar, full player and the compact
              // header thumb; the morph supplies size and corner radius.
              child: AlbumArt(
                albumId: albumId,
                imageUrl: artUrl,
                size: side,
                borderRadius: radius,
              ),
            ),
          ),
        ),

        // Title: single morphing text — alignment lerps via Align so there
        // is never an enum-index jump mid-flight. At rest in the minibar the
        // title is a self-scrolling marquee, like the reference mini bar; while
        // the shell morphs it stays static so nothing fights the motion.
        Positioned.fromRect(
          rect: titleRect,
          child: tc < 0.01 && pc < 0.01
              ? MarqueeText(
                  key: const ValueKey('mini-title-marquee'),
                  text: item.title,
                  style: titleStyle,
                )
              : Align(
                  alignment: alignment,
                  child: Text(
                    item.title,
                    maxLines:
                        detailTitleTwoLines && tc > 0.95 && pc < 0.05 ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign:
                        detailTitleTwoLines && tc > 0.95 && pc < 0.05
                            ? TextAlign.center
                            : TextAlign.start,
                    style: titleStyle,
                  ),
                ),
        ),

        // Artist.
        Positioned.fromRect(
          rect: artistRect,
          child: Align(
            alignment: alignment,
            child: Text(
              item.artist ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: artistFont,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),

        // M5 — the inline synced lyric (`tv_lyrics_content`): part of the
        // DETAIL byline — fades out as the page opens (the compact header
        // has no room for it). Full-screen lyrics are available via the
        // lyrics-tab button in the controls.
        Positioned(
          left: 24,
          right: 24,
          top: artistRect.bottom + 6,
          child: IgnorePointer(
            child: Opacity(
              opacity: (((tc - 0.5) / 0.3).clamp(0.0, 1.0)) * (1 - pc),
              child: InlineLyricLine(itemId: item.id, width: screen.width - 48),
            ),
          ),
        ),
      ],
    );
  }
}

/// Full-player seek block fed by the position ticker — the other 4 Hz leaf.
///
/// Portrait and landscape both use the waveform; the compact sub-page header
/// keeps the thin [PlayerSeekBar] because Lark's `progress_top` has no room for
/// bars and no time labels.
class _SeekBarBlock extends ConsumerWidget {
  const _SeekBarBlock();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final item = ref.watch(mediaItemProvider).value;

    return WaveformSeekBar(
      position: position,
      duration: _effectiveDuration(ref, item),
      trackId: item?.id ?? '',
      accent: theme.colorScheme.primary,
      onSeek: (target) => ref.read(audioHandlerProvider).seek(target),
    );
  }
}

/// Prefer the engine's duration; fall back to the scanned MediaItem only while
/// the player has not reported one yet.
Duration _effectiveDuration(WidgetRef ref, MediaItem? item) {
  final live = ref.watch(playbackDurationProvider).value;
  if (live != null && live > Duration.zero) return live;
  return item?.duration ?? Duration.zero;
}
