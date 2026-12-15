import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/system_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../connect/presentation/connect_now_playing_status.dart';
import '../../library/data/library_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../library/presentation/widgets/cover_color.dart';
import '../../onboarding/data/onboarding_providers.dart';
import '../../video/presentation/video_player_screen.dart';
import 'widgets/eq_panel.dart';
import 'widgets/detail_lyrics.dart';
import 'widgets/full_controls.dart';
import 'widgets/lyrics_page.dart';
import 'widgets/mini_player.dart';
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

  /// Height of the mini-player strip (dp), excluding the bottom safe inset.
  /// The 68dp pill sits inside with 6dp vertical margins → 80dp total, so the
  /// strip must be at least that tall or the pill overlaps the list above it.
  static const double miniBarHeight = 80;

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

  /// Focus node for shell-level Escape handling (panels are in an overlay, so
  /// key events are caught here and dismiss whatever panel is open).
  final FocusNode _keyNode = FocusNode(debugLabel: 'shell escape');

  /// Track sheet slide (0 = closed, 1 = open). Mutualy exclusive with other
  /// sub-pages — opening it closes lyrics/queue/eq.
  late final AnimationController _trackSheet;

  bool get _trackSheetOpen => _trackSheet.value > 0.5;

  /// When non-null, the current item is a YouTube-sourced track and this is
  /// its video id — the "Back to video" button is shown.
  String? _videoIdForCurrent(MediaItem? item) {
    if (item == null) return null;
    final extra = item.extras?['videoId'];
    if (extra is String && extra.isNotEmpty) return extra;
    return null;
  }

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

  /// True when any sub-page (lyrics/queue/eq/track sheet) is open.
  bool get _anyPanelOpen =>
      _lyricsOpen || _eqOpen || _queueOpen || _trackSheetOpen;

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
    _trackSheet = AnimationController(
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
    _keyNode.dispose();
    _t.dispose();
    _queue.dispose();
    _lyrics.dispose();
    _eq.dispose();
    _trackSheet.dispose();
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
        // Pre-init / test harness - nothing to flush.
      }
    }
    if (state == AppLifecycleState.resumed) {
      // Recovery: an expand/slide that was mid-flight when the app lost focus
      // can remain frozen (animations pause while backgrounded). A half-open
      // full player keeps `appContent` uninteractive while its chrome is
      // invisible — the "everything dead except the pill" state. Snap to the
      // nearest stable state; every call is idempotent at 0/1.
      if (_t.value > 0 && _t.value < 1) {
        _setExpanded(_t.value >= 0.5);
      }
      for (final panel in [_queue, _lyrics, _eq]) {
        if (panel.value > 0 && panel.value < 1) panel.reverse();
      }
      // Lyrics/queue/equalizer panels are the only things that can sit above
      // the shell; if one is fully open it stays open.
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
    if (_trackSheetOpen) {
      _trackSheet.reverse();
      return true;
    }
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

  /// A drag can be cancelled without `onDragEnd` (system gesture, focus loss,
  /// route change). `_onDragUpdate` writes `_t.value` directly, so without
  /// this the shell would stay mid-morph — appContent permanently behind its
  /// `IgnorePointer` while the mini pill still responds. Settle by midpoint.
  void _onDragCancel() => _setExpanded(_t.value >= 0.5);

  void _setExpanded(bool expand) {
    // Without a track there is nothing to show at detail size: expanding
    // would fade the mini pill to 0 (minibar opacity is 1-2t) and leave an
    // invisible full-screen shell. Collapsing is always allowed.
    if (expand && ref.read(mediaItemProvider).value == null) return;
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

  /// Open/close the track sheet (ellipsis menu). Mutually exclusive with
  /// lyrics/queue/eq panels.
  void _toggleTrackSheet() {
    if (_trackSheetOpen) {
      _trackSheet.reverse();
    } else {
      _queue.reverse();
      _lyrics.reverse();
      _eq.reverse();
      _trackSheet.forward();
    }
  }

  /// Push the YouTube video route for the current track's videoId, collapsing
  /// the shell first so the video goes fullscreen.
  Future<void> _goBackToVideo() async {
    final mediaItem = ref.read(mediaItemProvider).value;
    final videoId = _videoIdForCurrent(mediaItem);
    if (videoId == null || videoId.isEmpty || mediaItem == null) return;
    _setExpanded(false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;
    final navigator = ref.read(appRouterProvider).routerDelegate.navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(
      MaterialPageRoute(
        builder: (_) => VideoPlayerScreen(
          args: VideoArgs(
            videos: const [],
            initialIndex: 0,
            onlineVideoId: videoId,
            localTitle: mediaItem.title,
          ),
        ),
      ),
    );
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

  /// Height of the detail title block (1 or 2 lines) at the real detail
  /// font/width, so the artist/waveform/transport below it stay put when the
  /// title wraps. Shared by the morph layer and the detail layout.
  static double _detailTitleHeight(
    BuildContext context,
    String title,
    double maxWidth,
  ) {
    final theme = Theme.of(context);
    final style = (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w600,
    );
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      maxLines: 2,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth.clamp(1.0, double.infinity));
    final twoLines = painter.computeLineMetrics().length > 1;
    final height = twoLines ? painter.height : 26.0;
    painter.dispose();
    return height;
  }

  /// The expanded-player cover in its detail state (dump `10_player_detail`:
  /// 548 px square, 86 px margins, top 140 px).
  ///
  /// Height-capped: the portrait stack now carries the title/heart, artist,
  /// waveform, transport AND an inline lyric area below it, so a full-width
  /// 320 dp cover would not fit on short phones.
  Rect _fullCover(Size screen) {
    final side = (screen.width - 96).clamp(0.0, 320.0);
    final heightCapped = (screen.height * 0.30).clamp(0.0, 320.0);
    final actual = side < heightCapped ? side : heightCapped;
    return Rect.fromLTWH(
      (screen.width - actual) / 2,
      screen.height * _fullTopRatio,
      actual,
      actual,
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
      child: KeyboardListener(
        focusNode: _keyNode,
        autofocus: true,
        onKeyEvent: (KeyEvent event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            if (_trackSheetOpen) {
              _trackSheet.reverse();
            } else if (_lyricsOpen) {
              _lyrics.reverse();
            } else if (_queueOpen) {
              _queue.reverse();
            } else if (_eqOpen) {
              _eq.reverse();
            }
          }
        },
        child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (context) => Consumer(
              builder: (context, ref, _) => _buildPlayer(context, ref),
            ),
          ),
        ],
      ),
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
    final shellHidden = ref.watch(shellHiddenProvider);
    final onboardingSeen = ref.watch(onboardingSeenProvider);
    final routeLocation = ref.watch(routeLocationProvider);
    // Hide the mini pill on fullscreen experiences (video), while first-run
    // onboarding covers the library, and on settings/utility routes. Shown on
    // home/library/playlist/content routes.
    final hidden =
        shellHidden ||
        !onboardingSeen ||
        shouldHidePlayerShellForLocation(routeLocation);
    final mediaItem = ref.watch(mediaItemProvider).value;
    final isPlaying = ref.watch(isPlayingProvider);
    final playMode = ref.watch(playModeProvider);
    final speed = ref.watch(playbackSpeedProvider);
    final currentTrack = ref.watch(currentTrackProvider).value;
    final wallpaper = ref.watch(playerWallpaperProvider);
    final connectStatus = ref.watch(connectNowPlayingStatusProvider);
    // Cover color for the full-player backdrop. The shell only sees the
    // MediaItem; albumId rides on its extras (see _toMediaItem).
    final rawAlbumId = mediaItem?.extras?['albumId'];
    final albumId = rawAlbumId is int ? rawAlbumId : currentTrack?.albumId;
    final rawArtUrl = mediaItem?.extras?['artUrl'];
    final artUrl = rawArtUrl is String && rawArtUrl.isNotEmpty
        ? rawArtUrl
        : mediaItem?.artUri?.toString();
    final rawArtFallback = mediaItem?.extras?['artFallbackUrl'];
    final artFallbackUrl =
        rawArtFallback is String && rawArtFallback.isNotEmpty
        ? rawArtFallback
        : null;
    final coverColor =
        albumId == null ? null : ref.watch(coverColorProvider(albumId)).value;
    final bottomInset = mq.viewPadding.bottom;

    // Expand the shell to the full player panel when the mini player
    // (cover/title tap, or swipe up) requests it. ref.listen inside build is
    // Riverpod's documented pattern — the listener is scoped to this build.
    ref.listen<bool>(shellExpandProvider, (_, shouldExpand) {
      if (shouldExpand) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            if (mediaItem != null) _setExpanded(true);
            ref.read(shellExpandProvider.notifier).clear();
          }
        });
      }
    });

    // If the queue empties while the shell is open (stream ends, library
    // cleared, …) drop back to the mini pill instead of staying on a blank
    // full-screen panel.
    ref.listen(mediaItemProvider, (_, next) {
      if (next.value == null && _t.value > 0) _setExpanded(false);
    });

    // Pre-build the static app content (Navigator) so it's NEVER rebuilt
    // during the expand/collapse animation. The AnimatedBuilder will only
    // rebuild its `builder` closure; the `child` is reused as-is.
    final appContent = IgnorePointer(
      ignoring: !hidden && _t.value > 0.05,
      child: MediaQuery(
        data: mq.copyWith(
          padding: mq.padding.copyWith(
            bottom: mq.viewPadding.bottom +
                (hidden || mediaItem == null ? 0.0 : PlayerShell.miniBarHeight),
          ),
        ),
        child: widget.child,
      ),
    );

    return AnimatedBuilder(
      animation: Listenable.merge([_t, _queue, _lyrics, _eq]),
      child: appContent,
      builder: (context, child) {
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

        // One source of truth for the portrait detail stack: cover → title
        // (+ heart at the end of its last line) → artist → waveform →
        // transport → inline lyrics. The morph layer maps into these rects.
        final detailCover = _fullCover(screen);
        final detailTitleWidth = (screen.width - 48 - 40).clamp(1.0, 999.0);
        final detailTitleHeight = mediaItem == null
            ? 26.0
            : _detailTitleHeight(context, mediaItem.title, detailTitleWidth);
        final detailTitleRect = Rect.fromLTWH(
          24,
          detailCover.bottom + 20,
          detailTitleWidth,
          detailTitleHeight,
        );
        final detailArtistRect = Rect.fromLTWH(
          24,
          detailTitleRect.bottom + 4,
          screen.width - 48,
          18,
        );
        // Heart: 40 dp tap target whose icon centres on the LAST title line
        // (26 dp line height) instead of the whole block.
        final detailHeartRect = Rect.fromLTWH(
          screen.width - 16 - 40,
          detailTitleRect.bottom - 33,
          40,
          40,
        );
        // Extra headroom under the artist so the waveform doesn't look
        // congested against the title block (user-requested spacing).
        final detailWaveTop = detailArtistRect.bottom + 24;
        final detailControlsTop = detailWaveTop + 76 + 4;
        // Leave at least 24 dp for the preview on very short phones (the
        // cover is already height-capped, but 480 dp-tall windows still run
        // out of room after the transport row).
        final detailLyricsBottom = bottomInset + 44 + 8;
        final rawLyricsTop = detailControlsTop + 68 + 10;
        final detailLyricsTop =
            rawLyricsTop > screen.height - detailLyricsBottom - 24
            ? (screen.height - detailLyricsBottom - 24).clamp(
                0.0,
                double.infinity,
              )
            : rawLyricsTop;
        final detailChromeOpacity =
            ((t - 0.35) / 0.4).clamp(0.0, 1.0) * (1 - pc);

        // Back is NOT handled here: PopScope registers with
        // ModalRoute.of(context), which is null above the Navigator — a
        // shell-level PopScope is a silent no-op (proven on device, session
        // 11). See didPopRoute in this State instead. The Material below is
        // required for the same reason: the queue's ListTiles need a Material
        // ancestor and no route provides one this far up the tree.
        //
        // The scope lets the root route defer predictive back while anything
        // here can close, so Android never finishes the activity instead.
        // Wide/desktop detection (portrait only): use 600dp breakpoint to add
        // a constrained lyric preview below the transport row without moving
        // any morph targets (detailCover/Title/Artist rects are unchanged).
        final isWidePortrait = !landscape && screen.width >= 600;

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
              // The Navigator subtree is passed as AnimatedBuilder.child and
              // is NEVER rebuilt during the animation.
              child!,

              // ── full-player background (decorative, never takes input) ─
              // Only rendered when a track is playing AND shell is not hidden.
              // Opacity is driven INSIDE _PlayerBackground via gradient alpha
              // to avoid a full-screen saveLayer every frame.
              if (!hidden && mediaItem != null)
                RepaintBoundary(
                  child: IgnorePointer(
                    child: _PlayerBackground(
                      wallpaperPath: wallpaper,
                      fallback: theme.colorScheme.surface,
                      coverColor: coverColor,
                      opacity: t.clamp(0.0, 1.0),
                    ),
                  ),
                ),

              // ── minibar strip: gesture area only (no background) ──
              // Hidden when shellHiddenProvider is true (fullscreen video).
              // The MiniPlayer pill floats alone; this strip only provides
              // tap-to-expand and drag gestures.
              if (!hidden)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: PlayerShell.miniBarHeight + bottomInset,
                  child: RepaintBoundary(
                    child: IgnorePointer(
                      ignoring: t >= 0.5,
                      child: Opacity(
                        // The empty pill must stay visible: only fade the
                        // strip while there is a track to morph into.
                        opacity:
                            mediaItem == null ? 1.0 : (1 - 2 * t).clamp(0.0, 1.0),
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          // Tap empty strip area → expand (Lark top_click_mask).
                          // Taps on the child buttons are claimed by them first.
                          // With no track there is nothing to expand into, so
                          // the gesture is disabled and the empty pill's own
                          // "Tap to play" stays the only action.
                          onTap:
                              mediaItem == null ? null : () => _setExpanded(true),
                          onVerticalDragUpdate:
                              mediaItem == null ? null : _onDragUpdate,
                          onVerticalDragEnd:
                              mediaItem == null ? null : _onDragEnd,
                          onVerticalDragCancel:
                              mediaItem == null ? null : _onDragCancel,
                          child: Container(
                            padding: EdgeInsets.only(bottom: bottomInset),
                            // Transparent — no color, border, radius, or shadow.
                            // The MiniPlayer pill provides its own background.
                            child: const MiniPlayer(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              if (!hidden && mediaItem != null) ...[
                // ── the shared morph elements (cover/title/artist) ─────────
                // ONE set of widgets lerped between mini → full → thumb rects
                // (t = expand, p = sub-page open) — painted above the strip
                // background, transparent to input. The inline lyric line
                // below is wrapped in its own GestureDetector so taps pass
                // through the morph layer to it.
                RepaintBoundary(
                  child: IgnorePointer(
                    child: _MorphLayer(
                      screen: screen,
                      t: t,
                      p: pc,
                      bottomInset: bottomInset,
                      item: mediaItem,
                      coverRect: _coverRect(screen, t, p, bottomInset),
                      detailCover: detailCover,
                      detailTitleRect: detailTitleRect,
                      detailArtistRect: detailArtistRect,
                      albumId: albumId,
                      artUrl: artUrl,
                      artFallbackUrl: artFallbackUrl,
                      isPlaying: isPlaying,
                    ),
                  ),
                ),

                // ── Connect status chip (full player only) ──────────────────
                if (connectStatus != null && t > 0.5)
                  Positioned(
                    left: 24,
                    right: 24,
                    top: detailCover.bottom + 12,
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        ignoring: t < 0.5 || pc > 0.05,
                        child: Opacity(
                          opacity: detailChromeOpacity,
                          child: _ConnectStatusChip(
                            kind: connectStatus.kind,
                            hostName: connectStatus.hostName,
                          ),
                        ),
                      ),
                    ),
                ),

                // ── Back to video / more actions (full player only) ─────────
                if (t > 0.5)
                  Positioned(
                    right: 12,
                    top: detailCover.bottom + 12,
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        ignoring: t < 0.5 || pc > 0.05,
                        child: Opacity(
                          opacity: detailChromeOpacity,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (_videoIdForCurrent(mediaItem) != null)
                                IconButton(
                                  key: const ValueKey('back-to-video'),
                                  tooltip: 'Back to video',
                                  onPressed: _goBackToVideo,
                                  icon: const Icon(Icons.videocam),
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              IconButton(
                                key: const ValueKey('track-more'),
                                tooltip: 'Track actions',
                                onPressed: _toggleTrackSheet,
                                icon: const Icon(Icons.more_vert),
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ),

                // ── detail chrome (late, fades in 0.35→0.75) ────────────────
                // Order top→bottom: waveform under the artist, transport
                // under the waveform (heart moved to the end of the title),
                // inline lyrics filling the rest above the bottom strip.
                Positioned(
                  left: 24,
                  right: 24,
                  top: detailWaveTop,
                  child: RepaintBoundary(
                    child: IgnorePointer(
                      ignoring: t < 0.5 || pc > 0.05,
                      child: Opacity(
                        opacity: detailChromeOpacity,
                        child: const _SeekBarBlock(),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: detailControlsTop,
                  child: RepaintBoundary(
                    child: IgnorePointer(
                      ignoring: t < 0.5 || pc > 0.05,
                      child: Opacity(
                        opacity: detailChromeOpacity,
                        child: Center(
                          child: FullControls(
                            isPlaying: isPlaying,
                            isFavorite: currentTrack?.isFavorite ?? false,
                            showFavorite: false,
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
                        ),
                      ),
                    ),
                  ),
                ),
                // Heart at the end of the title block (second line when the
                // title wraps), like the reference player.
                Positioned(
                  left: detailHeartRect.left,
                  top: detailHeartRect.top,
                  width: detailHeartRect.width,
                  height: detailHeartRect.height,
                  child: RepaintBoundary(
                    child: IgnorePointer(
                      ignoring: t < 0.5 || pc > 0.05,
                      child: Opacity(
                        opacity: detailChromeOpacity,
                        child: IconButton(
                          key: const ValueKey('detail-heart'),
                          tooltip: (currentTrack?.isFavorite ?? false)
                              ? 'Remove from favourites'
                              : 'Add to favourites',
                          padding: EdgeInsets.zero,
                          iconSize: 24,
                          color: (currentTrack?.isFavorite ?? false)
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface.withValues(
                                  alpha: 0.75,
                                ),
                          icon: Icon(
                            (currentTrack?.isFavorite ?? false)
                                ? Icons.favorite
                                : Icons.favorite_border,
                          ),
                          onPressed: () {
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
                      ),
                    ),
                  ),
                ),
                // Wide portrait: add a constrained, top-aligned lyric preview
                // below the transport row so the tall empty area shows something
                // useful. Does not affect morph geometry (detailCover/Title/Artist
                // rects unchanged) or phone portrait layout (guarded by isWidePortrait).
                if (isWidePortrait)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: detailLyricsTop,
                    child: IgnorePointer(
                      ignoring: t < 0.5 || pc > 0.05,
                      child: Opacity(
                        opacity: detailChromeOpacity,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 600),
                            child: DetailLyrics(itemId: mediaItem.id),
                          ),
                        ),
                      ),
                    ),
                  ),
                // Lyrics fill the space between the transport and the bottom
                // strip; the tab still opens the full page for offset/editing.
                Positioned(
                  left: 24,
                  right: 24,
                  top: detailLyricsTop,
                  bottom: detailLyricsBottom,
                  child: IgnorePointer(
                    ignoring: t < 0.5 || pc > 0.05,
                    child: Opacity(
                      opacity: detailChromeOpacity,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _openLyrics,
                        child: DetailLyrics(itemId: mediaItem.id),
                      ),
                    ),
                  ),
                ),

                // ── track sheet panel (ellipsis menu) ───────────────────────
                // Slides up from the bottom when the ⋮ menu is opened. Mutualy
                // exclusive with lyrics/queue/eq panels.
                if (t > 0.5)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: screen.height * (1.0 - 0.72 * _trackSheet.value.clamp(0.0, 1.0)),
                    bottom: bottomInset,
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        ignoring: _trackSheet.value < 0.05,
                        child: Opacity(
                          opacity: _trackSheet.value.clamp(0.0, 1.0),
                          child: _TrackSheetPanel(
                            item: mediaItem,
                            onClose: () => _trackSheet.reverse(),
                            onBackToVideo: _videoIdForCurrent(mediaItem) != null
                                ? _goBackToVideo
                                : null,
                          ),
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
                  child: RepaintBoundary(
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
                ),

                // Landscape full player: a dedicated two-column stage. It
                // crossfades over the portrait morph using the same t, so
                // rotation while expanded lands on a complete layout rather
                // than stretching the 720-wide reference geometry.
                if (landscape && t > 0.01)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        ignoring: t < 0.5,
                        child: Opacity(
                          opacity: t.clamp(0.0, 1.0),
                          child: ColoredBox(
                            color: theme.colorScheme.surface,
                            child: SafeArea(
                              child: _LandscapePlayer(
                                item: mediaItem,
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
                      onVerticalDragCancel: _onDragCancel,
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
                  child: RepaintBoundary(
                    child: SlideTransition(
                      position:
                          Tween<Offset>(
                            begin: const Offset(0, 1),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(parent: _queue, curve: _panelCurve),
                          ),
                      child: QueuePanel(
                        currentId: mediaItem.id,
                        onSelect: (index) =>
                            ref.read(audioHandlerProvider).skipToQueueItem(index),
                        onDismiss: () => _queue.reverse(),
                      ),
                    ),
                  ),
                ),

                // ── lyrics page (same slide + geometry, `show_lyrics`) ──────
                Positioned(
                  left: 0,
                  right: 0,
                  top: panelTop,
                  bottom: 0,
                  child: RepaintBoundary(
                    child: SlideTransition(
                      position:
                          Tween<Offset>(
                            begin: const Offset(0, 1),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(parent: _lyrics, curve: _panelCurve),
                          ),
                      child: LyricsPage(
                        itemId: mediaItem.id,
                        onDismiss: () => _lyrics.reverse(),
                      ),
                    ),
                  ),
                ),

                // ── equalizer page (M6, dump `11_player_eq`) ────────────────
                Positioned(
                  left: 0,
                  right: 0,
                  top: panelTop,
                  bottom: 0,
                  child: RepaintBoundary(
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 1),
                        end: Offset.zero,
                      ).animate(CurvedAnimation(parent: _eq, curve: _panelCurve)),
                      child: EqPanel(onDismiss: () => _eq.reverse()),
                    ),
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
/// Full-player backdrop.
///
/// Priority: a user wallpaper (with a readability scrim) if set, otherwise a
/// soft gradient built from the playing cover's dominant color, otherwise the
/// plain theme surface. Colors cross-fade when the track changes so the
/// backdrop never snaps.
///
/// The `opacity` parameter drives the gradient alpha internally so the caller
/// does NOT need to wrap this in an Opacity widget (which would force a
/// full-screen saveLayer every frame during the expand animation).
class _PlayerBackground extends StatelessWidget {
  const _PlayerBackground({
    required this.wallpaperPath,
    required this.fallback,
    this.coverColor,
    this.opacity = 1.0,
  });

  final String? wallpaperPath;
  final Color fallback;
  final Color? coverColor;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final path = wallpaperPath;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tint = coverColor;
    final o = opacity.clamp(0.0, 1.0);

    if (path != null && path.isNotEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            // Only the wallpaper image needs opacity; the scrim gradient
            // already bakes alpha into its colors.
            opacity: o,
            child: Image.file(
              File(path),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => ColoredBox(color: fallback),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: dark
                    ? [
                        Colors.black.withValues(alpha: 0.55 * o),
                        fallback.withValues(alpha: 0.76 * o),
                        fallback.withValues(alpha: o),
                      ]
                    : [
                        fallback.withValues(alpha: 0.58 * o),
                        fallback.withValues(alpha: 0.88 * o),
                        fallback.withValues(alpha: o),
                      ],
              ),
            ),
          ),
        ],
      );
    }

    // No wallpaper: tint from the cover art. The top stays fairly saturated,
    // the middle blends toward the surface, and the bottom is the plain
    // surface so controls and the minibar keep their familiar contrast.
    final top = tint == null
        ? fallback
        : dark
            ? Color.lerp(tint, Colors.black, 0.35)!
            : Color.lerp(tint, Colors.white, 0.30)!;
    final mid = tint == null
        ? fallback
        : dark
            ? Color.lerp(tint, fallback, 0.62)!
            : Color.lerp(tint, fallback, 0.72)!;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            top.withValues(alpha: o),
            mid.withValues(alpha: o),
            fallback.withValues(alpha: o),
          ],
          stops: const [0, 0.55, 1],
        ),
      ),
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
                    // Fill the tall empty area under the controls with the
                    // lyric preview (same source as the phone portrait layout).
                    const SizedBox(height: 8),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: DetailLyrics(itemId: item.id),
                        ),
                      ),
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

/// Connect status chip shown in the full player when a PC session is active.
class _ConnectStatusChip extends StatelessWidget {
  const _ConnectStatusChip({
    required this.kind,
    this.hostName,
  });

  final ConnectNowPlayingKind kind;
  final String? hostName;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final playingOnPc = kind == ConnectNowPlayingKind.playingOnPc;
    final label = playingOnPc
        ? 'Playing on PC${hostName != null && hostName!.isNotEmpty ? ' · $hostName' : ''}'
        : 'Connected to PC${hostName != null && hostName!.isNotEmpty ? ' · $hostName' : ''}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: cs.onSurface.withValues(alpha: 0.15),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            playingOnPc ? Icons.computer : Icons.laptop,
            size: 16,
            color: cs.onSurface.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: cs.onSurface.withValues(alpha: 0.8)),
          ),
        ],
      ),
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

/// Track sheet opened from the full player's ⋮ menu. Shows the current track's
/// header plus actions adapted to Spotilark's capabilities (local vs online).
class _TrackSheetPanel extends ConsumerWidget {
  const _TrackSheetPanel({
    required this.item,
    required this.onClose,
    this.onBackToVideo,
  });

  final MediaItem? item;
  final VoidCallback onClose;
  final VoidCallback? onBackToVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final videoId = item?.extras?['videoId'];
    final isOnline = videoId is String && videoId.isNotEmpty;
    final rawAlbumId = item?.extras?['albumId'];
    final albumId = rawAlbumId is int ? rawAlbumId : null;
    final rawArtUrl = item?.extras?['artUrl'];
    final artUrl = rawArtUrl is String && rawArtUrl.isNotEmpty
        ? rawArtUrl
        : item?.artUri?.toString();

    final trackArtist = item?.artist;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Drag handle
        Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(top: 10, bottom: 8),
          decoration: BoxDecoration(
            color: cs.onSurface.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        // Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AlbumArt(
                  albumId: albumId,
                  imageUrl: artUrl,
                  size: 56,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item?.title ?? 'Unknown',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (trackArtist != null && trackArtist.isNotEmpty)
                      Text(
                        trackArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        // Actions
        ..._buildActions(context, ref, theme, accent, isOnline, onClose),
        const SizedBox(height: 8),
      ],
    );
  }

  List<Widget> _buildActions(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    Color accent,
    bool isOnline,
    VoidCallback onClose,
  ) {
    final actions = <Widget>[];

    if (onBackToVideo != null) {
      actions.add(_SheetAction(
        icon: Icons.videocam,
        label: 'Back to video',
        onTap: () {
          onClose();
          onBackToVideo!();
        },
      ));
    }

    actions.add(_SheetAction(
      icon: Icons.playlist_add,
      label: 'Add to playlist',
      onTap: () {
        onClose();
        // Add to playlist - minimal implementation
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add to playlist coming soon')),
        );
      },
    ));

    actions.add(_SheetAction(
      icon: Icons.share,
      label: 'Share',
      onTap: () async {
        onClose();
        if (item != null) {
          await ref.read(fileChannelProvider).shareText(
            subject: item!.title,
            text: '${item!.title} ${item!.artist != null ? '– ${item!.artist}' : ''}',
          );
        }
      },
    ));

    actions.add(_SheetAction(
      icon: Icons.speed,
      label: 'Playback speed',
      onTap: () {
        onClose();
        _cycleSpeed(context, ref, ref.read(playbackSpeedProvider));
      },
    ));

    actions.add(_SheetAction(
      icon: Icons.timer,
      label: 'Sleep timer',
      onTap: () {
        onClose();
        // Sleep timer - minimal
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sleep timer coming soon')),
        );
      },
    ));

    actions.add(_SheetAction(
      icon: Icons.battery_saver,
      label: 'Power saving mode',
      onTap: () {
        onClose();
        // Power saving mode - minimal
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Power saving mode coming soon')),
        );
      },
    ));

    if (!isOnline) {
      actions.add(_SheetAction(
        icon: Icons.visibility_off,
        label: 'Hide from library',
        onTap: () {
          onClose();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Hide coming soon')),
          );
        },
        color: theme.colorScheme.error,
      ));
      actions.add(_SheetAction(
        icon: Icons.delete,
        label: 'Delete',
        onTap: () {
          onClose();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Delete coming soon')),
          );
        },
        color: theme.colorScheme.error,
      ));
    }

    return actions;
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final actionColor = color ?? cs.onSurface;
    return ListTile(
      leading: Icon(icon, color: actionColor, size: 22),
      title: Text(label, style: TextStyle(color: actionColor)),
      onTap: onTap,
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

/// The cover/title/artist morph — one instance, rects lerped by t (expand)
/// then p (sub-page open → top-left thumb + header byline, dump states).
///
/// Also owns the play/pause cover scale (0.90 ↔ 1.00, 300 ms, the scene's
/// `pause_anim`/`play_anim`). The `isPlaying` value is passed in so this
/// widget does NOT watch any providers — it is a pure geometry+text widget
/// rebuilt only by the parent AnimatedBuilder, avoiding provider subscriptions
/// per frame.
///
/// PERFORMANCE FIX: All text and cover widgets are built ONCE with stable
/// sizes/styles, then animated purely via transforms/position. No per-frame
/// TextPainter layout, no AlbumArt reconstruction, no fontSize lerp.
class _MorphLayer extends StatelessWidget {
  const _MorphLayer({
    required this.screen,
    required this.t,
    required this.p,
    required this.bottomInset,
    required this.item,
    required this.coverRect,
    required this.detailCover,
    required this.detailTitleRect,
    required this.detailArtistRect,
    required this.albumId,
    required this.artUrl,
    required this.artFallbackUrl,
    required this.isPlaying,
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

  /// Fixed portrait detail rects from the shell's single layout source.
  final Rect detailTitleRect;
  final Rect detailArtistRect;

  final int? albumId;
  final String? artUrl;
  final String? artFallbackUrl;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // When collapsed (t == 0), MiniPlayer owns the minibar. Only render the
    // morph layer while expanding or expanded — otherwise cover + title render
    // twice (once in MiniPlayer, once here).
    if (t <= 0.0) return const SizedBox.shrink();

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

    // Detail rects come from the shell's layout source; the morph only needs
    // to know whether the title wrapped so it can keep two lines.
    final detailTitleTwoLines = detailTitleRect.height > 30;

    final headerTitleRect = Rect.fromLTWH(
      headerLeft,
      screen.height * _PlayerShellState._titleTopRatio,
      headerWidth,
      20,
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

    final coverSize = detailCover.width; // full size (~screen.width - 96, max 320)
    final coverArt = AlbumArt(
      albumId: albumId,
      imageUrl: artUrl,
      imageFallbackUrl: artFallbackUrl,
      size: coverSize,
      // Fixed radius: morphing it per frame would need a clip layer.
      borderRadius: BorderRadius.circular(16),
    );

    // Title/Artist: build ONCE with stable styles (detail size), animate via
    // transform + position. This avoids per-frame TextPainter layout.
    final titleStyle = (theme.textTheme.titleMedium ?? const TextStyle())
        .copyWith(fontSize: 20, fontWeight: FontWeight.w600);
    final artistStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 14,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
    ) ?? const TextStyle(fontSize: 14);

    // Text widgets built once, reused via child of transform.
    final titleText = Text(
      item.title,
      maxLines: detailTitleTwoLines ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: detailTitleTwoLines ? TextAlign.center : TextAlign.start,
      style: titleStyle,
    );
    final artistText = Text(
      item.artist ?? '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: artistStyle,
    );

    // Mini title/artist are owned by MiniPlayer at rest; this layer only
    // renders while the shell is expanding, so plain text is enough here.

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Cover: laid out at the fixed detail rect, mapped to coverRect.
        Positioned.fromRect(
          rect: detailCover,
          child: RepaintBoundary(
            child: Transform(
              alignment: Alignment.topLeft,
              transform: _rectMap(detailCover, coverRect),
              child: AnimatedScale(
                scale: isPlaying ? 1.0 : 0.90,
                duration: const Duration(milliseconds: 300),
                curve: const Cubic(0.2, 0, 0.4, 1),
                child: coverArt,
              ),
            ),
          ),
        ),

        // Title: laid out at the fixed detail rect, mapped to titleRect.
        // RepaintBoundary inside Positioned to avoid ParentDataWidget errors.
        Positioned.fromRect(
          rect: detailTitleRect,
          child: RepaintBoundary(
            child: Transform(
              alignment: Alignment.topLeft,
              transform: _rectMap(detailTitleRect, titleRect),
              child: titleText,
            ),
          ),
        ),

        // Artist: laid out at the fixed detail rect, mapped to artistRect.
        Positioned.fromRect(
          rect: detailArtistRect,
          child: RepaintBoundary(
            child: Transform(
              alignment: Alignment.topLeft,
              transform: _rectMap(detailArtistRect, artistRect),
              child: artistText,
            ),
          ),
        ),
      ],
    );
  }

  /// Maps child-local coordinates (relative to [src]'s top-left) to [dst].
  /// [Positioned.fromRect] positions the child at [src]'s offset in the parent,
  /// so this transform only needs to scale about the child's top-left and
  /// translate by the dst−src offset — no double‑counting of the src offset.
  /// Identity when src is empty or has zero width.
  static Matrix4 _rectMap(Rect src, Rect dst) {
    if (src.isEmpty || dst.isEmpty || src.width <= 0) {
      return Matrix4.identity();
    }
    final scale = dst.width / src.width;
    final dx = dst.left - src.left;
    final dy = dst.top - src.top;
    // Manual matrix construction to avoid deprecated translate/scale and
    // Vector3 import issues. Column-major: [0,4,8,12] = [x,y,z,w] axes.
    final m = Matrix4.identity();
    m[0] = scale; // m11
    m[5] = scale; // m22
    m[12] = dx; // m14 (translate x)
    m[13] = dy; // m24 (translate y)
    return m;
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

/// Whether the player shell should hide its mini-player pill on the route at
/// [location].
///
/// Returns `true` for settings/utility pages (settings and all of its nested
/// sub-routes, Identify, and the playlist "add songs" page) and `false`
/// (pill shown) for home/library/playlist/content routes, including when the
/// location is empty or unknown.
bool shouldHidePlayerShellForLocation(String location) {
  if (location.isEmpty) return false;

  final path = Uri.tryParse(location)?.path ?? location;
  if (path == '/settings' || path.startsWith('/settings/')) return true;
  if (path == '/identify') return true;
  if (path == '/playlist/add') return true;
  if (path.startsWith('/playlist/') && path.endsWith('/add')) return true;
  return false;
}

