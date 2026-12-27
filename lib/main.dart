import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/audio/audio_handler.dart';
import 'core/db/app_database.dart';
import 'core/db/database_provider.dart';
import 'core/platform/single_instance.dart';
import 'core/router/app_router.dart';
import 'core/utils/error_logger.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/ui/app_toast.dart';
import 'features/connect/data/connect_providers.dart';
import 'features/connect/domain/connect_models.dart';
import 'features/feedback/data/feedback_providers.dart';
import 'features/library/data/library_providers.dart';
import 'features/onboarding/data/onboarding_providers.dart';
import 'features/player/presentation/player_shell.dart';
import 'features/player/presentation/miniplayer_entrypoint.dart';
import 'features/player/data/miniplayer_channel.dart';
import 'features/playback/data/play_context.dart';
import 'features/playback/data/playback_providers.dart';
import 'features/settings/data/settings_providers.dart';
import 'features/streaming/media_extractor.dart';
import 'features/streaming/stream_models.dart';
import 'features/streaming/stream_resolver.dart';
import 'features/streaming/yt_dlp_binary.dart';
import 'features/streaming/yt_extractor_media_extractor.dart';
import 'features/updater/data/update_models.dart';
import 'features/updater/data/update_providers.dart';

// Deferred import — only loaded on desktop where yt-dlp/QuickJS are used.
// This keeps desktop-only code out of the Android compile path.
import 'features/streaming/yt_dlp_media_extractor.dart'
    deferred as yt_dlp_media_extractor;

/// Holds the process-wide instance lock for as long as the app runs.
///
/// It is written but never read on purpose: keeping the object reachable is
/// what keeps its open file handle (and therefore the OS lock) alive.
// ignore: unused_element
SingleInstanceGuard? _instanceGuard;

/// Messenger for app-wide toasts, including "Play on PC" progress on the host.
/// Deprecated — toasts now go through [toastProvider] / [ToastOverlay].
@Deprecated('Use toastProvider instead')
final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// WindowController for the floating miniplayer window (Windows only).
/// Set when [openMiniplayerWindow] is called; cleared on close.
WindowController? _miniplayerWindow;

/// Pushes a server state snapshot to the miniplayer window.
void _pushMiniplayerState(MiniplayerStateSnapshot snapshot) {
  _miniplayerWindow?.invokeMethod(
    MiniplayerChannel.setState,
    snapshot.toMap(),
  );
}

/// Handles commands coming FROM the miniplayer window.
Future<dynamic> _handleMiniplayerMethodCall(MethodCall call) async {
  switch (call.method) {
    case MiniplayerChannel.closeWindow:
      _closeMiniplayerWindow();
      break;
    default:
      break;
  }
  return null;
}

/// Opens the floating miniplayer window on Windows.
Future<void> _openMiniplayerWindow() async {
  if (!Platform.isWindows || _miniplayerWindow != null) return;
  _miniplayerWindow = await WindowController.create(
    WindowConfiguration(
      arguments: '/miniplayer',
      hiddenAtLaunch: false,
    ),
  );
  _miniplayerWindow!.setWindowMethodHandler(_handleMiniplayerMethodCall);
}

/// Closes the floating miniplayer window.
Future<void> _closeMiniplayerWindow() async {
  if (_miniplayerWindow == null) return;
  await _miniplayerWindow?.invokeMethod(MiniplayerChannel.closeWindow);
  _miniplayerWindow = null;
}

Future<void> main(List<String> args) async {
  // Keep binding initialization and runApp in the same zone. Initializing the
  // binding before entering runZonedGuarded triggers Flutter's "Zone mismatch"
  // assertion on (hot) restart.
  await runZonedGuarded<Future<void>>(
    () => _bootstrap(args),
    (Object error, StackTrace stack) => logError(error, stack),
  );
}

Future<void> _bootstrap(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // If this isolate is the secondary miniplayer window, run only the
  // miniplayer UI — no AppDatabase, no AudioPlayer, no library scanner.
  final controller = await WindowController.fromCurrentEngine();
  if (Platform.isWindows && controller.arguments == '/miniplayer') {
    runApp(const MiniplayerApp());
    return;
  }

  // Initialize desktop_multi_window on Windows for the floating miniplayer.
  // WindowController.create() initializes the channel automatically.

  // Bound Flutter's decoded-image cache. The shell default allows ~1000
  // images / 100 MB; with cover art decoded at display size we can keep the
  // UI snappy with a smaller cap so old screens' artwork is evicted sooner.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20; // 64 MB
  PaintingBinding.instance.imageCache.maximumSize = 250;

  // Load environment variables. The bundled copy is assets/env.txt because
  // Android's asset packager silently drops dotfiles (".env") from the APK.
  // Offline-first: missing config must never block app startup.
  try {
    await dotenv.load(fileName: 'assets/env.txt');
  } catch (e) {
    debugPrint('Env config not loaded: $e');
  }

  // M7: libmpv loader for the video engine (music stays on just_audio -
  // PLAN §2.3 one engine per media kind).
  MediaKit.ensureInitialized();

  // just_audio ships no Windows/Linux implementation of its own. media_kit
  // provides one — the very same libmpv the video engine already loads — so
  // the desktop build keeps ONE audio engine (PLAN.md §2.3) and needs no
  // extra native binaries. Android keeps its own ExoPlayer backend.
  if (Platform.isWindows || Platform.isLinux) {
    JustAudioMediaKit.ensureInitialized();
  }

  final appData = await getApplicationSupportDirectory();

  // Two copies of the app would open the same drift SQLite file twice and
  // fight over its lock, so hold an exclusive OS lock before touching the DB.
  // The lock lives in app data, next to the album-art cache.
  final lockFile = File(p.join(appData.path, 'spotilark.lock'));
  try {
    _instanceGuard = await SingleInstanceGuard.acquire(lockFile);
  } on AlreadyRunningException {
    // A Flutter hot restart re-runs main() in the same process while the
    // previous isolate's handle may still hold the lock. That is not a second
    // launch, so do not exit: wait briefly for the old handle to drop, then try
    // again. If it is still held, keep running without a fresh handle — the
    // previous one keeps other processes out.
    final sameProcess = await SingleInstanceGuard.isHeldByCurrentProcess(
      lockFile,
    );
    if (sameProcess) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      try {
        _instanceGuard = await SingleInstanceGuard.acquire(lockFile);
      } on AlreadyRunningException {
        debugPrint(
          'Hot restart: previous instance lock still held; continuing.',
        );
      }
    } else if (kDebugMode) {
      // Never hard-exit a debug build on a lock race: a hot restart can leave
      // the previous isolate's handle open, and the pid sidecar may be missing
      // right after upgrading from an older build. A stray second debug
      // instance is harmless next to losing the session on every restart.
      debugPrint(
        'Debug: instance lock is held elsewhere; continuing without it.',
      );
    } else {
      // Nothing to focus without native window plumbing; leaving the running
      // copy alone is better than a second database writer.
      debugPrint('Spotilark is already running; leaving it alone.');
      exit(0);
    }
  }
  // Keep the guard reachable: its finalizer closes the lock file if the
  // object is collected, which would silently release the instance lock.
  // After a hot restart this may be null; the previous isolate's handle keeps
  // other processes out.

  // One DB instance, created before the handler so play counting (M4) can
  // land in drift without the audio layer knowing about the database.
  final db = createDatabase();

  // Stream resolver for refreshing expired signed URLs on resume. Android
  // uses NewPipe through yt_extractor; desktop uses yt-dlp, preferring the
  // copy the Tools screen downloaded over whatever happens to be on PATH.
  final ytDlp = Platform.isAndroid
      ? null
      : YtDlpBinaryLocator(
          appDataDirectory: appData.path,
          applicationDirectory: File(Platform.resolvedExecutable).parent.path,
        ).locate();
  late final MediaExtractor extractor;
  if (Platform.isAndroid) {
    extractor = YtExtractorMediaExtractor();
  } else {
    // Load deferred yt-dlp/QuickJS library (desktop-only code path).
    await yt_dlp_media_extractor.loadLibrary();
    extractor = yt_dlp_media_extractor.YtDlpMediaExtractor(binary: ytDlp?.path);
  }
  final resolver = StreamResolver(extractor);

  // Boot the media session before the first frame so the notification and
  // lock-screen controls are ready the moment the first song plays
  // (PLAN.md §2.3 — audio_service owns the session; just_audio_background
  // is banned).
  final handler = await initAudioService(
    onTrackStarted: (trackId) {
      // The handler only knows the row id; the screen that started the queue
      // left its origin in PlayContextHolder. A failed history write must never
      // break playback, so this is fire-and-forget.
      unawaited(
        recordPlayWithContext(db, trackId).catchError((Object error) {
          debugPrint('Play history write failed: $error');
        }),
      );
    },
    onListened: db.recordListened,
    onResumePosition: db.readResumePosition,
    onProgress: db.saveResumePosition,
    onCompleted: db.clearResumePosition,
    // When a paused stream's URL expires (~6 h), fetch a fresh one and
    // resume where we left off.
    onRefreshSource: (item) async {
      // A downloaded item's URL is a file path: it cannot expire, and when
      // the file is gone the honest answer is to leave the item alone rather
      // than mint a YouTube URL behind the user's back.
      final saved = item.extras?['downloadPath'];
      if (saved is String && saved.isNotEmpty && await File(saved).exists()) {
        return item;
      }
      final id = item.id;
      if (!id.startsWith('youtube:')) return item;
      final videoId = id.substring('youtube:'.length);
      final resolved = await resolver.resolveAudio(videoId);
      final audio = resolved.audio;
      if (audio == null) {
        throw const StreamResolutionException('No playable audio stream.');
      }
      return item.copyWith(
        extras: <String, dynamic>{
          ...?item.extras,
          'streamUrl': audio.url,
          if (audio.headers.isNotEmpty) 'streamHeaders': audio.headers,
        },
      );
    },
    // Tell the UI when auto-pause fires so it can show a snackbar.
    onAutoPaused: () {},
  );

  // Install the global error logger before runApp so uncaught exceptions,
  // Flutter framework errors, and async zone errors all land in the local log
  // file that users can attach to a bug report.
  installErrorLogger(appData.path);
  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        audioHandlerProvider.overrideWithValue(handler),
      ],
      child: const SpotilarkApp(),
    ),
  );
}

/// App root. Watches the router and the runtime theme mode.
///
/// Accent colour is a runtime value (PLAN.md §2.4 decision 11) — it lives in
/// [SpotilarkPalette] and can be swapped from a theme picker without a rebuild
/// of the widget tree, never hard-coded into any widget.
class SpotilarkApp extends ConsumerWidget {
  const SpotilarkApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    final accent = ref.watch(accentProvider).color;
    final fontScale = ref.watch(fontScaleProvider);
    // Activate persisted boot-time playback state: the sleep timer re-arms and
    // the saved speed/wallpaper/font scale are applied as soon as they read.
    ref.read(sleepTimerProvider);
    ref.read(playbackSpeedProvider.notifier).restore();
    ref.read(nowPlayingCoverStyleProvider.notifier).restore();
    ref.read(fontScaleProvider.notifier).restore();
    ref.read(playerWallpaperProvider.notifier).restore();
    ref.read(onboardingSeenProvider.notifier).restore();
    ref.read(scanMinDurationProvider.notifier).restore();
    // Bring the last-played song back into the paused mini-player (no auto-
    // play); stale history/no history leaves the "Tap to play" placeholder.
    ref.read(lastPlayedRestoreProvider.notifier).restore();
    // Silent, throttled check for a newer GitHub release (scheduled after boot).
    ref.watch(autoUpdateCheckProvider);
    // Retry queued feedback reports in the background while the app is open.
    ref.watch(autoFeedbackSyncProvider);

    // Show "Play on PC" progress on the PC itself: received -> fetching ->
    // playing/failed. The phone gets its own feedback over the protocol.
    ref.listen<ConnectHostNotice?>(connectHostNoticeProvider, (previous, next) {
      if (next == null) return;
      ref
          .read(toastProvider.notifier)
          .show(
            next.message,
            duration: next.isError
                ? const Duration(seconds: 5)
                : const Duration(seconds: 3),
          );
    });

    // Announce a newer release once per transition and deep-link to About.
    ref.listen<UpdateState>(updateControllerProvider, (previous, next) {
      if (next.phase != UpdatePhase.available) return;
      if (previous?.phase == UpdatePhase.available &&
          previous?.release?.displayVersion == next.release?.displayVersion) {
        return;
      }
      final release = next.release;
      if (release == null) return;
      ref
          .read(toastProvider.notifier)
          .show(
            'Spotilark ${release.displayVersion} is available',
            duration: const Duration(seconds: 6),
            actionLabel: 'View',
            onAction: () => router.push('/settings/about'),
          );
    });

    // Push now-playing state to the floating miniplayer window whenever the
    // track changes. The miniplayer window is a thin display + remote; all
    // playback logic stays in this window's PlaybackHandler.
    ref.listen(mediaItemProvider, (previous, next) {
      if (!next.hasValue || next.value == null) return;
      final item = next.value!;
      if (previous != null &&
          previous.hasValue &&
          previous.value != null &&
          previous.value!.id == item.id) return;
      if (!Platform.isWindows || _miniplayerWindow == null) return;

      final handler = ref.read(audioHandlerProvider);
      final playback = ref.read(playbackStateProvider).value;

      _pushMiniplayerState(
        MiniplayerStateSnapshot(
          trackId: item.id,
          title: item.title,
          artist: item.artist ?? '',
          artUri: item.artUri?.toString(),
          isPlaying: playback?.playing ?? false,
          positionMs: playback?.position.inMilliseconds ?? 0,
          durationMs: item.duration?.inMilliseconds,
          volume: handler.volume,
          shuffleEnabled:
              handler.shuffleMode != AudioServiceShuffleMode.none,
          repeatMode: handler.repeatMode.toString().split('.').last,
        ),
      );
    });

    return MaterialApp.router(
      title: 'Spotilark',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: AppTheme.light(accent: accent),
      darkTheme: AppTheme.dark(accent: accent),
      themeMode: themeMode,
      routerConfig: router,
      // The minibar/full-player lives ABOVE the router (app-wide, like
      // Lark's player fragment hosted in the activity). It injects the
      // minibar-height bottom inset into the content's MediaQuery.
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        // Respect Android's accessibility font scale and multiply it by the
        // app's own size choice instead of replacing it outright.
        final systemFactor = mq.textScaler.scale(14) / 14;
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(systemFactor * fontScale),
          ),
          child: Stack(
            children: [
              PlayerShell(child: child ?? const SizedBox.shrink()),
              const ToastOverlay(),
            ],
          ),
        );
      },
    );
  }
}
