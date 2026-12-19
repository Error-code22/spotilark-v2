import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/audio/media_item_track_id.dart';
import '../../../core/audio/track_source.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../../core/platform/system_providers.dart';
import '../../../core/router/app_router.dart';
import '../../library/data/album_art_source.dart';
import '../../library/data/library_providers.dart';
import 'play_context.dart';

/// Builds the URI just_audio opens for a local library row.
///
/// Android plays the MediaStore content URI; desktop plays the file itself
/// through a `file://` URI built from the row's folder and file name. The
/// same resolver is used to build the queue and to recognise the row that is
/// currently playing, so the two can never disagree.
final trackSourceResolverProvider = Provider<TrackSourceResolver>((ref) {
  return defaultTrackSourceResolver();
});

/// The resolver for this platform, without a provider.
TrackSourceResolver defaultTrackSourceResolver() {
  if (Platform.isAndroid) return const MediaStoreTrackSourceResolver();
  return const DesktopFileTrackSourceResolver();
}

/// The playback source of one library row, as the string the player keeps in
/// [MediaItem.id].
///
/// The library rows use this to recognise the song that is playing, so it
/// must be built by the very same resolver the queue was built with.
String trackSourceId(WidgetRef ref, Track track) {
  return ref
      .read(trackSourceResolverProvider)
      .resolve(
        id: track.id,
        folderPath: track.folderPath,
        fileName: track.fileName,
      )
      .toString();
}

/// The single [PlaybackHandler] instance. Overridden in `main()` with the
/// real one after `AudioService.init`.
final audioHandlerProvider = Provider<PlaybackHandler>((ref) {
  throw UnimplementedError('Overridden in main() with the real handler.');
});

/// Playback state (playing/paused/processing) as a Riverpod stream, sourced
/// from the audio_service session. Screens watch this — never a 4Hz
/// notifyListeners (PLAN.md §2.4).
final playbackStateProvider = StreamProvider<PlaybackState>((ref) {
  return ref.watch(audioHandlerProvider).playbackState;
});

/// The currently-playing [MediaItem], from the session. Nullable — null when
/// nothing is loaded.
final mediaItemProvider = StreamProvider<MediaItem?>((ref) {
  return ref.watch(audioHandlerProvider).mediaItem;
});

/// Generation counter for the progressive online playlist queue.
///
/// The queue is filled in the background, one resolved stream at a time, so a
/// new explicit play must invalidate the previous filler. Every normal play
/// entry point calls [QueueSessionController.cancel]; `playPlaylistEntries`
/// captures [QueueSessionController.begin] and stops when it is superseded.
final queueSessionProvider = NotifierProvider<QueueSessionController, int>(
  QueueSessionController.new,
);

class QueueSessionController extends Notifier<int> {
  @override
  int build() => 0;

  int begin() {
    final next = state + 1;
    state = next;
    return next;
  }

  void cancel() => state = state + 1;

  bool isCurrent(int token) => state == token;
}

/// The database row behind the current session item. Used by the player's
/// like button and the media-info sheet; it only changes when the DB row does,
/// never on the 4 Hz position tick.
final currentTrackProvider = StreamProvider<Track?>((ref) {
  final item = ref.watch(mediaItemProvider).value;
  if (item == null) return Stream<Track?>.value(null);
  final id = trackIdFromMediaItem(item);
  if (id == null) return Stream<Track?>.value(null);
  return ref.watch(libraryRepositoryProvider).watchTrack(id);
});

/// Convenience: is anything currently playing?
final isPlayingProvider = Provider<bool>((ref) {
  final state = ref.watch(playbackStateProvider);
  return state.value?.playing ?? false;
});

/// The queue the session is working through. Stream (not a value read) so the
/// queue panel re-announces when the playlist changes (M3).
final queueProvider = StreamProvider<List<MediaItem>>((ref) {
  return ref.watch(audioHandlerProvider).queue;
});

/// Position ticker for the progress UI (seek bar, waveform, minibar line/ring).
///
/// 250 ms period (4 Hz) — the ONE deliberate tick in the app, scoped by
/// autoDispose so it exists only while a progress widget is on screen (PLAN.md
/// §2.4: screens read streams; nothing observes this except the leaf widgets
/// that draw pixels from it).
///
/// Two details are deliberate:
///
///  * The engine position is seeded synchronously. A bare `Stream.periodic`
///    has no value for the first 250 ms after a listener attaches; because
///    this provider is autoDispose, every remount (opening a panel, rotating,
///    returning from a route) recreated it and the bar visibly jumped to 0
///    before recovering. Seeding removes that reset.
///  * It reads [PlaybackHandler.position] (the live player clock), not the
///    audio_service mirror. The mirror is a snapshot built from playback
///    events and can briefly carry a loading/idle event's zero position while
///    audio is already running.
///
/// The ticker now waits for the first actual playback (ready + playing) before
/// emitting position. This prevents the progress bar from advancing during
/// source preparation (loading/buffering) and then jumping back when audio starts.
final positionTickerProvider = StreamProvider.autoDispose<Duration>((ref) {
  final handler = ref.watch(audioHandlerProvider);
  return _positionTicks(handler);
});

Stream<Duration> _positionTicks(PlaybackHandler handler) async* {
  // Wait until the engine is actually playing audio (ready + playing).
  // This avoids emitting stale/zero position during source preparation.
  while (true) {
    if (handler.isPlayingAudio) {
      break;
    }
    // If nothing is loaded yet, yield zero once so the stream isn't empty.
    final state = handler.playbackState.value;
    if (state.processingState == AudioProcessingState.idle) {
      yield Duration.zero;
    }
    await Future.delayed(const Duration(milliseconds: 50));
  }

  yield handler.position;
  yield* Stream.periodic(
    const Duration(milliseconds: 250),
    (_) => handler.position,
  );
}

/// Engine-reported duration for the progress UI.
///
/// MediaStore durations are usually right, but a VBR rip can be scanned as
/// zero (or a little short). The bar must follow the engine, not the stale
/// row, otherwise it sits at zero while the song keeps playing.
final playbackDurationProvider = StreamProvider.autoDispose<Duration?>((ref) {
  return ref.watch(audioHandlerProvider).durationStream;
});

/// Lark's 3-state play mode cycle (`player_behaviour.md`, CONFIRMED):
/// shuffle(0) → repeat-all(1) → repeat-single(2) → shuffle(0).
/// Initial = repeat-all (Lark's pref default: `audio_repeating` != 1,
/// `audio_shuffling` false).
enum PlayMode { shuffle, all, single }

/// Icon per Lark: `ic_shuffer` / `ic_loop` / `ic_loop_single`.
extension PlayModeIcon on PlayMode {
  String get label => switch (this) {
    PlayMode.shuffle => 'Shuffle',
    PlayMode.all => 'Repeat all',
    PlayMode.single => 'Repeat one',
  };
}

/// Holds the current [PlayMode] and applies it to the engine on cycle.
final playModeProvider = NotifierProvider<PlayModeController, PlayMode>(
  PlayModeController.new,
);

class PlayModeController extends Notifier<PlayMode> {
  @override
  PlayMode build() => PlayMode.all;

  /// Advances one step in Lark's cycle and pushes it to the engine.
  /// Returns the new mode (the UI shows a pill snackbar with its label).
  PlayMode cycle() {
    final next = switch (state) {
      PlayMode.shuffle => PlayMode.all,
      PlayMode.all => PlayMode.single,
      PlayMode.single => PlayMode.shuffle,
    };
    state = next;
    _apply(next);
    return next;
  }

  /// Direct set — the queue page's §6.2 menu_layout buttons pick a mode
  /// instead of cycling (same engine path as [cycle]).
  PlayMode set(PlayMode mode) {
    if (mode != state) {
      state = mode;
      _apply(mode);
    }
    return mode;
  }

  void _apply(PlayMode mode) {
    final handler = ref.read(audioHandlerProvider);
    // Lark maps: shuffle → shuffled all-repeat; all → plain repeat-all;
    // single → repeat the current track only. (audio_service's session API
    // takes modes, not bools — BaseAudioHandler.setShuffleMode.)
    handler.setShuffleMode(
      mode == PlayMode.shuffle
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
    handler.setRepeatMode(
      mode == PlayMode.single
          ? AudioServiceRepeatMode.one
          : AudioServiceRepeatMode.all,
    );
  }
}

/// Persisted playback speed (v7). Common player speeds only — pitch is not
/// altered because ExoPlayer's `setSpeed` keeps the natural pitch.
final playbackSpeedProvider = NotifierProvider<PlaybackSpeedController, double>(
  PlaybackSpeedController.new,
);

class PlaybackSpeedController extends Notifier<double> {
  static const _key = 'settings.playback.speed';
  static const presets = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  var _restored = false;

  @override
  double build() => 1.0;

  /// Reads the saved speed and pushes it into the engine. Called once by the
  /// app root after boot; keeping it out of [build] means render-only widget
  /// tests never open the database just to paint the player.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final speed = double.tryParse(raw ?? '');
      if (speed != null && speed >= 0.5 && speed <= 2.0) {
        state = speed;
        _apply(speed);
      }
    } catch (_) {
      // 1.0 stands.
    }
  }

  void set(double speed) {
    final next = speed.clamp(0.5, 2.0);
    if ((next - state).abs() < 0.001) return;
    state = next;
    _apply(next);
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, next.toString()).catchError((_) {});
    } catch (_) {
      // In-memory speed still applies this session.
    }
  }

  void _apply(double speed) {
    try {
      ref.read(audioHandlerProvider).setSpeed(speed);
    } catch (_) {
      // Tests / pre-init: the setting is remembered and applied next boot.
    }
  }
}

/// How long after the most recent play history still counts as "recent" at
/// app relaunch. Past this window the mini-player returns to its
/// "Tap to play" placeholder instead of restoring a stale queue.
const kLastPlayedRestoreWindow = Duration(days: 7);

/// Whether a track last played at [lastPlayedAtMs] (epoch ms) should be
/// restored into the paused mini-player at [nowMs] (epoch ms).
///
/// Zero/negative timestamps mean "never played" and are not restored. A
/// timestamp in the future (clock rollback) is treated as fresh. Exact
/// boundary (`age == window`) counts as fresh.
bool shouldRestoreLastPlayed({
  required int lastPlayedAtMs,
  required int nowMs,
  Duration window = kLastPlayedRestoreWindow,
}) {
  if (lastPlayedAtMs <= 0 || nowMs <= 0) return false;
  if (lastPlayedAtMs >= nowMs) return true;
  return nowMs - lastPlayedAtMs <= window.inMilliseconds;
}

/// One-shot boot restore of the last-played song into the paused mini-player.
///
/// State is true once a paused queue was actually installed. The controller
/// swallows storage/handler errors so a failed restore never breaks boot and
/// simply leaves the "Tap to play" placeholder in place.
final lastPlayedRestoreProvider =
    NotifierProvider<LastPlayedRestoreController, bool>(
      LastPlayedRestoreController.new,
    );

class LastPlayedRestoreController extends Notifier<bool> {
  static const _limit = 50;

  var _restored = false;

  @override
  bool build() => false;

  /// Restores the recent-tracks queue once. Subsequent calls are no-ops.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final recent = await ref
          .read(databaseProvider)
          .fetchRecentlyPlayed(limit: _limit);
      if (!ref.mounted || recent.isEmpty) return;

      final latest = recent.first;
      if (!shouldRestoreLastPlayed(
        lastPlayedAtMs: latest.lastPlayedAtMs,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      )) {
        return;
      }

      final resolver = ref.read(trackSourceResolverProvider);
      final items = recent
          .map((track) => mediaItemForTrack(track, resolver: resolver))
          .toList(growable: false);

      final restored = await ref
          .read(audioHandlerProvider)
          .restorePausedQueue(items, startIndex: 0);
      if (!ref.mounted) return;
      if (restored) state = true;
    } catch (_) {
      // Storage unavailable or handler rejected: leave the placeholder.
    }
  }
}

/// Artwork style for the full-screen landscape player.
enum NowPlayingCoverStyle { vinyl, square }

/// Persisted choice between the spinning vinyl record and a plain square
/// cover in the full-screen landscape player. Defaults to the vinyl mockup.
final nowPlayingCoverStyleProvider =
    NotifierProvider<NowPlayingCoverStyleController, NowPlayingCoverStyle>(
      NowPlayingCoverStyleController.new,
    );

class NowPlayingCoverStyleController extends Notifier<NowPlayingCoverStyle> {
  static const _key = 'settings.player.coverStyle';

  var _restored = false;

  @override
  NowPlayingCoverStyle build() => NowPlayingCoverStyle.vinyl;

  /// Reads the saved style once at boot; keeping it out of [build] means
  /// render-only widget tests never open the database for a preference.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      for (final style in NowPlayingCoverStyle.values) {
        if (style.name == raw) {
          state = style;
          return;
        }
      }
    } catch (_) {
      // Vinyl stands.
    }
  }

  void set(NowPlayingCoverStyle style) {
    if (style == state) return;
    state = style;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, style.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies this session.
    }
  }
}

/// Converts visible library tracks into [MediaItem]s and starts playback
/// from [startIndex]. This is the one entry point the UI calls on tap.
///
/// [shuffle] engages just_audio's shuffle BEFORE the sources load, so the
/// initial index already sits in shuffled order (M4 detail screens' shuffle
/// action).
Future<void> playTracks(
  WidgetRef ref,
  List<Track> tracks, {
  int startIndex = 0,
  bool shuffle = false,
  PlayContext? context,
}) async {
  if (tracks.isEmpty) return;

  // An explicit play replaces whatever a progressive playlist filler queued.
  ref.read(queueSessionProvider.notifier).cancel();

  // Remember where this queue came from; onTrackStarted reads it in main().
  // Null clears a stale origin from an earlier queue (action-sheet plays).
  PlayContextHolder.set(context);

  final handler = ref.read(audioHandlerProvider);
  final resolver = ref.read(trackSourceResolverProvider);
  final artSource = ref.read(albumArtSourceProvider);
  await handler.setShuffleMode(
    shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
  );

  final items = tracks
      .map((track) => mediaItemForTrack(track, resolver: resolver))
      .toList();

  await handler.setQueueAndPlay(items, startIndex: startIndex);

  // Resolve cover art off the playback path so platform/file I/O can never
  // hold the first note. The notification shows the generic placeholder until
  // the URI lands, and stays that way if a cover is unreadable.
  if (tracks.any((t) => t.albumId != null)) {
    unawaited(_attachLocalArtwork(handler, artSource, tracks));
  }

  // M8f — Android 13+: ask for POST_NOTIFICATIONS on the first play of an
  // install (audio_service never asks; a denied permission means no media
  // notification). Fire-and-forget: audio must not wait on a system dialog.
  unawaited(ref.read(notificationPromptProvider).maybeRequest());
}

/// Copies each distinct album cover in [tracks] to a temp file and attaches
/// the file URIs to [handler]'s queue. Best-effort: any failure is ignored.
Future<void> _attachLocalArtwork(
  PlaybackHandler handler,
  AlbumArtSource source,
  List<Track> tracks,
) async {
  try {
    final albumIds = <int>{
      for (final track in tracks)
        if (track.albumId != null && track.albumId! > 0) track.albumId!,
    };
    if (albumIds.isEmpty) return;

    final cacheDir = await getTemporaryDirectory();
    final urisByAlbum = <int, Uri>{};
    for (final albumId in albumIds) {
      try {
        final bytes = await source.albumArt(albumId);
        if (bytes == null || bytes.isEmpty) continue;
        final file = File('${cacheDir.path}/art_$albumId.jpg');
        await file.writeAsBytes(bytes);
        urisByAlbum[albumId] = Uri.file(file.path);
      } catch (_) {
        // Unreadable cover: leave that album with the placeholder.
      }
    }
    if (urisByAlbum.isEmpty) return;

    final artUris = <int, Uri>{
      for (final track in tracks)
        if (track.albumId != null && urisByAlbum[track.albumId] != null)
          track.id: urisByAlbum[track.albumId]!,
    };
    handler.attachQueueArtwork(artUris);
  } catch (_) {
    // Artwork is a nicety; never surface it as a playback error.
  }
}

/// Builds a [MediaItem] from a track row.
///
/// The [MediaItem.id] is the playback source URI — the MediaStore content
/// URI on Android, a `file://` URI on desktop. That is what just_audio
/// actually plays, and it doubles as the stable key back to our track id.
MediaItem mediaItemForTrack(
  Track track, {
  TrackSourceResolver? resolver,
}) {
  final source = (resolver ?? defaultTrackSourceResolver()).resolve(
    id: track.id,
    folderPath: track.folderPath,
    fileName: track.fileName,
  );
  return MediaItem(
    id: source.toString(),
    title: track.title,
    artist: track.artist.isEmpty ? null : track.artist,
    album: track.album.isEmpty ? null : track.album,
    duration: track.durationMs > 0
        ? Duration(milliseconds: track.durationMs)
        : null,
    // The player's cover morph reads this back from the MediaItem; the queue
    // otherwise loses the DB's albumId by the time it reaches the shell.
    // `trackId` is the library row the source belongs to — the source URI
    // itself is platform-specific and cannot be parsed back into an id.
    extras: {
      'trackId': track.id,
      if (track.albumId != null) 'albumId': track.albumId,
    },
  );
}

/// Builds a [MediaItem] whose source is a video track's content URI, so
/// just_audio/ExoPlayer decodes the video file's audio track and
/// audio_service keeps it playing behind the lock screen / notification.
///
/// No MP3 conversion or ffmpeg is needed: ExoPlayer extracts the audio
/// track from the MP4 container directly. The full player shell renders it
/// like a song, and popping the video screen leaves just_audio in the
/// foreground session (the video screen only pauses music on open; it never
/// resumes/stops it on close).
///
/// Fetches the video's MediaStore thumbnail and writes it to a temp file so
/// the player shell can show it as cover art (via `artUri` /
/// `extras['artUrl']`).
Future<MediaItem> videoAsAudioMediaItem(WidgetRef ref, Track track) async {
  final extras = <String, dynamic>{
    'trackId': track.id,
    if (track.albumId != null) 'albumId': track.albumId,
  };

  // Fetch the video thumbnail from MediaStore and persist it to a temp file
  // so the player shell can display it as cover art.
  try {
    final channel = ref.read(mediaStoreChannelProvider);
    final thumb = await channel.getVideoThumb(track.id);
    if (thumb != null && thumb.isNotEmpty) {
      final cacheDir = await getTemporaryDirectory();
      final file = File('${cacheDir.path}/video_thumb_${track.id}.jpg');
      await file.writeAsBytes(thumb);
      final artUri = Uri.file(file.path);
      extras['artUrl'] = artUri.toString();
    }
  } catch (_) {
    // Thumbnail is a nicety — no cover is not a failure.
  }

  return MediaItem(
    id: ref
        .read(trackSourceResolverProvider)
        .resolve(
          id: track.id,
          folderPath: track.folderPath,
          fileName: track.fileName,
        )
        .toString(),
    title: track.title,
    artist: null,
    album: null,
    duration: track.durationMs > 0
        ? Duration(milliseconds: track.durationMs)
        : null,
    extras: extras,
  );
}

/// Replaces the queue with [track]'s audio track and starts playback.
///
/// [from] is the position to resume at (e.g. where the video left off).
/// Call this, then pop the video screen: the video engine is disposed on
/// exit and audio_service keeps the audio in the background notification.
Future<void> playVideoAsAudio(
  WidgetRef ref,
  Track track, {
  Duration from = Duration.zero,
}) async {
  ref.read(queueSessionProvider.notifier).cancel();
  final handler = ref.read(audioHandlerProvider);
  await handler.setQueueAndPlay([await videoAsAudioMediaItem(ref, track)]);
  if (from > Duration.zero) {
    await handler.seek(from);
  }
}

/// Queues [track] immediately after the current item without interrupting
/// playback (track action sheet → Play next).
Future<void> playNextTrack(WidgetRef ref, Track track) {
  return ref.read(audioHandlerProvider).addToQueue([
    mediaItemForTrack(track, resolver: ref.read(trackSourceResolverProvider)),
  ], playNext: true);
}

/// Appends [track] to the end of the current queue.
Future<void> addTrackToQueue(WidgetRef ref, Track track) {
  return ref.read(audioHandlerProvider).addToQueue([
    mediaItemForTrack(track, resolver: ref.read(trackSourceResolverProvider)),
  ]);
}

/// Starts a single track now, replacing the queue.
Future<void> playTrackNow(WidgetRef ref, Track track) {
  return playTracks(ref, [track]);
}

/// Whether the app chrome (PlayerShell) must render nothing at all.
///
/// The shell lives ABOVE the Navigator by design (M3), so it floats over
/// every route — correct for the library tabs (Lark's persistent minibar),
/// wrong for fullscreen experiences. The M7 video player flips this true in
/// initState and restores false in dispose; the shell early-returns
/// [SizedBox.shrink] while set. Any future fullscreen route (M8+) does the
/// same.
final shellHiddenProvider = NotifierProvider<ShellHiddenController, bool>(
  ShellHiddenController.new,
);

/// The current GoRouter location path (e.g. "/library", "/settings/theme",
/// "/playlist/42/add"). Updated whenever the router's configuration changes
/// (go/push/pop), via the delegate's ChangeNotifier notifications.
///
/// Falls back to empty string when the router is unavailable (e.g. widget
/// tests), so the player shell defaults to showing the pill.
final routeLocationProvider = NotifierProvider<RouteLocationController, String>(
  RouteLocationController.new,
);

class RouteLocationController extends Notifier<String> {
  @override
  String build() {
    final GoRouter router;
    try {
      router = ref.watch(appRouterProvider);
    } catch (_) {
      return '';
    }
    final delegate = router.routerDelegate;
    String readLocation() {
      // `currentConfiguration.uri` keeps only the base location when a route
      // is opened with imperative `push` (which is how Settings and most
      // detail pages are opened). `router.state` unwraps the top-most
      // ImperativeRouteMatch, so it reflects the page actually on screen.
      if (delegate.currentConfiguration.isEmpty) return '';
      final location = router.state.matchedLocation;
      return location.isEmpty ? '' : location;
    }

    void onChange() {
      final next = readLocation();
      if (next == state) return;
      // GoRouter notifies its listeners synchronously while the Router is
      // restoring its initial route inside a build/didChangeDependencies pass
      // (the very first attach can run outside a scheduled frame, so checking
      // SchedulerPhase is not reliable). Always defer the state write to a
      // microtask so it can never mutate a provider during a widget build.
      scheduleMicrotask(() {
        if (ref.mounted && next != state) state = next;
      });
    }

    delegate.addListener(onChange);
    ref.onDispose(() => delegate.removeListener(onChange));
    return readLocation();
  }
}

class ShellHiddenController extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool hidden) => state = hidden;
}
