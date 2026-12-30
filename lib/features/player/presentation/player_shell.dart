import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/platform/system_providers.dart';
import '../../../core/ui/app_toast.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../connect/presentation/connect_now_playing_status.dart';
import '../../library/data/library_providers.dart';
import '../../library/data/online_favorites.dart';
import '../../library/presentation/group_tracks_screen.dart';
import '../../lyrics/lrc_parser.dart';
import '../../lyrics/lyrics_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../library/presentation/widgets/cover_color.dart';
import '../../onboarding/data/onboarding_providers.dart';
import '../../video/presentation/video_player_screen.dart';
import 'widgets/add_to_playlist.dart';
import 'widgets/ambient_mode.dart';
import 'widgets/eq_panel.dart';
import 'widgets/lyrics_page.dart';
import 'widgets/mini_player.dart';
import 'widgets/now_playing_portrait.dart';
import 'widgets/now_playing_vinyl.dart';
import 'widgets/player_seek_bar.dart';
import 'widgets/queue_panel.dart';
import 'widgets/track_waveform.dart';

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
///   now-playing redesign lives in now_playing_*.dart widgets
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

  /// Extra clearance below the minibar pill on desktop platforms so it floats
  /// visibly above the window's bottom edge instead of hugging it.
  static const double desktopMiniBarLift = 12;

  // The desktop waveform pill is taller (transport above waveform) and grows
  // the strip by the difference between the two pill body heights.

  /// Width (dp) of the desktop right-side now-playing panel. Clamped against
  /// the window width in the shell so narrow windows never lose all content.
  static const double desktopNowPlayingPanelWidth = 420;

  /// Gap (dp) between the floating desktop panel and the window edges / pill.
  static const double desktopNowPlayingPanelMargin = 12;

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

  /// Previous volume before mute, used to restore on unmute.
  double _previousVolume = 1.0;

  /// Track sheet slide (0 = closed, 1 = open). Mutualy exclusive with other
  /// sub-pages — opening it closes lyrics/queue/eq.
  late final AnimationController _trackSheet;

  /// Desktop right-side now-playing panel slide (0 = closed, 1 = open).
  /// Toggled from the desktop mini-player pill; independent from `_t`, which
  /// zooms the panel into the full-screen landscape player.
  late final AnimationController _sidePanel;

  /// Inline lyrics preview on the now-playing screen. UI-only preference: no
  /// persisted setting exists for this redesign yet, so it lasts the session.
  bool _showInlineLyrics = true;

  /// Sub-page action requested from the desktop panel (queue / EQ / lyrics /
  /// track sheet). Runs once the zoom expansion crosses the midpoint, when the
  /// full-screen shell and its panels are actually mounted.
  VoidCallback? _pendingFromPanel;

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
    _sidePanel = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 240),
    );
    _t.addListener(_onExpandTick);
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
    _sidePanel.dispose();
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
      for (final panel in [_queue, _lyrics, _eq, _trackSheet]) {
        if (panel.value > 0 && panel.value < 1) panel.reverse();
      }
      if (_sidePanel.value > 0 && _sidePanel.value < 1) {
        if (ref.read(desktopNowPlayingPanelProvider)) {
          _sidePanel.forward();
        } else {
          _sidePanel.reverse();
        }
      }
      // Lyrics/queue/equalizer/track-sheet panels are the only things that can
      // sit above the shell; if one is fully open it stays open.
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
    if (ref.read(ambientModeOpenProvider)) {
      ref.read(ambientModeOpenProvider.notifier).close();
      return true;
    }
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
    if (ref.read(desktopNowPlayingPanelProvider)) {
      ref.read(desktopNowPlayingPanelProvider.notifier).close();
      return true;
    }
    return false;
  }

  /// Collapse the desktop right-side panel (its own down-chevron and the pill
  /// toggle both land here through the provider).
  void _closeDesktopPanel() {
    ref.read(desktopNowPlayingPanelProvider.notifier).close();
  }

  /// Zoom the right-side panel into the full-screen landscape player. The
  /// panel stays open underneath, so collapsing the full player reveals it.
  void _zoomFromPanel() => _setExpanded(true);

  /// Sub-pages (queue / EQ / lyrics / track sheet) live on the expanded shell;
  /// opening one from the right-side panel zooms the full player first, and
  /// [_onExpandTick] starts the page once `_t` passes the mount midpoint so it
  /// never pops in mid-slide.
  void _openFromPanel(VoidCallback action) {
    if (ref.read(mediaItemProvider).value == null) return;
    _pendingFromPanel = action;
    _setExpanded(true);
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

  void _onExpandTick() {
    final action = _pendingFromPanel;
    if (action == null || _t.value <= 0.5) return;
    _pendingFromPanel = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _expanded) action();
    });
  }

  void _setExpanded(bool expand) {
    // Without a track there is nothing to show at detail size: expanding
    // would fade the mini pill to 0 (minibar opacity is 1-2t) and leave an
    // invisible full-screen shell. Collapsing is always allowed.
    if (expand && ref.read(mediaItemProvider).value == null) return;
    if (!expand) {
      _pendingFromPanel = null;
      _queue.reverse();
      _lyrics.reverse();
      _eq.reverse();
      _trackSheet.reverse();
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
      _trackSheet.reverse();
      _queue.forward();
    }
  }

  void _openLyrics() {
    if (_lyricsOpen) return;
    _queue.reverse();
    _eq.reverse();
    _trackSheet.reverse();
    _lyrics.forward();
  }

  void _toggleEq() {
    if (_eqOpen) {
      _eq.reverse();
    } else {
      _queue.reverse();
      _lyrics.reverse();
      _trackSheet.reverse();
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
    final navigator = ref
        .read(appRouterProvider)
        .routerDelegate
        .navigatorKey
        .currentState;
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

  /// Collapse the full player and open the current artist's tracks screen.
  /// Mirrors [_goBackToVideo]: the shell drops first so the pushed screen is
  /// not covered by the expanded player.
  Future<void> _openArtistForCurrent() async {
    final item = ref.read(mediaItemProvider).value;
    final artist = item?.artist?.trim() ?? '';
    if (artist.isEmpty) return;
    _setExpanded(false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!mounted) return;
    final navigator = ref
        .read(appRouterProvider)
        .routerDelegate
        .navigatorKey
        .currentState;
    if (navigator == null) return;
    navigator.push(
      MaterialPageRoute(
        builder: (_) =>
            GroupTracksScreen(title: artist, query: ArtistTracks(artist)),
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

  // ── geometry (sub-page compact header) ──────────────────────────────────

  // Sub-page geometry from the on-device dumps (evidence/dumps/10_detail,
  // 11_eq, 12_lyrics, 13_queue): px ÷ 1.75 = dp on the 720-wide reference
  // phone; y positions are ratios of the dump window (0..1422), which equals
  // the Flutter view on that device. Verified on device at M6 hand-off.
  static const double _panelTopRatio = 0.1561; // 222 px
  static const double _thumbTopRatio = 0.0577; // 82 px
  static const double _titleTopRatio = 0.0605; // 86 px
  static const double _artistTopRatio = 0.0851; // 121 px
  static const double _seekTopRatio = 0.1097; // 156 px
  static const double _playTopRatio = 0.0415; // 59 px

  /// The compact-header cover thumb: 112 px ÷ 1.75 = 64 dp at x = 28 ÷ 1.75.
  static const double _thumbSide = 64;
  static const double _thumbLeft = 16;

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
          if (event is! KeyDownEvent) return;
          final key = event.logicalKey;
          final handler = ref.read(audioHandlerProvider);
          final playing = ref.read(isPlayingProvider);

          switch (key) {
            case LogicalKeyboardKey.escape:
              if (_trackSheetOpen) {
                _trackSheet.reverse();
              } else if (_lyricsOpen) {
                _lyrics.reverse();
              } else if (_queueOpen) {
                _queue.reverse();
              } else if (_eqOpen) {
                _eq.reverse();
              } else if (_expanded) {
                _setExpanded(false);
              } else if (ref.read(desktopNowPlayingPanelProvider)) {
                ref.read(desktopNowPlayingPanelProvider.notifier).close();
              }
              break;
            case LogicalKeyboardKey.space:
              playing ? handler.pause() : handler.play();
              break;
            case LogicalKeyboardKey.arrowRight:
            case LogicalKeyboardKey.keyN:
              handler.skipToNext();
              break;
            case LogicalKeyboardKey.arrowLeft:
            case LogicalKeyboardKey.keyP:
              handler.skipToPrevious();
              break;
            case LogicalKeyboardKey.arrowUp:
              final newVol = (handler.volume + 0.1).clamp(0.0, 1.0);
              handler.setVolume(newVol);
              break;
            case LogicalKeyboardKey.arrowDown:
              final newVol = (handler.volume - 0.1).clamp(0.0, 1.0);
              handler.setVolume(newVol);
              break;
            case LogicalKeyboardKey.keyM:
              if (handler.volume > 0.0) {
                _previousVolume = handler.volume;
                handler.setVolume(0.0);
              } else {
                handler.setVolume(_previousVolume);
              }
              break;
            default:
              break;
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
    final speed = ref.watch(playbackSpeedProvider);
    final currentTrack = ref.watch(currentTrackProvider).value;
    final track = currentTrack;
    final onlineTrack = mediaItem == null
        ? null
        : onlineTrackFromMediaItem(mediaItem);
    final onlineFavorites = onlineTrack == null
        ? const <OnlineFavorite>[]
        : ref.watch(onlineFavoritesProvider);
    final onlineIsFavorite =
        onlineTrack != null &&
        containsOnlineFavorite(onlineFavorites, onlineTrack.videoId);
    final isFavorite = track?.isFavorite ?? onlineIsFavorite;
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
    final artFallbackUrl = rawArtFallback is String && rawArtFallback.isNotEmpty
        ? rawArtFallback
        : null;
    final coverColor = albumId == null
        ? null
        : ref.watch(coverColorProvider(albumId)).value;
    final bottomInset = mq.viewPadding.bottom;
    final screen = mq.size;
    final landscape =
        mq.orientation == Orientation.landscape || screen.width > screen.height;
    // Desktop pill floats a little higher off the window edge; its extra
    // height is also reserved above so list content still clears the pill.
    final isDesktopPill = ref.watch(miniPlayerDesktopProvider);
    final miniBarLift = isDesktopPill ? PlayerShell.desktopMiniBarLift : 0.0;
    // The empty pill keeps the standard height; only a loaded track uses the
    // taller stacked desktop pill. Reserve strip space to match so the pill
    // never gets squeezed or drifts vertically.
    final miniBarPillHeight = mediaItem == null
        ? kMiniPlayerPillHeight
        : miniPlayerPillHeight(
            isDesktop: isDesktopPill,
            screenWidth: screen.width,
          );
    final miniBarHeight =
        miniBarPillHeight + kMiniPlayerPillVerticalPadding * 2;
    final miniBarTotalHeight = miniBarHeight + miniBarLift;
    final desktopPanelOpen = ref.watch(desktopNowPlayingPanelProvider);
    final ambientOpen = ref.watch(ambientModeOpenProvider);

    // Now-playing redesign palette: the mockup's lavender seed, scoped to the
    // expanded player so the rest of the app keeps the user's accent choice.
    final nowPlayingTheme = Theme.of(context).copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF4B3380),
        brightness: theme.brightness,
      ),
    );

    // The expanded player content is built here, outside the AnimatedBuilder
    // closure, so its own provider watches (position ticker, lyrics) don't
    // rebuild the shell animation tree and animation ticks don't rebuild it.
    final videoId = _videoIdForCurrent(mediaItem);
    final showPanel = !hidden && mediaItem != null && isDesktopPill;
    final rawPanelWidth = (screen.width * 0.36)
        .clamp(320.0, PlayerShell.desktopNowPlayingPanelWidth)
        .toDouble();
    final panelWidth = showPanel
        ? (rawPanelWidth > screen.width * 0.9
              ? screen.width * 0.9
              : rawPanelWidth)
        : 0.0;
    void toggleFavorite() {
      if (track != null) {
        ref
            .read(libraryRepositoryProvider)
            .setTrackFavorite(track.id, favorite: !track.isFavorite);
        return;
      }
      if (onlineTrack == null) return;
      ref
          .read(onlineFavoritesProvider.notifier)
          .setFavorite(onlineTrack, favorite: !onlineIsFavorite);
    }

    void toggleInlineLyrics() =>
        setState(() => _showInlineLyrics = !_showInlineLyrics);

    Widget? desktopPanelChild;
    if (showPanel) {
      // Cover-tinted floating surface — same base/blend as the mini pill so
      // the panel reads as a sibling of the other floating cards.
      final panelBase = theme.brightness == Brightness.dark
          ? const Color(0xFF2A2A2A)
          : const Color(0xFFF5F5F5);
      final panelSurface = coverColor == null
          ? panelBase
          : (theme.brightness == Brightness.dark
                ? Color.lerp(coverColor, panelBase, 0.55)!
                : Color.lerp(coverColor, panelBase, 0.78)!);
      desktopPanelChild = Theme(
        data: nowPlayingTheme,
        child: AnimatedContainer(
          key: const ValueKey('desktop-now-playing-panel'),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: panelSurface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: nowPlayingTheme.colorScheme.onSurface.withValues(
                alpha: 0.12,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.45 : 0.18,
                ),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: RepaintBoundary(
            child: Material(
              type: MaterialType.transparency,
              child: _NowPlayingHost(
                item: mediaItem,
                albumId: albumId,
                artUrl: artUrl,
                artFallbackUrl: artFallbackUrl,
                isPlaying: isPlaying,
                isFavorite: isFavorite,
                speed: speed,
                showLyrics: _showInlineLyrics,
                forcePortrait: true,
                onZoom: _zoomFromPanel,
                onPlayPause: _togglePlayPause,
                onFavorite: (track == null && onlineTrack == null)
                    ? null
                    : toggleFavorite,
                onCollapse: _closeDesktopPanel,
                onMore: () => _openFromPanel(_toggleTrackSheet),
                onToggleLyrics: toggleInlineLyrics,
                onOpenLyrics: () => _openFromPanel(_openLyrics),
                onEqualizer: () => _openFromPanel(_toggleEq),
                onQueue: () => _openFromPanel(_toggleQueue),
              ),
            ),
          ),
        ),
      );
    }

    Widget? nowPlayingChild;
    if (!hidden && mediaItem != null) {
      nowPlayingChild = Theme(
        data: nowPlayingTheme,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _NowPlayingHost(
              item: mediaItem,
              albumId: albumId,
              artUrl: artUrl,
              artFallbackUrl: artFallbackUrl,
              isPlaying: isPlaying,
              isFavorite: isFavorite,
              speed: speed,
              showLyrics: _showInlineLyrics,
              onPlayPause: _togglePlayPause,
              onFavorite: (track == null && onlineTrack == null)
                  ? null
                  : toggleFavorite,
              onCollapse: () => _setExpanded(false),
              onMore: _toggleTrackSheet,
              onToggleLyrics: toggleInlineLyrics,
              onOpenLyrics: _openLyrics,
              onEqualizer: _toggleEq,
              onQueue: _toggleQueue,
              onMoreAboutArtist: _openArtistForCurrent,
            ),

            // Connect status chip (full player only).
            if (connectStatus != null)
              Positioned(
                left: (landscape ? 16 : 64) + mq.padding.left,
                right: (landscape ? 140 : 64) + mq.padding.right,
                top: mq.padding.top + 8,
                child: Align(
                  alignment: landscape
                      ? Alignment.centerLeft
                      : Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _ConnectStatusChip(
                      kind: connectStatus.kind,
                      hostName: connectStatus.hostName,
                    ),
                  ),
                ),
              ),

            // Portrait has its own collapse + More buttons in the new layout;
            // landscape's vinyl layout exposes collapse, so the track actions
            // and back-to-video buttons float immediately to its left.
            if (landscape) ...[
              if (videoId != null)
                Positioned(
                  top: mq.padding.top + 24,
                  right: mq.padding.right + 32 + 96,
                  child: IconButton(
                    key: const ValueKey('back-to-video'),
                    tooltip: 'Back to video',
                    onPressed: _goBackToVideo,
                    icon: const Icon(Icons.videocam),
                    color: nowPlayingTheme.colorScheme.onSurface,
                  ),
                ),
              Positioned(
                top: mq.padding.top + 24,
                right: mq.padding.right + 32 + 48,
                child: IconButton(
                  key: const ValueKey('track-more'),
                  tooltip: 'Track actions',
                  onPressed: _toggleTrackSheet,
                  icon: const Icon(Icons.more_vert),
                  color: nowPlayingTheme.colorScheme.onSurface,
                ),
              ),
            ] else if (videoId != null)
              Positioned(
                top: mq.padding.top + 4,
                right: mq.padding.right + 20 + 48,
                child: IconButton(
                  key: const ValueKey('back-to-video'),
                  tooltip: 'Back to video',
                  onPressed: _goBackToVideo,
                  icon: const Icon(Icons.videocam),
                  color: nowPlayingTheme.colorScheme.onSurface,
                ),
              ),
          ],
        ),
      );
    }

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

    // Desktop right-side now-playing panel: the pill toggle flips the
    // provider and this drives the slide controller. Closing the track closes
    // the panel too; the collapsed panel unmounts after its reverse finishes.
    ref.listen<bool>(desktopNowPlayingPanelProvider, (_, open) {
      if (!isDesktopPill) return;
      if (open) {
        if (ref.read(mediaItemProvider).value == null) {
          ref.read(desktopNowPlayingPanelProvider.notifier).close();
          return;
        }
        _sidePanel.forward();
      } else {
        _sidePanel.reverse();
      }
    });

    // The panel is hidden on utility routes / fullscreen video. Close it so a
    // stale open flag can never swallow a back press or pop back open later.
    if (hidden && desktopPanelOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(desktopNowPlayingPanelProvider.notifier).close();
        }
      });
    }

    // If the queue empties while the shell is open (stream ends, library
    // cleared, …) drop back to the mini pill instead of staying on a blank
    // full-screen panel.
    ref.listen(mediaItemProvider, (_, next) {
      if (next.value == null) {
        if (_t.value > 0) _setExpanded(false);
        if (ref.read(desktopNowPlayingPanelProvider)) {
          ref.read(desktopNowPlayingPanelProvider.notifier).close();
        }
        if (ref.read(ambientModeOpenProvider)) {
          ref.read(ambientModeOpenProvider.notifier).close();
        }
      }
    });

    // Pre-build the static app content (Navigator) so it's NEVER rebuilt
    // during the expand/collapse animation. The AnimatedBuilder will only
    // rebuild its `builder` closure; the `child` is reused as-is.
    //
    // The inner AnimatedBuilder reserves the right-side panel's width from the
    // route content as it opens, so the docked panel pushes content instead of
    // covering it. Its child is always `widget.child`, keeping the Navigator
    // element at a stable position for every platform/state.
    final appContent = MediaQuery(
      data: mq.copyWith(
        padding: mq.padding.copyWith(
          bottom: mq.viewPadding.bottom + (hidden ? 0.0 : miniBarTotalHeight),
        ),
      ),
      child: AnimatedBuilder(
        animation: _sidePanel,
        child: widget.child,
        builder: (context, child) {
          final side = showPanel
              ? Curves.easeOutCubic.transform(_sidePanel.value.clamp(0.0, 1.0))
              : 0.0;
          return Padding(
            padding: EdgeInsets.only(
              right:
                  (panelWidth + PlayerShell.desktopNowPlayingPanelMargin) *
                  side,
            ),
            child: child,
          );
        },
      ),
    );

    return AnimatedBuilder(
      animation: Listenable.merge([
        _t,
        _queue,
        _lyrics,
        _eq,
        _trackSheet,
        _sidePanel,
      ]),
      child: appContent,
      builder: (context, child) {
        final t = _t.value;
        final p = _p;
        final side = Curves.easeOutCubic.transform(
          _sidePanel.value.clamp(0.0, 1.0),
        );
        // Curved sub-page progress — matches the SlideTransition's curve so
        // header fades land with the panel arrival, not before it.
        final pc = _panelCurve.transform(p.clamp(0.0, 1.0));
        final screen = mq.size;
        // Landscape detail pages start at the top: the compact portrait
        // header (cover thumb + thin seek) has no room in a short viewport,
        // and every panel already owns a dismiss handle.
        final panelTop = landscape
            ? mq.viewPadding.top
            : screen.height * _panelTopRatio;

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
          canGoBack:
              ambientOpen ||
              _lyricsOpen ||
              _eqOpen ||
              _queueOpen ||
              _trackSheetOpen ||
              _expanded ||
              (isDesktopPill && !hidden && desktopPanelOpen),
          onBack: _handleBack,
          child: Material(
            // Opaque app background: the floating desktop panel reserves a
            // strip on the right and has rounded, inset margins; without a
            // backdrop here the window's clear (black) colour shows through
            // around the panel instead of the app's surface colour.
            color: theme.scaffoldBackgroundColor,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // ── app content ──────────────────────────────────────────────
                // STATIC structure: the child must stay at the same element
                // position whether or not a track exists / the shell is hidden.
                // The Navigator subtree is passed as AnimatedBuilder.child and
                // is NEVER rebuilt during the animation.
                //
                // The blocking IgnorePointer must live inside this builder so
                // its `ignoring` follows `t` live. Built outside (as part of
                // appContent), it captured a stale value: a shell rebuild while
                // expanded (track change, play/pause) set it to true, and
                // collapsing never rebuilt it — leaving the whole app dead
                // except the shell's own pill/now-playing layers.
                IgnorePointer(ignoring: !hidden && t > 0.05, child: child),

                // ── desktop right-side now-playing panel ───────────────────
                // The mobile now-playing layout docked on the right; toggled
                // from the pill, slides in while the content reserves its
                // width. Sits below the full-screen layer/background so the
                // panel's zoom button can expand over it.
                if (showPanel &&
                    desktopPanelChild != null &&
                    side > 0.001 &&
                    t < 0.5)
                  Positioned(
                    top:
                        mq.padding.top +
                        PlayerShell.desktopNowPlayingPanelMargin,
                    bottom:
                        bottomInset +
                        miniBarTotalHeight +
                        PlayerShell.desktopNowPlayingPanelMargin,
                    right: PlayerShell.desktopNowPlayingPanelMargin,
                    width: panelWidth,
                    child: IgnorePointer(
                      ignoring: side < 0.05 || t > 0.01,
                      child: FractionalTranslation(
                        translation: Offset(1 - side, 0),
                        child: desktopPanelChild,
                      ),
                    ),
                  ),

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
                    height: miniBarTotalHeight + bottomInset,
                    child: RepaintBoundary(
                      child: IgnorePointer(
                        ignoring: t >= 0.5,
                        child: Opacity(
                          // The empty pill must stay visible: only fade the
                          // strip while there is a track to morph into.
                          opacity: mediaItem == null
                              ? 1.0
                              : (1 - 2 * t).clamp(0.0, 1.0),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            // Tap empty strip area → expand (Lark top_click_mask).
                            // Taps on the child buttons are claimed by them first.
                            // With no track there is nothing to expand into, so
                            // the gesture is disabled and the empty pill's own
                            // "Tap to play" stays the only action.
                            //
                            // Desktop enters the player through the pill's
                            // panel toggle → right-side panel → panel zoom
                            // button, so the raw strip gesture is mobile-only.
                            onTap: mediaItem == null || isDesktopPill
                                ? null
                                : () => _setExpanded(true),
                            onVerticalDragUpdate:
                                mediaItem == null || isDesktopPill
                                ? null
                                : _onDragUpdate,
                            onVerticalDragEnd:
                                mediaItem == null || isDesktopPill
                                ? null
                                : _onDragEnd,
                            onVerticalDragCancel:
                                mediaItem == null || isDesktopPill
                                ? null
                                : _onDragCancel,
                            child: Container(
                              padding: EdgeInsets.only(
                                bottom: bottomInset + miniBarLift,
                              ),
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
                  // ── full-player now-playing redesign ───────────────────────
                  // The portrait / vinyl / landscape designs share the same
                  // callbacks and theme; the host picks by shape. Mounted only
                  // while expanding or open so the collapsed shell has no
                  // duplicate hidden player tree.
                  if (t > 0.001 && nowPlayingChild != null)
                    _NowPlayingLayer(t: t, pc: pc, child: nowPlayingChild),

                  // ── track sheet panel (ellipsis menu) ───────────────────────
                  // Slides up from the bottom when the ⋮ menu is opened. Mutualy
                  // exclusive with lyrics/queue/eq panels.
                  if (t > 0.5)
                    Positioned(
                      left: 0,
                      right: 0,
                      top:
                          screen.height *
                          (1.0 - 0.72 * _trackSheet.value.clamp(0.0, 1.0)),
                      bottom: bottomInset,
                      child: RepaintBoundary(
                        child: IgnorePointer(
                          ignoring: _trackSheet.value < 0.05,
                          child: Opacity(
                            opacity: _trackSheet.value.clamp(0.0, 1.0),
                            child: Material(
                              color: theme.colorScheme.surface,
                              elevation: 10,
                              shadowColor: Colors.black.withValues(alpha: 0.35),
                              clipBehavior: Clip.antiAlias,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                  top: Radius.circular(16),
                                ),
                              ),
                              child: SingleChildScrollView(
                                child: _TrackSheetPanel(
                                  item: mediaItem,
                                  onClose: () => _trackSheet.reverse(),
                                  onBackToVideo:
                                      _videoIdForCurrent(mediaItem) != null
                                      ? _goBackToVideo
                                      : null,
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

                  if (!landscape && pc > 0.001)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: p < 0.5,
                        child: Opacity(
                          opacity: pc,
                          child: Theme(
                            data: nowPlayingTheme,
                            child: Stack(
                              children: [
                                _CompactHeader(
                                  item: mediaItem,
                                  albumId: albumId,
                                  artUrl: artUrl,
                                  artFallbackUrl: artFallbackUrl,
                                ),
                                Positioned(
                                  left: 82,
                                  right: 6,
                                  top: screen.height * _seekTopRatio,
                                  child: const _HeaderSeek(),
                                ),
                                Positioned(
                                  right: 0,
                                  top: screen.height * _playTopRatio,
                                  width: 64,
                                  height: 64,
                                  child: IconButton(
                                    key: const ValueKey('play-top'),
                                    iconSize: 44,
                                    onPressed: _togglePlayPause,
                                    icon: Icon(
                                      isPlaying
                                          ? Icons.pause
                                          : Icons.play_arrow,
                                      color:
                                          nowPlayingTheme.colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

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
                              CurvedAnimation(
                                parent: _queue,
                                curve: _panelCurve,
                              ),
                            ),
                        child: QueuePanel(
                          currentId: mediaItem.id,
                          onSelect: (index) => ref
                              .read(audioHandlerProvider)
                              .skipToQueueItem(index),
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
                              CurvedAnimation(
                                parent: _lyrics,
                                curve: _panelCurve,
                              ),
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
                        position:
                            Tween<Offset>(
                              begin: const Offset(0, 1),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(parent: _eq, curve: _panelCurve),
                            ),
                        child: EqPanel(onDismiss: () => _eq.reverse()),
                      ),
                    ),
                  ),
                ],

                // Ambient Mode: a full-screen overlay above every player panel.
                // Kept last so it covers the track sheet that starts it.
                if (ambientOpen && mediaItem != null)
                  Positioned.fill(
                    key: const ValueKey('ambient-mode'),
                    child: AmbientMode(
                      item: mediaItem,
                      albumId: albumId,
                      artUrl: artUrl,
                      artFallbackUrl: artFallbackUrl,
                      coverColor: coverColor,
                      onExit: () =>
                          ref.read(ambientModeOpenProvider.notifier).close(),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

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
  showPillToast(context, 'Playback speed ${_speedLabel(next)}');
}

/// The pill snackbar (radius 1000) shown on every mode cycle — anchored
/// above the minibar strip. Shared by the minibar button and the bottom
/// strip's mode entry (M6b).
void _cycleModeSnack(BuildContext context, WidgetRef ref) {
  final next = ref.read(playModeProvider.notifier).cycle();
  showPillToast(context, next.label);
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

/// Reads the live playback clock for the now-playing leaf: the 4 Hz ticker
/// when available (and playing), falling back to the handler's last position
/// when paused or when a test harness has not overridden the handler.
Duration _watchPosition(WidgetRef ref) {
  try {
    return ref.watch(positionTickerProvider).value ?? _readHandlerPosition(ref);
  } catch (_) {
    return _readHandlerPosition(ref);
  }
}

Duration _readHandlerPosition(WidgetRef ref) {
  try {
    return ref.read(audioHandlerProvider).position;
  } catch (_) {
    return Duration.zero;
  }
}

Duration _readPosition(WidgetRef ref) {
  try {
    final tick = ref.read(positionTickerProvider).value;
    if (tick != null) return tick;
  } catch (_) {
    // Ticker not overridden in this harness; fall through to the handler.
  }
  return _readHandlerPosition(ref);
}

/// Jump by ±[delta], clamped to the track (same rule as FullControls).
void _seekRelative(WidgetRef ref, Duration delta) {
  final handler = ref.read(audioHandlerProvider);
  final position = _readPosition(ref);
  final duration = ref.read(playbackDurationProvider).value;
  var target = position + delta;
  if (target < Duration.zero) target = Duration.zero;
  if (duration != null && duration > Duration.zero && target > duration) {
    target = duration;
  }
  handler.seek(target);
}

/// Fades/freezes the now-playing face during expand and while a sub-page
/// covers it. The child is built once per shell rebuild (outside the
/// AnimatedBuilder) so its own 4 Hz ticker never rebuilds this animation.
class _NowPlayingLayer extends StatelessWidget {
  const _NowPlayingLayer({
    required this.t,
    required this.pc,
    required this.child,
  });

  final double t;
  final double pc;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final opacity = (t * (1 - pc)).clamp(0.0, 1.0);
    return IgnorePointer(
      ignoring: t < 0.5 || pc > 0.05 || opacity <= 0.001,
      child: Opacity(opacity: opacity, child: child),
    );
  }
}

/// Wires the downloaded now-playing widgets to the shell's live providers.
/// Picks the vinyl landscape layout by shape (orientation or width > height)
/// and the portrait layout otherwise.
class _NowPlayingHost extends ConsumerWidget {
  const _NowPlayingHost({
    required this.item,
    required this.albumId,
    required this.artUrl,
    required this.artFallbackUrl,
    required this.isPlaying,
    required this.isFavorite,
    required this.speed,
    required this.showLyrics,
    required this.onPlayPause,
    required this.onFavorite,
    required this.onCollapse,
    required this.onMore,
    required this.onToggleLyrics,
    required this.onOpenLyrics,
    required this.onEqualizer,
    required this.onQueue,
    this.forcePortrait = false,
    this.onZoom,
    this.onMoreAboutArtist,
  });

  final MediaItem item;
  final int? albumId;
  final String? artUrl;
  final String? artFallbackUrl;
  final bool isPlaying;
  final bool isFavorite;
  final double speed;
  final bool showLyrics;
  final VoidCallback onPlayPause;
  final VoidCallback? onFavorite;
  final VoidCallback onCollapse;
  final VoidCallback? onMore;
  final VoidCallback onToggleLyrics;
  final VoidCallback onOpenLyrics;
  final VoidCallback onEqualizer;
  final VoidCallback onQueue;

  /// Force the portrait artwork layout even in a wide-but-short slot (the
  /// desktop right-side panel is always the mobile/portrait layout).
  final bool forcePortrait;

  /// Shows the portrait layout's zoom button when non-null.
  final VoidCallback? onZoom;

  /// Landscape-only artwork action: open the current artist's tracks.
  final VoidCallback? onMoreAboutArtist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mq = MediaQuery.of(context);
    final landscape =
        !forcePortrait &&
        (mq.orientation == Orientation.landscape ||
            mq.size.width > mq.size.height);
    final position = _watchPosition(ref);
    final duration = _effectiveDuration(ref, item);
    final doc = ref.watch(lyricsForTrackProvider(item.id)).value;
    final lines = doc == null
        ? const <String>[]
        : doc.isSynced
        ? [for (final line in doc.lines) line.text]
        : doc.plainLines;
    final activeIndex = doc != null && doc.isSynced && doc.lines.isNotEmpty
        ? LrcParser.activeIndexFor(doc.lines, position.inMilliseconds)
        : -1;
    final samples = ref.watch(trackWaveformProvider(item.id));
    final artist = item.artist ?? '';
    final artwork = _FillingAlbumArt(
      albumId: albumId,
      artUrl: artUrl,
      artFallbackUrl: artFallbackUrl,
    );
    final speedLabel = _speedLabel(speed);
    void seekBy(Duration delta) => _seekRelative(ref, delta);
    void openLyrics() => onOpenLyrics();
    void cycleSpeed() => _cycleSpeed(context, ref, speed);
    void cycleMode() => _cycleModeSnack(context, ref);

    if (landscape) {
      final coverStyle = ref.watch(nowPlayingCoverStyleProvider);
      return VinylNowPlaying(
        title: item.title,
        artist: artist,
        position: position,
        duration: duration,
        isPlaying: isPlaying,
        labelArtwork: artwork,
        // Per-track generated waveform (same shape as the mini pill).
        samples: samples,
        lyricLines: lines,
        activeLyricIndex: activeIndex,
        showLyrics: showLyrics,
        isFavorite: isFavorite,
        speedLabel: speedLabel,
        coverStyle: coverStyle,
        onCoverStyleChanged: (style) =>
            ref.read(nowPlayingCoverStyleProvider.notifier).set(style),
        onMoreAboutArtist: onMoreAboutArtist,
        onPlayPause: onPlayPause,
        onNext: () => ref.read(audioHandlerProvider).skipToNext(),
        onPrevious: () => ref.read(audioHandlerProvider).skipToPrevious(),
        onSeek: (target) => ref.read(audioHandlerProvider).seek(target),
        onBack10: () => seekBy(const Duration(seconds: -10)),
        onForward10: () => seekBy(const Duration(seconds: 10)),
        onCollapse: onCollapse,
        onFavorite: onFavorite,
        onRepeat: cycleMode,
        onEqualizer: onEqualizer,
        onSpeed: cycleSpeed,
        onToggleLyrics: onToggleLyrics,
        onLyricsTap: openLyrics,
        onQueue: onQueue,
      );
    }

    return PortraitNowPlaying(
      artwork: artwork,
      title: item.title,
      artist: artist,
      position: position,
      duration: duration,
      isPlaying: isPlaying,
      // Per-track generated waveform (same shape as the mini pill).
      samples: samples,
      lyricLines: lines,
      activeLyricIndex: activeIndex,
      showLyrics: showLyrics,
      isFavorite: isFavorite,
      speedLabel: speedLabel,
      onPlayPause: onPlayPause,
      onNext: () => ref.read(audioHandlerProvider).skipToNext(),
      onPrevious: () => ref.read(audioHandlerProvider).skipToPrevious(),
      onSeek: (target) => ref.read(audioHandlerProvider).seek(target),
      onBack10: () => seekBy(const Duration(seconds: -10)),
      onForward10: () => seekBy(const Duration(seconds: 10)),
      onFavorite: onFavorite,
      onCollapse: onCollapse,
      onMore: onMore,
      onRepeat: cycleMode,
      onEqualizer: onEqualizer,
      onSpeed: cycleSpeed,
      onToggleLyrics: onToggleLyrics,
      onLyricsTap: openLyrics,
      onQueue: onQueue,
      onZoom: onZoom,
      compact: forcePortrait,
    );
  }
}

/// Square album art sized to fill whatever box the new layouts give it
/// (portrait cover square, vinyl label disc). The surrounding clip owns the
/// corner shape.
class _FillingAlbumArt extends StatelessWidget {
  const _FillingAlbumArt({
    required this.albumId,
    required this.artUrl,
    required this.artFallbackUrl,
  });

  final int? albumId;
  final String? artUrl;
  final String? artFallbackUrl;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return AlbumArt(
          albumId: albumId,
          imageUrl: artUrl,
          imageFallbackUrl: artFallbackUrl,
          size: side.isFinite ? side : 48,
          borderRadius: BorderRadius.zero,
        );
      },
    );
  }
}

/// Compact header shown above portrait sub-pages: 64 dp thumb + one-line
/// title/artist byline (the shell overlays the thin seek + play-top on top).
class _CompactHeader extends StatelessWidget {
  const _CompactHeader({
    required this.item,
    required this.albumId,
    required this.artUrl,
    required this.artFallbackUrl,
  });

  final MediaItem item;
  final int? albumId;
  final String? artUrl;
  final String? artFallbackUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        return Stack(
          children: [
            Positioned(
              left: _PlayerShellState._thumbLeft,
              top: height * _PlayerShellState._thumbTopRatio,
              width: _PlayerShellState._thumbSide,
              height: _PlayerShellState._thumbSide,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _FillingAlbumArt(
                  albumId: albumId,
                  artUrl: artUrl,
                  artFallbackUrl: artFallbackUrl,
                ),
              ),
            ),
            Positioned(
              left: 96,
              right: 72,
              top: height * _PlayerShellState._titleTopRatio,
              child: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 16,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            Positioned(
              left: 96,
              right: 72,
              top: height * _PlayerShellState._artistTopRatio,
              child: Text(
                item.artist ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 13,
                  height: 1.1,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Connect status chip shown in the full player when a PC session is active.
class _ConnectStatusChip extends StatelessWidget {
  const _ConnectStatusChip({required this.kind, this.hostName});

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
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: cs.onSurface.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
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
              IconButton(onPressed: onClose, icon: const Icon(Icons.close)),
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
      actions.add(
        _SheetAction(
          icon: Icons.videocam,
          label: 'Back to video',
          onTap: () {
            onClose();
            onBackToVideo!();
          },
        ),
      );
    }

    actions.add(
      _SheetAction(
        icon: Icons.playlist_add,
        label: 'Add to playlist',
        onTap: () {
          onClose();
          final current = item;
          if (current == null) return;
          showAddCurrentToPlaylist(context, ref, item: current);
        },
      ),
    );

    actions.add(
      _SheetAction(
        icon: Icons.share,
        label: 'Share',
        onTap: () async {
          onClose();
          if (item != null) {
            await ref
                .read(fileChannelProvider)
                .shareText(
                  subject: item!.title,
                  text:
                      '${item!.title} ${item!.artist != null ? '– ${item!.artist}' : ''}',
                );
          }
        },
      ),
    );

    actions.add(
      _SheetAction(
        icon: Icons.speed,
        label: 'Playback speed',
        onTap: () {
          onClose();
          _cycleSpeed(context, ref, ref.read(playbackSpeedProvider));
        },
      ),
    );

    actions.add(
      _SheetAction(
        icon: Icons.blur_on_rounded,
        label: 'Ambient Mode',
        onTap: () {
          onClose();
          ref.read(ambientModeOpenProvider.notifier).open();
        },
      ),
    );

    actions.add(
      _SheetAction(
        icon: Icons.timer,
        label: 'Sleep timer',
        onTap: () {
          onClose();
          // Sleep timer - minimal
          showPillToast(context, 'Sleep timer coming soon');
        },
      ),
    );

    actions.add(
      _SheetAction(
        icon: Icons.battery_saver,
        label: 'Power saving mode',
        onTap: () {
          onClose();
          // Power saving mode - minimal
          showPillToast(context, 'Power saving mode coming soon');
        },
      ),
    );

    if (!isOnline) {
      actions.add(
        _SheetAction(
          icon: Icons.visibility_off,
          label: 'Hide from library',
          onTap: () {
            onClose();
            showPillToast(context, 'Hide coming soon');
          },
          color: theme.colorScheme.error,
        ),
      );
      actions.add(
        _SheetAction(
          icon: Icons.delete,
          label: 'Delete',
          onTap: () {
            onClose();
            showPillToast(context, 'Delete coming soon');
          },
          color: theme.colorScheme.error,
        ),
      );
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
    final position = _watchPosition(ref);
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
/// sub-routes, Search and all of its nested sub-routes, Identify, and the
/// playlist "add songs" page) and `false` (pill shown) for
/// home/library/playlist/content routes, including when the location is empty
/// or unknown.
bool shouldHidePlayerShellForLocation(String location) {
  if (location.isEmpty) return false;

  final path = Uri.tryParse(location)?.path ?? location;
  if (path == '/settings' || path.startsWith('/settings/')) return true;
  if (path == '/search' || path.startsWith('/search/')) return true;
  if (path == '/identify') return true;
  if (path == '/playlist/add') return true;
  if (path.startsWith('/playlist/') && path.endsWith('/add')) return true;
  return false;
}
