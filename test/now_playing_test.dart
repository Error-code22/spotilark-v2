// Coverage for the now-playing redesign: the thin waveform seek bar and the
// full-player wiring (portrait / vinyl landscape) inside PlayerShell.
//
// The shell harness uses a fake PlaybackHandler + in-memory database so every
// callback can be observed without platform audio or a real drift file.
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/router/app_router.dart';
import 'package:spotilark/features/connect/presentation/connect_now_playing_status.dart';
import 'package:spotilark/features/equalizer/data/eq_controller.dart';
import 'package:spotilark/features/library/data/art_cache.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/data/library_repository.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';
import 'package:spotilark/features/lyrics/lrc_parser.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';
import 'package:spotilark/features/player/presentation/widgets/eq_panel.dart';
import 'package:spotilark/features/player/presentation/widgets/lyrics_page.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_player.dart';
import 'package:spotilark/features/player/presentation/widgets/now_playing_landscape.dart';
import 'package:spotilark/features/player/presentation/widgets/now_playing_portrait.dart';
import 'package:spotilark/features/player/presentation/widgets/now_playing_vinyl.dart';
import 'package:spotilark/features/player/presentation/widgets/queue_panel.dart';
import 'package:spotilark/features/player/presentation/widgets/track_waveform.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

import 'support/fake_library_scanner.dart';

class _FakeHandler implements PlaybackHandler {
  final List<String> calls = [];
  Duration currentPosition = Duration.zero;
  bool playing = false;

  @override
  Duration get position => currentPosition;

  @override
  bool get isPlayingAudio => playing;

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    currentPosition = position;
  }

  @override
  Future<void> skipToNext() async => calls.add('next');

  @override
  Future<void> skipToPrevious() async => calls.add('prev');

  @override
  Future<void> setSpeed(double speed) async => calls.add('speed:$speed');

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async =>
      calls.add('shuffle:${shuffleMode.name}');

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async =>
      calls.add('repeat:${repeatMode.name}');

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeLibraryRepository implements LibraryRepository {
  final favorites = <(int, bool)>[];

  @override
  Future<void> setTrackFavorite(int id, {required bool favorite}) async {
    favorites.add((id, favorite));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _OnlineOff extends LyricsOnlineController {
  @override
  bool build() => false;
}

Track _track({bool isFavorite = false}) => Track(
  id: 7,
  title: 'Test Song',
  artist: 'An Artist',
  album: 'Test Album',
  durationMs: 180000,
  sizeBytes: 0,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: 'audio/mpeg',
  isVideo: false,
  folderPath: '/music',
  fileName: 'test.mp3',
  isHidden: false,
  isUserHidden: false,
  playCount: 0,
  isFavorite: isFavorite,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  isHiddenSuppressed: false,
  isDeleted: false,
);

MediaItem _item() => MediaItem(
  id: 'test-1',
  title: 'Test Song',
  artist: 'An Artist',
  duration: const Duration(minutes: 3),
);

LrcDocument _syncedLyrics() => LrcParser.parse(
  '[00:00.00]First line\n'
  '[00:20.00]Second line\n'
  '[01:00.00]Third line\n',
);

List<Override> _overrides({
  required AppDatabase db,
  required _FakeHandler handler,
  required _FakeLibraryRepository repo,
  LibraryRepository? libraryRepository,
  MediaItem? item,
  Track? track,
  bool playing = false,
  Duration position = const Duration(seconds: 30),
  Duration? duration = const Duration(minutes: 3),
  LrcDocument? lyrics,
  bool desktop = false,
}) => [
  databaseProvider.overrideWithValue(db),
  audioHandlerProvider.overrideWithValue(handler),
  libraryRepositoryProvider.overrideWithValue(libraryRepository ?? repo),
  // Tests run on a Windows host; default to the mobile pill so the desktop
  // marquee/panel layout is opt-in per test.
  miniPlayerDesktopProvider.overrideWithValue(desktop),
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(item)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState(playing: playing)),
  ),
  currentTrackProvider.overrideWith((ref) => Stream<Track?>.value(track)),
  queueProvider.overrideWith(
    (ref) => Stream<List<MediaItem>>.value(const [
      MediaItem(id: 'q1', title: 'Queue One'),
      MediaItem(id: 'q2', title: 'Queue Two'),
    ]),
  ),
  positionTickerProvider.overrideWith(
    (ref) => Stream<Duration>.value(position),
  ),
  playbackDurationProvider.overrideWith(
    (ref) => Stream<Duration?>.value(duration),
  ),
  lyricsForTrackProvider.overrideWith((ref, itemId) async => lyrics),
  albumArtProvider.overrideWith((ref, albumId) async => null),
  lyricsOnlineProvider.overrideWith(_OnlineOff.new),
  eqPlatformSupportedProvider.overrideWithValue(true),
  eqSessionIdProvider.overrideWith((ref) => Stream<int?>.value(null)),
  connectNowPlayingStatusProvider.overrideWithValue(null),
];

Widget _app(List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: const MaterialApp(
    home: PlayerShell(child: Scaffold(body: Text('LIBRARY CONTENT'))),
  ),
);

double _nowPlayingOpacity(WidgetTester tester) {
  final host = find.byWidgetPredicate(
    (widget) => widget is PortraitNowPlaying || widget is VinylNowPlaying,
  );
  if (host.evaluate().isEmpty) return 0;
  final opacities = tester.widgetList<Opacity>(
    find.ancestor(of: host, matching: find.byType(Opacity)),
  );
  expect(
    opacities,
    isNotEmpty,
    reason: 'the now-playing face must sit under an Opacity',
  );
  return opacities.first.opacity;
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required List<Override> overrides,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(_app(overrides));
  await tester.pumpAndSettle();
}

Future<void> _expand(WidgetTester tester) async {
  final size = tester.getSize(find.byType(PlayerShell));
  await tester.tapAt(Offset(20, size.height - 32));
  await tester.pumpAndSettle();
}

/// Desktop shell harness matching the real app: PlayerShell sits in
/// MaterialApp.builder ABOVE the router Navigator. Used by tests that open a
/// modal sheet from the pill (a context above the Navigator has no
/// Navigator ancestor of its own).
Future<void> _pumpRouterShell(
  WidgetTester tester, {
  required List<Override> overrides,
}) async {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('LIBRARY CONTENT')),
      ),
    ],
  );
  addTearDown(router.dispose);
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...overrides, appRouterProvider.overrideWithValue(router)],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) =>
            PlayerShell(child: child ?? const SizedBox.shrink()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Unmount the shell, then close the database with fake time advanced so
/// drift's stream-cache timers can fire instead of deadlocking `close()`.
Future<void> _closeLocalDb(WidgetTester tester, AppDatabase database) async {
  await tester.pumpWidget(const SizedBox());
  final closing = database.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  group('ThinWaveformSeekBar', () {
    testWidgets('labels position and duration and seeks on tap', (
      tester,
    ) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ThinWaveformSeekBar(
                  position: const Duration(seconds: 25),
                  duration: const Duration(seconds: 100),
                  samples: const [0.2, 0.9, 0.4, 1.0, 0.3],
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('0:25'), findsOneWidget);
      expect(find.text('1:40'), findsOneWidget);

      final rect = tester.getRect(find.byType(ThinWaveformSeekBar));
      await tester.tapAt(Offset(rect.left + rect.width / 2, rect.top + 20));
      expect(seeks, hasLength(1));
      expect(seeks.single.inMilliseconds, closeTo(50000, 1000));
      expect(tester.takeException(), isNull);
    });

    testWidgets('horizontal drag updates locally and seeks once on release', (
      tester,
    ) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: ThinWaveformSeekBar(
                  position: const Duration(seconds: 10),
                  duration: const Duration(seconds: 100),
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      );

      final rect = tester.getRect(find.byType(ThinWaveformSeekBar));
      final gesture = await tester.startGesture(
        Offset(rect.left + 30, rect.top + 20),
      );
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(seeks, isEmpty, reason: 'no seek while the finger is down');
      await gesture.moveBy(const Offset(90, 0));
      await tester.pump();
      expect(seeks, isEmpty, reason: 'drag updates stay local until release');

      await gesture.up();
      await tester.pump();
      expect(seeks, hasLength(1));
      expect(seeks.single.inMilliseconds, greaterThan(60000));
      expect(tester.takeException(), isNull);
    });

    testWidgets('zero duration is safe', (tester) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: ThinWaveformSeekBar(
                  position: const Duration(seconds: 5),
                  duration: Duration.zero,
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('0:05'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget);
      final rect = tester.getRect(find.byType(ThinWaveformSeekBar));
      await tester.tapAt(Offset(rect.right - 10, rect.top + 20));
      expect(seeks, hasLength(1));
      expect(seeks.single, Duration.zero);
      expect(tester.takeException(), isNull);
    });

    testWidgets('inlineLabels puts position and duration at the wave ends', (
      tester,
    ) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ThinWaveformSeekBar(
                  position: const Duration(seconds: 25),
                  duration: const Duration(seconds: 100),
                  samples: const [0.2, 0.9, 0.4, 1.0, 0.3],
                  inlineLabels: true,
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('0:25'), findsOneWidget);
      expect(find.text('1:40'), findsOneWidget);
      final wavePaint = tester.getRect(
        find.descendant(
          of: find.byType(ThinWaveformSeekBar),
          matching: find.byType(CustomPaint),
        ),
      );
      final pos = tester.getRect(find.text('0:25'));
      final dur = tester.getRect(find.text('1:40'));
      expect(pos.right, lessThanOrEqualTo(wavePaint.left - 5.5));
      expect(dur.left, greaterThanOrEqualTo(wavePaint.right + 5.5));
      expect(pos.center.dy, closeTo(wavePaint.center.dy, 1));
      expect(dur.center.dy, closeTo(wavePaint.center.dy, 1));
      // The labels reserve equal gutters, so the waveform stays centred.
      final bar = tester.getRect(find.byType(ThinWaveformSeekBar));
      expect(wavePaint.center.dx, closeTo(bar.center.dx, 0.5));

      await tester.tapAt(
        Offset(wavePaint.left + wavePaint.width / 2, wavePaint.center.dy),
      );
      expect(seeks, hasLength(1));
      expect(seeks.single.inMilliseconds, closeTo(50000, 1000));
      expect(tester.takeException(), isNull);
    });
  });

  group('NowPlayingCoverStyleController', () {
    test('defaults to vinyl and persists the chosen cover style', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final first = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(first.dispose);
      expect(
        first.read(nowPlayingCoverStyleProvider),
        NowPlayingCoverStyle.vinyl,
      );

      first
          .read(nowPlayingCoverStyleProvider.notifier)
          .set(NowPlayingCoverStyle.square);
      expect(
        first.read(nowPlayingCoverStyleProvider),
        NowPlayingCoverStyle.square,
      );

      // The DB write is fire-and-forget; wait for it, then a fresh container
      // restores the saved choice at boot.
      const key = 'settings.player.coverStyle';
      final store = AppSettingsStore(db);
      for (var i = 0; i < 50; i++) {
        if (await store.get(key) == 'square') break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await store.get(key), 'square');

      final second = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(second.dispose);
      await second.read(nowPlayingCoverStyleProvider.notifier).restore();
      expect(
        second.read(nowPlayingCoverStyleProvider),
        NowPlayingCoverStyle.square,
      );
    });
  });

  testWidgets('VinylNowPlaying toggles cover style and fires artist action', (
    tester,
  ) async {
    final changes = <NowPlayingCoverStyle>[];
    var artistTaps = 0;
    Widget build(NowPlayingCoverStyle style) => MaterialApp(
      home: Scaffold(
        body: VinylNowPlaying(
          title: 'Test Song',
          artist: 'Ruth B.',
          position: Duration.zero,
          duration: const Duration(minutes: 3),
          isPlaying: false,
          coverStyle: style,
          onCoverStyleChanged: changes.add,
          onMoreAboutArtist: () => artistTaps++,
          onPlayPause: () {},
          onNext: () {},
          onPrevious: () {},
          onSeek: (_) {},
          onBack10: () {},
          onForward10: () {},
          onCollapse: () {},
        ),
      ),
    );

    await tester.pumpWidget(build(NowPlayingCoverStyle.vinyl));
    expect(find.byType(VinylDisc), findsOneWidget);
    expect(
      find.byKey(const ValueKey('now-playing-square-cover')),
      findsNothing,
    );
    expect(find.text('More about Ruth B.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cover-style-square')));
    expect(changes, [NowPlayingCoverStyle.square]);
    await tester.pumpWidget(build(changes.last));
    expect(find.byType(VinylDisc), findsNothing);
    expect(
      find.byKey(const ValueKey('now-playing-square-cover')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('more-about-artist')));
    expect(artistTaps, 1);
    expect(tester.takeException(), isNull);
  });

  group('now-playing wiring in PlayerShell', () {
    late AppDatabase db;
    late _FakeHandler handler;
    late _FakeLibraryRepository repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      handler = _FakeHandler();
      repo = _FakeLibraryRepository();
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('portrait routes every callback to the shell/handler', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          lyrics: _syncedLyrics(),
        ),
      );

      await _expand(tester);

      expect(find.byType(PortraitNowPlaying), findsOneWidget);
      expect(find.byType(VinylNowPlaying), findsNothing);
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));
      expect(
        tester
            .widget<PortraitNowPlaying>(find.byType(PortraitNowPlaying))
            .samples,
        waveformForTrack(_item().id),
      );
      expect(tester.takeException(), isNull);

      // Position 0:30 / duration 3:00 plus the three synced lyric lines around
      // the active line at 0:30 (second line).
      expect(find.text('0:30'), findsOneWidget);
      expect(find.text('3:00'), findsOneWidget);
      final card = find.byKey(const ValueKey('lyrics-card'));
      expect(
        find.descendant(of: card, matching: find.text('First line')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Second line')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Third line')),
        findsOneWidget,
      );

      // Play / next / previous.
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      expect(handler.calls, contains('play'));

      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.pump();
      expect(handler.calls, contains('next'));

      await tester.tap(find.byIcon(Icons.skip_previous_rounded));
      await tester.pump();
      expect(handler.calls, contains('prev'));

      // Waveform tap seeks to half the duration.
      final bar = tester.getRect(find.byType(ThinWaveformSeekBar));
      await tester.tapAt(Offset(bar.left + bar.width / 2, bar.top + 20));
      await tester.pump();
      expect(handler.calls.last, 'seek:90000');

      // ±10 s are computed off the live ticker (0:30) and clamped.
      await tester.tap(find.byIcon(Icons.forward_10_rounded));
      await tester.pump();
      expect(handler.calls.last, 'seek:40000');

      await tester.tap(find.byIcon(Icons.replay_10_rounded));
      await tester.pump();
      expect(handler.calls.last, 'seek:20000');

      // Favorite writes through the library repository.
      await tester.tap(find.byKey(const ValueKey('detail-heart')));
      await tester.pump();
      expect(repo.favorites, [(7, true)]);

      // Speed pill cycles 1.0x → 1.25x and applies it to the handler.
      await tester.tap(find.byKey(const ValueKey('speed-tab')));
      await tester.pump();
      expect(handler.calls, contains('speed:1.25'));
      expect(find.text('1.25x'), findsOneWidget);
      // Let the snackbar/toast timers expire.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // Repeat pill cycles all → one and applies both repeat/shuffle modes.
      await tester.tap(find.byKey(const ValueKey('mode-tab')));
      await tester.pump();
      expect(handler.calls, contains('shuffle:none'));
      expect(handler.calls, contains('repeat:one'));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // Lyrics pill toggles the inline card locally.
      expect(find.byKey(const ValueKey('lyrics-card')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lyrics-tab')));
      await tester.pump();
      expect(find.byKey(const ValueKey('lyrics-card')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('lyrics-tab')));
      await tester.pump();
      expect(find.byKey(const ValueKey('lyrics-card')), findsOneWidget);

      final size = tester.getSize(find.byType(PlayerShell));

      // Equalizer pill opens the sub-page with the compact header.
      await tester.tap(find.byKey(const ValueKey('eq-tab')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(EqPanel)).dy,
        lessThan(size.height * 0.5),
      );
      expect(find.text('Start playing to use the equalizer'), findsOneWidget);
      expect(find.byKey(const ValueKey('play-top')), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(EqPanel)).dy,
        greaterThanOrEqualTo(size.height - 1),
      );
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // Queue pill opens the queue panel.
      await tester.tap(find.byKey(const ValueKey('queue-tab')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(QueuePanel)).dy,
        lessThan(size.height * 0.75),
      );
      expect(find.text('Queue One'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(QueuePanel)).dy,
        greaterThanOrEqualTo(size.height - 1),
      );

      // Track more opens the actions sheet.
      await tester.tap(find.byKey(const ValueKey('track-more')));
      await tester.pumpAndSettle();
      expect(find.text('Add to playlist'), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // Tapping the lyric card opens the full-screen lyrics page.
      await tester.tap(find.byKey(const ValueKey('lyrics-card')));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(LyricsPage)).dy,
        lessThan(size.height * 0.6),
      );
      expect(
        find.descendant(
          of: find.byType(LyricsPage),
          matching: find.text('First line'),
        ),
        findsWidgets,
      );
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byType(LyricsPage)).dy,
        greaterThanOrEqualTo(size.height),
      );
      expect(_nowPlayingOpacity(tester), greaterThan(0.9));

      // Back closes the expanded player and unmounts the now-playing tree.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(PortraitNowPlaying), findsNothing);
      expect(_nowPlayingOpacity(tester), lessThan(0.1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('playing state shows pause and calls handler.pause', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          playing: true,
          lyrics: _syncedLyrics(),
        ),
      );
      await _expand(tester);

      expect(find.byType(PortraitNowPlaying), findsOneWidget);
      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pump();
      expect(handler.calls, contains('pause'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('±10 s clamps at the start and at the end of the track', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          position: const Duration(seconds: 5),
          lyrics: _syncedLyrics(),
        ),
      );
      await _expand(tester);

      await tester.tap(find.byIcon(Icons.replay_10_rounded));
      await tester.pump();
      expect(handler.calls.last, 'seek:0');
      expect(tester.takeException(), isNull);
    });

    testWidgets('forward 10 s stops at the duration boundary', (tester) async {
      await _pumpShell(
        tester,
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          position: const Duration(minutes: 2, seconds: 55),
          lyrics: _syncedLyrics(),
        ),
      );
      await _expand(tester);

      await tester.tap(find.byIcon(Icons.forward_10_rounded));
      await tester.pump();
      expect(handler.calls.last, 'seek:180000');
      expect(tester.takeException(), isNull);
    });

    testWidgets('rotating to landscape swaps to the vinyl layout and back', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          lyrics: _syncedLyrics(),
        ),
      );
      await _expand(tester);
      expect(find.byType(PortraitNowPlaying), findsOneWidget);

      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(find.byType(VinylNowPlaying), findsOneWidget);
      expect(find.byType(PortraitNowPlaying), findsNothing);
      expect(find.byKey(const ValueKey('lyrics-card')), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.byType(PortraitNowPlaying), findsOneWidget);
      expect(find.byType(VinylNowPlaying), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('landscape vinyl spins while playing and pauses on tap', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        size: const Size(900, 420),
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          playing: true,
          lyrics: _syncedLyrics(),
        ),
      );

      // The spinning VinylDisc repeats forever while playing, so use fixed
      // pumps instead of pumpAndSettle.
      final size = tester.getSize(find.byType(PlayerShell));
      await tester.tapAt(Offset(20, size.height - 32));
      // pump() runs the post-frame expand request, the next pump starts the
      // controller ticker, and the last advances past the 600 ms animation.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(VinylNowPlaying), findsOneWidget);
      expect(find.byType(PortraitNowPlaying), findsNothing);
      expect(
        tester.widget<VinylDisc>(find.byType(VinylDisc)).secondsPerTurn,
        greaterThanOrEqualTo(8.0),
      );
      expect(
        tester.widget<VinylNowPlaying>(find.byType(VinylNowPlaying)).samples,
        waveformForTrack(_item().id),
      );
      expect(find.text('0:30'), findsOneWidget);
      expect(find.text('3:00'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.pump();
      expect(handler.calls, contains('pause'));
      expect(tester.takeException(), isNull);

      // Unmount to dispose the repeating vinyl ticker.
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets(
      'landscape: cover style toggle swaps vinyl for square and artist '
      'button collapses to open the artist',
      (tester) async {
        await _pumpShell(
          tester,
          size: const Size(900, 420),
          overrides: _overrides(
            db: db,
            handler: handler,
            repo: repo,
            item: _item(),
            track: _track(),
            lyrics: _syncedLyrics(),
          ),
        );
        await _expand(tester);

        expect(find.byType(VinylNowPlaying), findsOneWidget);
        expect(find.byType(VinylDisc), findsOneWidget);
        expect(
          find.byKey(const ValueKey('now-playing-square-cover')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('cover-style-switch')),
          findsOneWidget,
        );
        expect(find.text('More about An Artist'), findsOneWidget);
        expect(find.byKey(const ValueKey('more-about-artist')), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to the plain square cover: the spinning vinyl is unmounted
        // and the provider remembers the choice.
        await tester.tap(find.byKey(const ValueKey('cover-style-square')));
        await tester.pumpAndSettle();
        expect(find.byType(VinylDisc), findsNothing);
        final square = find.byKey(const ValueKey('now-playing-square-cover'));
        expect(square, findsOneWidget);
        final squareRect = tester.getRect(square);
        expect(squareRect.width, closeTo(squareRect.height, 0.5));
        expect(squareRect.width, greaterThan(100));
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PlayerShell)),
        );
        expect(
          container.read(nowPlayingCoverStyleProvider),
          NowPlayingCoverStyle.square,
        );
        expect(tester.takeException(), isNull);

        // And back to the vinyl record.
        await tester.tap(find.byKey(const ValueKey('cover-style-vinyl')));
        await tester.pumpAndSettle();
        expect(find.byType(VinylDisc), findsOneWidget);
        expect(square, findsNothing);
        expect(
          container.read(nowPlayingCoverStyleProvider),
          NowPlayingCoverStyle.vinyl,
        );

        // The artist action collapses the full player so the pushed artist
        // screen is not covered (the harness has no router navigator).
        await tester.tap(find.byKey(const ValueKey('more-about-artist')));
        await tester.pumpAndSettle();
        expect(_nowPlayingOpacity(tester), lessThan(0.1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'desktop: pill toggles the right-side panel, zoom opens landscape, '
      'collapse returns to the panel',
      (tester) async {
        await _pumpShell(
          tester,
          size: const Size(1280, 800),
          overrides: _overrides(
            db: db,
            handler: handler,
            repo: repo,
            item: _item(),
            track: _track(),
            lyrics: _syncedLyrics(),
            desktop: true,
          ),
        );

        expect(
          find.byKey(const ValueKey('desktop-now-playing-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('desktop-now-playing-panel')),
          findsNothing,
        );
        expect(find.byType(PortraitNowPlaying), findsNothing);
        expect(find.byType(VinylNowPlaying), findsNothing);
        final fullWidth = tester.getSize(find.byType(Scaffold).first).width;
        expect(fullWidth, closeTo(1280, 1));

        // Desktop pill spans side-to-side with a 16dp edge margin.
        final pillRect = tester.getRect(
          find.byKey(const ValueKey('mini-pill')),
        );
        expect(pillRect.left, closeTo(16, 0.5));
        expect(pillRect.right, closeTo(1280 - 16, 0.5));

        // Open the docked panel from the desktop pill button.
        await tester.tap(
          find.byKey(const ValueKey('desktop-now-playing-toggle')),
        );
        await tester.pumpAndSettle();
        final panel = find.byKey(const ValueKey('desktop-now-playing-panel'));
        expect(panel, findsOneWidget);
        expect(find.byType(PortraitNowPlaying), findsOneWidget);
        expect(find.byType(VinylNowPlaying), findsNothing);

        // Compact right panel omits the waveform/time labels, transport row
        // and favorite heart; all of those live in the bottom pill now.
        expect(
          find.descendant(
            of: panel,
            matching: find.byType(ThinWaveformSeekBar),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: panel,
            matching: find.byKey(const ValueKey('detail-heart')),
          ),
          findsNothing,
        );
        for (final icon in const [
          Icons.replay_10_rounded,
          Icons.skip_previous_rounded,
          Icons.play_arrow_rounded,
          Icons.skip_next_rounded,
          Icons.forward_10_rounded,
        ]) {
          expect(
            find.descendant(of: panel, matching: find.byIcon(icon)),
            findsNothing,
            reason: '$icon should be in the pill, not the compact panel',
          );
        }
        expect(pillRect.left, closeTo(16, 0.5));
        expect(pillRect.right, closeTo(1280 - 16, 0.5));
        expect(
          find.byKey(const ValueKey('desktop-pill-waveform')),
          findsOneWidget,
        );
        expect(find.text('0:30'), findsOneWidget);
        expect(find.text('3:00'), findsOneWidget);
        expect(find.byKey(const ValueKey('desktop-pill-play')), findsOneWidget);

        final rect = tester.getRect(panel);
        // Floating rounded window: inset from every edge, clears the pill.
        expect(rect.right, closeTo(1268, 0.5));
        expect(rect.top, closeTo(12, 0.5));
        expect(rect.width, inInclusiveRange(320, 420));
        final stripTop = tester.getRect(find.byType(MiniPlayer)).top;
        expect(rect.bottom, closeTo(stripTop - 12, 1));
        final container = tester.widget<AnimatedContainer>(panel);
        final decoration = container.decoration! as BoxDecoration;
        expect(decoration.borderRadius, BorderRadius.circular(28));
        expect(decoration.border, isNotNull);
        expect(decoration.boxShadow, isNotEmpty);
        expect(
          tester
              .widget<PortraitNowPlaying>(find.byType(PortraitNowPlaying))
              .samples,
          waveformForTrack(_item().id),
        );
        // The compact panel cover is the hero: square and noticeably larger
        // than the old 34%-of-height size.
        final coverRect = tester.getRect(
          find.descendant(
            of: panel,
            matching: find.byKey(const ValueKey('now-playing-cover')),
          ),
        );
        expect(coverRect.width, closeTo(coverRect.height, 0.5));
        expect(
          coverRect.height,
          greaterThan(rect.height * 0.4),
          reason: 'compact panel cover should fill its larger share',
        );
        // Route content reserves the panel's width plus its outer margin so
        // the floating window docks beside the content instead of covering it.
        expect(
          tester.getSize(find.byType(Scaffold).first).width,
          closeTo(1280 - rect.width - 12, 1),
        );

        // The panel's zoom button opens the full-screen landscape player.
        expect(find.byKey(const ValueKey('zoom-player')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('zoom-player')));
        await tester.pumpAndSettle();
        expect(find.byType(VinylNowPlaying), findsOneWidget);
        // The panel unmounts once the full player is up, so only one
        // now-playing tree (and one set of keys/tickers) is live.
        expect(find.byType(PortraitNowPlaying), findsNothing);
        expect(_nowPlayingOpacity(tester), greaterThan(0.9));

        // Collapsing the full player drops back to the still-open panel.
        await tester.tap(
          find.descendant(
            of: find.byType(VinylNowPlaying),
            matching: find.byTooltip('Collapse player'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(VinylNowPlaying), findsNothing);
        expect(find.byType(PortraitNowPlaying), findsOneWidget);
        expect(
          find.byKey(const ValueKey('desktop-now-playing-panel')),
          findsOneWidget,
        );

        // The pill button contracts the panel again.
        await tester.tap(
          find.byKey(const ValueKey('desktop-now-playing-toggle')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('desktop-now-playing-panel')),
          findsNothing,
        );
        expect(find.byType(PortraitNowPlaying), findsNothing);
        expect(
          tester.getSize(find.byType(Scaffold).first).width,
          closeTo(1280, 1),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'desktop: pill spans width and drives waveform, transport, ±10s and like',
      (tester) async {
        await _pumpShell(
          tester,
          size: const Size(1280, 800),
          overrides: _overrides(
            db: db,
            handler: handler,
            repo: repo,
            item: _item(),
            track: _track(),
            desktop: true,
          ),
        );

        final pillRect = tester.getRect(
          find.byKey(const ValueKey('mini-pill')),
        );
        expect(pillRect.left, closeTo(16, 0.5));
        expect(pillRect.right, closeTo(1264, 0.5));
        expect(pillRect.width, closeTo(1248, 0.5));

        expect(
          find.byKey(const ValueKey('desktop-pill-waveform')),
          findsOneWidget,
        );
        expect(find.text('0:30'), findsOneWidget);
        expect(find.text('3:00'), findsOneWidget);
        for (final key in const [
          'desktop-pill-back10',
          'desktop-pill-prev',
          'desktop-pill-play',
          'desktop-pill-next',
          'desktop-pill-forward10',
          'desktop-pill-favorite',
          'desktop-pill-add-playlist',
          'desktop-now-playing-toggle',
        ]) {
          expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
        }

        await tester.tap(find.byKey(const ValueKey('desktop-pill-play')));
        await tester.pump();
        expect(handler.calls, contains('play'));

        await tester.tap(find.byKey(const ValueKey('desktop-pill-next')));
        await tester.pump();
        expect(handler.calls, contains('next'));

        await tester.tap(find.byKey(const ValueKey('desktop-pill-prev')));
        await tester.pump();
        expect(handler.calls, contains('prev'));

        // Waveform tap seeks to half the duration.
        final wave = tester.getRect(
          find.byKey(const ValueKey('desktop-pill-waveform')),
        );
        final wavePaint = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('desktop-pill-waveform')),
            matching: find.byType(CustomPaint),
          ),
        );
        // The waveform itself is centred in the pill, no wider than 340 and
        // shorter than the old 30 px. Its time labels flank the ends inline;
        // the transport sits centred directly above it, the heart is held a
        // clear distance away on the left, and the add button + panel toggle
        // anchor the right wing.
        expect(wavePaint.width, closeTo(340, 0.5));
        expect(wavePaint.height, closeTo(22, 0.5));
        expect(wavePaint.center.dx, closeTo(pillRect.center.dx, 1));
        expect(
          wave.center.dx,
          closeTo(pillRect.center.dx, 1),
          reason: 'the whole inline waveform row stays centred',
        );
        final posLabel = tester.getRect(find.text('0:30'));
        final durLabel = tester.getRect(find.text('3:00'));
        expect(posLabel.right, lessThanOrEqualTo(wavePaint.left - 5.5));
        expect(durLabel.left, greaterThanOrEqualTo(wavePaint.right + 5.5));
        expect(posLabel.center.dy, closeTo(wavePaint.center.dy, 1));
        expect(durLabel.center.dy, closeTo(wavePaint.center.dy, 1));
        final transportRects = [
          for (final key in const [
            'desktop-pill-back10',
            'desktop-pill-prev',
            'desktop-pill-play',
            'desktop-pill-next',
            'desktop-pill-forward10',
          ])
            tester.getRect(find.byKey(ValueKey(key))),
        ];
        for (final control in transportRects) {
          expect(control.bottom, lessThanOrEqualTo(wavePaint.top + 0.5));
          expect(control.left, greaterThanOrEqualTo(wavePaint.left - 0.5));
          expect(control.right, lessThanOrEqualTo(wavePaint.right + 0.5));
        }
        expect(
          transportRects[2].center.dx,
          closeTo(wavePaint.center.dx, 1),
          reason: 'play/pause is centred above the waveform',
        );
        expect(
          (transportRects.first.left + transportRects.last.right) / 2,
          closeTo(wavePaint.center.dx, 1),
          reason: 'the transport row is centred above the waveform',
        );
        final heart = tester.getRect(
          find.byKey(const ValueKey('desktop-pill-favorite')),
        );
        expect(heart.right, lessThanOrEqualTo(wavePaint.left + 0.5));
        expect(
          wavePaint.left - heart.right,
          greaterThan(24),
          reason: 'the heart sits further from the wave than the old 6px gap',
        );
        expect(pillRect.contains(heart.topLeft), isTrue);
        expect(pillRect.contains(heart.bottomRight), isTrue);
        final toggle = tester.getRect(
          find.byKey(const ValueKey('desktop-now-playing-toggle')),
        );
        expect(toggle.left, greaterThanOrEqualTo(wavePaint.right - 0.5));
        expect(pillRect.contains(toggle.topLeft), isTrue);
        expect(pillRect.contains(toggle.bottomRight), isTrue);
        final add = tester.getRect(
          find.byKey(const ValueKey('desktop-pill-add-playlist')),
        );
        expect(add.left, greaterThanOrEqualTo(wavePaint.right - 0.5));
        expect(add.right, lessThanOrEqualTo(toggle.left + 0.5));
        expect(pillRect.contains(add.topLeft), isTrue);
        expect(pillRect.contains(add.bottomRight), isTrue);
        final pillArt = tester.widget<AlbumArt>(
          find.descendant(
            of: find.byKey(const ValueKey('mini-pill')),
            matching: find.byType(AlbumArt),
          ),
        );
        expect(pillArt.size, 60, reason: 'desktop cover grew from 38 to 60');
        expect(find.text('Test Song'), findsOneWidget);
        expect(find.text('An Artist'), findsOneWidget);
        await tester.tapAt(Offset(wavePaint.center.dx, wavePaint.center.dy));
        await tester.pump();
        expect(handler.calls.last, 'seek:90000');

        await tester.tap(find.byKey(const ValueKey('desktop-pill-forward10')));
        await tester.pump();
        expect(handler.calls.last, 'seek:40000');

        await tester.tap(find.byKey(const ValueKey('desktop-pill-back10')));
        await tester.pump();
        expect(handler.calls.last, 'seek:20000');

        await tester.tap(find.byKey(const ValueKey('desktop-pill-favorite')));
        await tester.pump();
        expect(repo.favorites, [(7, true)]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('desktop: + adds the current local song to a playlist', (
      tester,
    ) async {
      final localDb = AppDatabase.forTesting(NativeDatabase.memory());
      try {
        final realRepo = LibraryRepository(localDb, scannerFromMaps());
        final playlistId = await localDb.createPlaylist('Road trip');
        await localDb.applyScan([
          TracksCompanion.insert(
            id: const Value(7),
            title: 'Test Song',
            artist: const Value('An Artist'),
            album: const Value('Test Album'),
            durationMs: const Value(180000),
          ),
        ]);
        await _pumpRouterShell(
          tester,
          overrides: _overrides(
            db: localDb,
            handler: handler,
            repo: repo,
            libraryRepository: realRepo,
            item: _item(),
            track: _track(),
            desktop: true,
          ),
        );

        await tester.tap(
          find.byKey(const ValueKey('desktop-pill-add-playlist')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Add to playlist'), findsOneWidget);
        expect(find.text('Road trip'), findsOneWidget);
        await tester.tap(find.text('Road trip'));
        await tester.pumpAndSettle();
        expect(find.text('Added to Road trip'), findsOneWidget);

        final entries = await localDb.select(localDb.playlistEntries).get();
        expect(entries, hasLength(1));
        expect(entries.single.playlistId, playlistId);
        expect(entries.single.sourceKey, 'local:7');
        expect(entries.single.trackId, 7);
        expect(tester.takeException(), isNull);
      } finally {
        await _closeLocalDb(tester, localDb);
      }
    });

    testWidgets(
      'desktop: + adds an imported YouTube song and reports duplicates',
      (tester) async {
        final localDb = AppDatabase.forTesting(NativeDatabase.memory());
        try {
          final realRepo = LibraryRepository(localDb, scannerFromMaps());
          final playlistId = await localDb.createPlaylist('Road trip');
          final online = MediaItem(
            id: 'youtube:dQw4w9WgXcQ',
            title: 'Imported Song',
            artist: 'Uploader',
            duration: const Duration(seconds: 212),
            extras: <String, dynamic>{
              'source': 'youtube',
              'videoId': 'dQw4w9WgXcQ',
              'artUrl': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
            },
          );
          await _pumpRouterShell(
            tester,
            overrides: _overrides(
              db: localDb,
              handler: handler,
              repo: repo,
              libraryRepository: realRepo,
              item: online,
              track: null,
              desktop: true,
            ),
          );

          await tester.tap(
            find.byKey(const ValueKey('desktop-pill-add-playlist')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Road trip'));
          await tester.pumpAndSettle();
          expect(find.text('Added to Road trip'), findsOneWidget);

          var entries = await localDb.select(localDb.playlistEntries).get();
          expect(entries, hasLength(1));
          expect(entries.single.playlistId, playlistId);
          expect(entries.single.sourceKey, 'youtube:dQw4w9WgXcQ');
          expect(entries.single.trackId, isNull);
          expect(entries.single.videoId, 'dQw4w9WgXcQ');
          expect(entries.single.title, 'Imported Song');
          expect(entries.single.uploader, 'Uploader');
          expect(entries.single.durationMs, 212000);
          expect(entries.single.thumbnailUrl, contains('dQw4w9WgXcQ'));

          // Adding the same song again reports it is already there.
          await tester.tap(
            find.byKey(const ValueKey('desktop-pill-add-playlist')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Road trip'));
          await tester.pumpAndSettle();
          expect(find.text('Already in Road trip'), findsOneWidget);
          entries = await localDb.select(localDb.playlistEntries).get();
          expect(entries, hasLength(1));
          expect(tester.takeException(), isNull);
        } finally {
          await _closeLocalDb(tester, localDb);
        }
      },
    );

    testWidgets(
      'desktop: panel sub-pages zoom to the full player and back unwinds',
      (tester) async {
        await _pumpShell(
          tester,
          size: const Size(1280, 720),
          overrides: _overrides(
            db: db,
            handler: handler,
            repo: repo,
            item: _item(),
            track: _track(),
            lyrics: _syncedLyrics(),
            desktop: true,
          ),
        );

        await tester.tap(
          find.byKey(const ValueKey('desktop-now-playing-toggle')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PortraitNowPlaying), findsOneWidget);

        // Queue from the panel is a full-player sub-page: opening it zooms
        // the full landscape player so the page has a surface to slide over.
        await tester.tap(find.byKey(const ValueKey('queue-tab')));
        await tester.pumpAndSettle();
        expect(find.byType(VinylNowPlaying), findsOneWidget);
        expect(find.text('Queue One'), findsOneWidget);
        final fullSize = tester.getSize(find.byType(PlayerShell));
        expect(
          tester.getTopLeft(find.byType(QueuePanel)).dy,
          lessThan(fullSize.height * 0.75),
        );

        // Back #1 closes queue, still full-screen; #2 collapses to the
        // panel; #3 contracts the panel.
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(VinylNowPlaying), findsOneWidget);
        expect(find.byType(PortraitNowPlaying), findsNothing);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(VinylNowPlaying), findsNothing);
        expect(find.byType(PortraitNowPlaying), findsOneWidget);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(PortraitNowPlaying), findsNothing);
        expect(
          find.byKey(const ValueKey('desktop-now-playing-panel')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('mobile: pill has no desktop panel toggle or panel', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        overrides: _overrides(
          db: db,
          handler: handler,
          repo: repo,
          item: _item(),
          track: _track(),
          lyrics: _syncedLyrics(),
        ),
      );

      expect(
        find.byKey(const ValueKey('desktop-now-playing-toggle')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('desktop-now-playing-panel')),
        findsNothing,
      );
      expect(find.byType(PortraitNowPlaying), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
