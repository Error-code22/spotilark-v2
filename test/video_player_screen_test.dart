// M7 — VideoPlayerScreen against a fake engine.
//
// A real media_kit Player loads native libmpv (absent under `flutter test`),
// so the screen is exercised through the VideoEngine seam: the factory is
// overridden with a fake, streams are emitted manually, and every assertion
// is about wiring — open paths, transport routing, skip/auto-advance, the
// error overlay, orientation + shell-hidden restore on dispose.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart' show PlaybackHandler;
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';
import 'package:spotilark/features/video/data/video_engine.dart';
import 'package:spotilark/features/video/presentation/video_player_screen.dart';

Track _video(int id, String fileName) => Track(
  id: id,
  title: 'Vid $id',
  artist: '',
  album: '',
  durationMs: 181000,
  sizeBytes: 0,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: 'video/mp4',
  isVideo: true,
  folderPath: '/storage/emulated/0/DCIM',
  fileName: fileName,
  isHidden: false,
  isUserHidden: false,
  isFavorite: false,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  isHiddenSuppressed: false,
  playCount: 0,
  isDeleted: false,
);

final _videos = [_video(1, 'a.mp4'), _video(2, 'b.mkv'), _video(3, 'c.avi')];

const _brightnessChannel = MethodChannel(
  'github.com/aaassseee/screen_brightness',
);

/// Mock for screen_brightness 2.1.11's application-brightness channel.
class FakeScreenBrightness {
  FakeScreenBrightness({this.current = 0.5});

  double current;
  final sets = <double>[];
  int resets = 0;

  void install(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_brightnessChannel, (call) async {
      switch (call.method) {
        case 'getApplicationScreenBrightness':
          return current;
        case 'setApplicationScreenBrightness':
          final args = call.arguments as Map;
          final value = (args['brightness'] as num).toDouble();
          sets.add(value);
          current = value;
          return null;
        case 'resetApplicationScreenBrightness':
          resets++;
          return null;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(_brightnessChannel, null),
    );
  }
}

class FakeVideoEngine implements VideoEngine {
  final opened = <String>[];
  final openPlay = <bool>[];
  final openHeaders = <Map<String, String>?>[];
  final calls = <String>[];
  final setExternalAudioCalls = <String>[];
  final clearExternalAudioCalls = <int>[];
  bool disposed = false;

  // Fields satisfy the interface's state getters directly (a field is a
  // getter); tests mutate them and emit through the manual points below.
  @override
  Duration position = Duration.zero;
  @override
  Duration duration = Duration.zero;
  @override
  bool playing = false;
  @override
  double rate = 1.0;
  @override
  double volume = 100;
  @override
  BoxFit fit = BoxFit.contain;

  final _positionC = StreamController<Duration>.broadcast();
  final _durationC = StreamController<Duration>.broadcast();
  final _playingC = StreamController<bool>.broadcast();
  final _completedC = StreamController<bool>.broadcast();
  final _errorC = StreamController<String>.broadcast();

  // Manual emission points — open() deliberately stays quiet so tests can
  // drive "loading", "ready" and "failed" states explicitly.
  void emitDuration(Duration d) => _durationC.add(d);
  void emitPosition(Duration p) => _positionC.add(p);
  void emitPlaying(bool p) => _playingC.add(p);
  void emitCompleted() => _completedC.add(true);
  void fail(String message) => _errorC.add(message);

  @override
  Stream<Duration> get positionStream => _positionC.stream;
  @override
  Stream<Duration> get durationStream => _durationC.stream;
  @override
  Stream<bool> get playingStream => _playingC.stream;
  @override
  Stream<bool> get completedStream => _completedC.stream;
  @override
  Stream<String> get errorStream => _errorC.stream;

  @override
  Future<void> open(
    String path, {
    bool play = true,
    Map<String, String>? headers,
  }) async {
    opened.add(path);
    openPlay.add(play);
    openHeaders.add(headers);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
    _playingC.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
    _playingC.add(false);
  }

  @override
  Future<void> seek(Duration to) async {
    calls.add('seek:${to.inMilliseconds}');
    position = to;
    _positionC.add(to);
  }

  @override
  Future<void> setRate(double r) async {
    calls.add('rate:$r');
    rate = r;
  }

  @override
  Future<void> setVolume(double v) async {
    calls.add('volume:$v');
    volume = v;
  }

  @override
  Future<void> setFit(BoxFit f) async {
    calls.add('fit:${f.name}');
    fit = f;
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> setExternalAudio(String path) async {
    calls.add('setExternalAudio:$path');
    setExternalAudioCalls.add(path);
  }

  @override
  Future<void> clearExternalAudio() async {
    calls.add('clearExternalAudio');
    clearExternalAudioCalls.add(clearExternalAudioCalls.length + 1);
  }

  /// Matches the real engine: completes when duration > zero, else proceeds
  /// immediately (never blocks tests). Completes synchronously so tests can
  // assert on external-audio calls right after pump.
  @override
  Future<void> waitForReady({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (duration > Duration.zero) return;
    // Complete on the next microtask without scheduling a timer.
    await Future<void>.microtask(() {});
  }

  @override
  void dispose() {
    disposed = true;
    _positionC.close();
    _durationC.close();
    _playingC.close();
    _completedC.close();
    _errorC.close();
  }

  @override
  Widget buildSurface() => const ColoredBox(
    // NB: distinct from the screen's own 'video-surface' gesture-detector
    // key — sharing it makes finders ambiguous (two matches).
    key: ValueKey('fake-surface'),
    color: Colors.black,
  );
}

class FakeAudioHandler implements PlaybackHandler {
  final calls = <String>[];

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// One muxed rendition per extraction. [extract] decides the URL and the
/// mint time, so a test can hand the screen an already-old source.
class FakeMediaExtractor implements MediaExtractor {
  FakeMediaExtractor(this._build);

  final MediaExtraction Function(int call) _build;
  final calls = <String>[];

  @override
  Future<MediaExtraction> extract(String videoId) async {
    calls.add(videoId);
    return _build(calls.length);
  }
}

MediaExtraction _extraction({
  String videoId = 'abcdefghijk',
  required String url,
  DateTime? fetchedAt,
  Duration ttl = MediaExtraction.defaultTtl,
  Map<String, String> headers = const <String, String>{},
  bool isMuxed = true,
  String? audioUrl,
}) => MediaExtraction(
  videoId: videoId,
  title: 'Online video',
  fetchedAt: fetchedAt ?? DateTime.now(),
  duration: const Duration(minutes: 5),
  ttl: ttl,
  videoStreams: [
    MediaStream(
      url: url,
      hasAudio: isMuxed,
      hasVideo: true,
      height: 720,
      headers: headers,
    ),
  ],
  audioStreams: isMuxed
      ? <MediaStream>[]
      : [
          MediaStream(
            url: audioUrl ?? 'https://example.test/audio.mp4',
            hasAudio: true,
            hasVideo: false,
            headers: headers,
          ),
        ],
);

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester, {
  required FakeVideoEngine engine,
  required FakeAudioHandler handler,
  List<Track>? videos,
  int initialIndex = 0,
  String? onlineVideoId,
  StreamResolver? resolver,
  void Function(int videoId)? onStarted,
}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      videoEngineFactoryProvider.overrideWithValue(() => engine),
      audioHandlerProvider.overrideWithValue(handler),
      if (resolver != null) streamResolverProvider.overrideWithValue(resolver),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: VideoPlayerScreen(
          args: VideoArgs(
            videos: videos ?? _videos,
            initialIndex: initialIndex,
            onlineVideoId: onlineVideoId,
            onStarted: onStarted,
          ),
        ),
      ),
    ),
  );
  return container;
}

/// Two taps 60 ms apart (inside the double-tap window), then 350 ms so the
/// recognizer fires and the ripple is visibly mid-animation.
Future<void> _doubleTapAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets(
    'opens the tapped path, hides the shell, pauses music, goes immersive',
    (tester) async {
      final engine = FakeVideoEngine();
      final handler = FakeAudioHandler();
      final platformCalls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          platformCalls.add(call);
          return null;
        },
      );

      final container = await _pumpScreen(
        tester,
        engine: engine,
        handler: handler,
      );

      // MediaStore DATA path reconstruction (folderPath + fileName).
      expect(engine.opened, ['/storage/emulated/0/DCIM/a.mp4']);
      // Lark: the music engine is silenced before the video starts.
      expect(handler.calls, contains('pause'));
      // Shell hidden for the fullscreen route; restored on dispose.
      expect(container.read(shellHiddenProvider), isTrue);
      // Portrait + immersive on entry (Rotate is the explicit landscape
      // choice, matching Lark's un-oriented video activity).
      final orientations = platformCalls
          .where((c) => c.method == 'SystemChrome.setPreferredOrientations')
          .toList();
      expect(orientations, isNotEmpty);
      expect((orientations.first.arguments as List), [
        'DeviceOrientation.portraitUp',
      ]);
      expect(
        platformCalls
            .where((c) => c.method == 'SystemChrome.setEnabledSystemUIMode')
            .first
            .arguments,
        // Non-manual modes send mode.toString() only (manual sends a map —
        // asserted at the dispose step below).
        'SystemUiMode.immersiveSticky',
      );

      // Loading until the first real duration; then the spinner is gone.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      engine.emitDuration(const Duration(seconds: 10));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Surface + controls render the title.
      expect(find.byKey(const ValueKey('fake-surface')), findsOneWidget);
      expect(find.text('Vid 1'), findsOneWidget);

      // Dispose: engine killed, shell restored, portrait + manual UI mode.
      // NB: manual-mode restore arrives on the channel as the separate
      // 'setEnabledSystemUIOverlays' call with the overlays list (probed on
      // this Flutter version) — non-manual modes use setEnabledSystemUIMode.
      await tester.pumpWidget(const SizedBox());
      expect(engine.disposed, isTrue);
      expect(container.read(shellHiddenProvider), isFalse);
      final lastOrientation =
          platformCalls
                  .where(
                    (c) => c.method == 'SystemChrome.setPreferredOrientations',
                  )
                  .last
                  .arguments
              as List;
      expect(lastOrientation, ['DeviceOrientation.portraitUp']);
      expect(
        platformCalls
            .where((c) => c.method == 'SystemChrome.setEnabledSystemUIOverlays')
            .last
            .arguments,
        ['SystemUiOverlay.top', 'SystemUiOverlay.bottom'],
      );
    },
  );

  testWidgets('transport routes to the engine and mirrors its state', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    await _pumpScreen(tester, engine: engine, handler: handler);

    engine.emitDuration(const Duration(seconds: 10));
    engine.emitPlaying(true);
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('video-play')));
    await tester.pump();
    expect(engine.calls, contains('pause'));

    await tester.tap(find.byKey(const ValueKey('video-play')));
    await tester.pump();
    expect(engine.calls, contains('play'));
    expect(find.byIcon(Icons.pause), findsOneWidget);

    // Speed chip cycles the ladder onto the engine.
    await tester.tap(find.byKey(const ValueKey('video-speed')));
    await tester.pump();
    expect(engine.calls, contains('rate:1.25'));
    expect(find.text('1.25×'), findsOneWidget);
  });

  testWidgets(
    'next/prev walk the tab list; completion auto-advances then stops',
    (tester) async {
      final engine = FakeVideoEngine();
      final handler = FakeAudioHandler();
      final started = <int>[];
      await _pumpScreen(
        tester,
        engine: engine,
        handler: handler,
        onStarted: started.add,
      );
      expect(started, [1]);

      await tester.tap(find.byKey(const ValueKey('video-next')));
      await tester.pump();
      expect(engine.opened.last, '/storage/emulated/0/DCIM/b.mkv');

      await tester.tap(find.byKey(const ValueKey('video-prev')));
      await tester.pump();
      expect(engine.opened.last, '/storage/emulated/0/DCIM/a.mp4');

      // Auto-advance on completion (Lark plays the next grid item).
      engine.emitCompleted();
      await tester.pump();
      expect(engine.opened.last, '/storage/emulated/0/DCIM/b.mkv');

      engine.emitCompleted();
      await tester.pump();
      expect(engine.opened.last, '/storage/emulated/0/DCIM/c.avi');

      // Last item: completion stops advancing (Lark queue at list end).
      final opens = engine.opened.length;
      engine.emitCompleted();
      await tester.pump();
      expect(engine.opened.length, opens);
      expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('video-next')))
            .onPressed,
        isNull,
      );

      // Every opened video is reported once — the grid uses this hook to
      // increment playCount for "Most played".
      expect(started, [1, 2, 1, 2, 3]);
    },
  );

  testWidgets('error overlay appears for open failures and retries', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    final started = <int>[];
    await _pumpScreen(
      tester,
      engine: engine,
      handler: handler,
      onStarted: started.add,
    );

    // Nothing decoded yet (no duration) — a libmpv error is fatal.
    engine.fail('Failed to open: invalid container');
    await tester.pump();
    expect(find.text("Can't play this video"), findsOneWidget);
    expect(find.text('Failed to open: invalid container'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('video-retry')));
    await tester.pump();
    expect(engine.opened, [
      '/storage/emulated/0/DCIM/a.mp4',
      '/storage/emulated/0/DCIM/a.mp4',
    ]);
    expect(started, [1], reason: 'retry must not count a second play');

    // Late warnings after playback started are NOT fatal (Lark shows its
    // error overlay only for open failures).
    engine.emitDuration(const Duration(seconds: 10));
    await tester.pump();
    engine.fail('ao_devices unavailable');
    await tester.pump();
    expect(find.text("Can't play this video"), findsNothing);
  });

  testWidgets('right-edge vertical drag scrubs volume onto the engine', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    await _pumpScreen(tester, engine: engine, handler: handler);

    final size = tester.getSize(find.byKey(const ValueKey('fake-surface')));
    // Volume starts at 100% — drag DOWN (right edge: down = quieter).
    await tester.dragFrom(
      Offset(size.width * 0.9, size.height / 2),
      const Offset(0, 150),
    );
    await tester.pump();

    expect(engine.volume, lessThan(100), reason: 'drag down = quieter');
    expect(engine.calls.where((c) => c.startsWith('volume:')), isNotEmpty);
    // Flush the auto-hide timer the drag end re-armed (and any gesture
    // deadline) so the teardown invariant sees no pending timers.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'left-edge vertical drag adjusts app brightness with an indicator',
    (tester) async {
      final engine = FakeVideoEngine();
      final handler = FakeAudioHandler();
      final brightness = FakeScreenBrightness(current: 0.5);
      brightness.install(tester);
      await _pumpScreen(tester, engine: engine, handler: handler);

      final size = tester.getSize(find.byKey(const ValueKey('fake-surface')));
      final gesture = await tester.startGesture(
        Offset(size.width * 0.05, size.height * 0.5),
      );
      // Win the drag arena and let the async brightness baseline resolve
      // before the meaningful movement.
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await tester.pump();

      // Left edge: drag up = brighter.
      await gesture.moveBy(const Offset(0, -100));
      await tester.pump();
      expect(brightness.sets, isNotEmpty);
      final up = brightness.sets.last;
      expect(up, greaterThan(0.5), reason: 'drag up = brighter');
      expect(find.byIcon(Icons.brightness_high), findsOneWidget);
      expect(find.text('${(up * 100).round()}%'), findsOneWidget);

      // Drag down past the start point = dimmer.
      await gesture.moveBy(const Offset(0, 250));
      await tester.pump();
      final down = brightness.sets.last;
      expect(down, lessThan(0.5), reason: 'drag below start = dimmer');
      expect(down, lessThan(up));
      expect(find.text('${(down * 100).round()}%'), findsOneWidget);

      await gesture.up();
      await tester.pump();
      expect(find.byIcon(Icons.brightness_high), findsNothing);
      expect(find.text('${(down * 100).round()}%'), findsNothing);

      await tester.pump(const Duration(seconds: 5)); // auto-hide timer
      await tester.pumpWidget(const SizedBox()); // dispose resets brightness
      await tester.pump();
      expect(brightness.resets, 1);
    },
  );

  testWidgets('left-edge brightness clamps to the 0..1 range', (tester) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    final brightness = FakeScreenBrightness(current: 0.5);
    brightness.install(tester);
    await _pumpScreen(tester, engine: engine, handler: handler);

    final size = tester.getSize(find.byKey(const ValueKey('fake-surface')));
    final gesture = await tester.startGesture(
      Offset(size.width * 0.05, size.height * 0.5),
    );
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await tester.pump();

    await gesture.moveBy(const Offset(0, -1000));
    await tester.pump();
    expect(brightness.sets.last, 1.0);
    expect(find.text('100%'), findsOneWidget);

    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    expect(brightness.sets.last, 0.0);
    expect(find.text('0%'), findsOneWidget);

    await gesture.up();
    await tester.pump();
    expect(find.text('0%'), findsNothing);
    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
  });

  testWidgets('locked video blocks left-edge brightness gestures', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    final brightness = FakeScreenBrightness(current: 0.5);
    brightness.install(tester);
    await _pumpScreen(tester, engine: engine, handler: handler);

    await tester.tap(find.byKey(const ValueKey('video-lock')));
    await tester.pump();
    expect(find.byKey(const ValueKey('video-unlock')), findsOneWidget);

    final size = tester.getSize(find.byKey(const ValueKey('fake-surface')));
    final gesture = await tester.startGesture(
      Offset(size.width * 0.05, size.height * 0.5),
    );
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    expect(brightness.sets, isEmpty, reason: 'locked blocks brightness');
    expect(find.byIcon(Icons.brightness_high), findsNothing);

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
  });

  testWidgets('empty args (deep link without extra): error state, no engine', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    await _pumpScreen(
      tester,
      engine: engine,
      handler: handler,
      videos: const [],
    );

    expect(find.text('No video selected'), findsOneWidget);
    expect(engine.opened, isEmpty, reason: 'nothing to open');
    expect(handler.calls, isEmpty, reason: 'music untouched');
    expect(
      find.byKey(const ValueKey('video-retry')),
      findsNothing,
      reason: 'retry cannot help an empty list',
    );
  });

  testWidgets('more sheet applies an aspect fit onto the engine', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    await _pumpScreen(tester, engine: engine, handler: handler);

    // Settle the loading state first: pumpAndSettle cannot terminate while
    // the spinner is animating (M7 trap — all other tests use single pumps).
    engine.emitDuration(const Duration(minutes: 2));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('video-more')));
    await tester.pumpAndSettle();
    expect(find.text('Aspect ratio'), findsOneWidget);
    expect(find.text('Fit'), findsOneWidget);
    expect(find.text('Fill'), findsOneWidget);
    expect(find.text('Stretch'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('video-fit-cover')));
    await tester.pumpAndSettle();

    expect(engine.fit, BoxFit.cover);
    expect(engine.calls, contains('fit:cover'));
    expect(find.text('Aspect ratio'), findsNothing, reason: 'picking closes');

    // Re-open: the active mode carries a check mark.
    await tester.tap(find.byKey(const ValueKey('video-more')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tapAt(const Offset(10, 10)); // barrier dismiss
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
  });

  testWidgets('opens portrait; rotate toggles landscape and back', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    final platformCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        platformCalls.add(call);
        return null;
      },
    );
    await _pumpScreen(tester, engine: engine, handler: handler);

    List<Object?> orientations() =>
        platformCalls
                .where(
                  (c) => c.method == 'SystemChrome.setPreferredOrientations',
                )
                .last
                .arguments
            as List<Object?>;

    expect(orientations(), ['DeviceOrientation.portraitUp']);

    await tester.tap(find.byKey(const ValueKey('video-rotate')));
    await tester.pump();
    expect(orientations(), [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);

    await tester.tap(find.byKey(const ValueKey('video-rotate')));
    await tester.pump();
    expect(orientations(), ['DeviceOrientation.portraitUp']);

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
  });

  testWidgets('double-tap edges seek ±10s with a ripple; centre toggles play', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    await _pumpScreen(tester, engine: engine, handler: handler);

    engine.emitDuration(const Duration(minutes: 2));
    engine.emitPosition(const Duration(seconds: 60));
    engine.emitPlaying(true);
    await tester.pump();

    final size = tester.getSize(find.byKey(const ValueKey('fake-surface')));

    // Left 10% → back 10 s, with the left arc ripple.
    await _doubleTapAt(tester, Offset(size.width * 0.1, size.height * 0.5));
    expect(engine.calls, contains('seek:50000'));
    expect(find.text('-10s'), findsOneWidget);

    // The ripple auto-hides when its 550 ms animation completes.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('-10s'), findsNothing);

    // Right 90% → forward 10 s (from the seeked 50 s).
    await _doubleTapAt(tester, Offset(size.width * 0.9, size.height * 0.5));
    expect(engine.calls, contains('seek:60000'));
    expect(find.text('+10s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    // Centre keeps M7's play/pause. The overlay's transport sits exactly
    // there, so hide the controls first: one tap in the clear band under the
    // head, wait out the double-tap timeout + fade, then double-tap middle.
    await tester.tapAt(Offset(size.width * 0.5, size.height * 0.2));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 300));
    await _doubleTapAt(tester, Offset(size.width * 0.5, size.height * 0.5));
    expect(engine.calls, contains('pause'));

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
  });

  testWidgets('online video passes signed-CDN headers to the engine', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final extractor = FakeMediaExtractor(
      (call) => _extraction(
        url: 'https://example.test/stream.mp4',
        headers: const {'User-Agent': 'test-agent'},
      ),
    );
    await _pumpScreen(
      tester,
      engine: engine,
      handler: FakeAudioHandler(),
      videos: const [],
      onlineVideoId: 'abcdefghijk',
      resolver: StreamResolver(extractor),
    );
    await tester.pump();

    expect(engine.openHeaders.single, {'User-Agent': 'test-agent'});
  });

  testWidgets('stale resume re-resolves, seeks back and resumes', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    // The first extraction is already six hours old, so the paused source is
    // stale the moment the user resumes. The second is a fresh URL.
    final extractor = FakeMediaExtractor(
      (call) => _extraction(
        url: call == 1
            ? 'https://example.test/old.mp4'
            : 'https://example.test/fresh.mp4',
        fetchedAt: call == 1
            ? DateTime.now().subtract(const Duration(hours: 6))
            : DateTime.now(),
      ),
    );
    await _pumpScreen(
      tester,
      engine: engine,
      handler: handler,
      videos: const [],
      onlineVideoId: 'abcdefghijk',
      resolver: StreamResolver(extractor),
    );
    await tester.pump();

    expect(engine.opened, ['https://example.test/old.mp4']);
    expect(
      find.text('Online video'),
      findsOneWidget,
      reason: 'the extraction supplies the title for the controls',
    );

    engine.duration = const Duration(minutes: 5);
    engine.position = const Duration(seconds: 90);
    engine.playing = true;
    engine.emitDuration(const Duration(minutes: 5));
    engine.emitPosition(const Duration(seconds: 90));
    engine.emitPlaying(true);
    await tester.pump();

    // Pause. _pausePosition becomes 90 s.
    await tester.tap(find.byKey(const ValueKey('video-play')));
    await tester.pump();
    expect(engine.playing, isFalse);

    // Resume. The old URL is stale, so the screen must re-resolve, seek back
    // and then play — not hand the expired URL to the engine.
    await tester.tap(find.byKey(const ValueKey('video-play')));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(extractor.calls, ['abcdefghijk', 'abcdefghijk']);
    expect(engine.opened, [
      'https://example.test/old.mp4',
      'https://example.test/fresh.mp4',
    ]);
    expect(engine.openPlay.last, isFalse, reason: 'open paused, seek, play');
    expect(engine.calls, contains('seek:90000'));
    expect(engine.calls, contains('play'));
    expect(engine.playing, isTrue);

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
    await tester.pumpWidget(const SizedBox()); // cancels the auto-pause timer
  });

  testWidgets('quality switch sees back and resumes when it was playing', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    // TTL zero forces the resolver to re-extract on every call, so each
    // quality has a distinct URL to assert on.
    final extractor = FakeMediaExtractor(
      (call) => _extraction(
        url: call == 1
            ? 'https://example.test/720.mp4'
            : 'https://example.test/360.mp4',
        ttl: Duration.zero,
      ),
    );
    await _pumpScreen(
      tester,
      engine: engine,
      handler: handler,
      videos: const [],
      onlineVideoId: 'abcdefghijk',
      resolver: StreamResolver(extractor),
    );
    await tester.pump();

    engine.duration = const Duration(minutes: 5);
    engine.position = const Duration(seconds: 90);
    engine.playing = true;
    engine.emitDuration(const Duration(minutes: 5));
    engine.emitPosition(const Duration(seconds: 90));
    engine.emitPlaying(true);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('video-more')));
    await tester.pumpAndSettle();
    // The quality row sits below the aspect rows; scroll it into view first.
    await tester.ensureVisible(find.byKey(const ValueKey('video-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-quality-p360')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();

    expect(engine.opened, [
      'https://example.test/720.mp4',
      'https://example.test/360.mp4',
    ]);
    expect(engine.openPlay.last, isFalse, reason: 'open paused, seek, play');
    expect(engine.calls, contains('seek:90000'));
    expect(engine.calls, contains('play'));
    expect(engine.playing, isTrue);

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
    await tester.pumpWidget(const SizedBox()); // cancels the auto-pause timer
  });

  testWidgets('quality switch keeps a paused video paused', (tester) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();
    final extractor = FakeMediaExtractor(
      (call) => _extraction(
        url: call == 1
            ? 'https://example.test/720.mp4'
            : 'https://example.test/480.mp4',
        ttl: Duration.zero,
      ),
    );
    await _pumpScreen(
      tester,
      engine: engine,
      handler: handler,
      videos: const [],
      onlineVideoId: 'abcdefghijk',
      resolver: StreamResolver(extractor),
    );
    await tester.pump();

    engine.duration = const Duration(minutes: 5);
    engine.position = const Duration(seconds: 90);
    engine.emitDuration(const Duration(minutes: 5));
    engine.emitPosition(const Duration(seconds: 90));
    await tester.pump();
    expect(engine.playing, isFalse);

    await tester.tap(find.byKey(const ValueKey('video-more')));
    await tester.pumpAndSettle();
    // The quality row sits below the aspect rows; scroll it into view first.
    await tester.ensureVisible(find.byKey(const ValueKey('video-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-quality-p480')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();

    expect(engine.opened.last, 'https://example.test/480.mp4');
    expect(engine.openPlay.last, isFalse);
    expect(engine.calls, contains('seek:90000'));
    expect(engine.calls, isNot(contains('play')), reason: 'stay paused');
    expect(engine.playing, isFalse);

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
    await tester.pumpWidget(const SizedBox()); // cancels the auto-pause timer
  });

  testWidgets('video-only resolution sets external audio; muxed clears it', (
    tester,
  ) async {
    final engine = FakeVideoEngine();
    final handler = FakeAudioHandler();

    // First extraction: video-only (DASH) with separate audio stream.
    // Second extraction (on quality switch): muxed (hasAudio=true).
    final extractor = FakeMediaExtractor(
      (call) => _extraction(
        url: call == 1
            ? 'https://example.test/video-only-720.mp4'
            : 'https://example.test/muxed-480.mp4',
        isMuxed: call == 1 ? false : true,
        audioUrl: call == 1 ? 'https://example.test/audio-128.mp4' : null,
        ttl: Duration.zero,
      ),
    );
    await _pumpScreen(
      tester,
      engine: engine,
      handler: handler,
      videos: const [],
      onlineVideoId: 'abcdefghijk',
      resolver: StreamResolver(extractor),
    );
    await tester.pump();

    // Initial open: video-only → setExternalAudio called with audio URL.
    expect(engine.setExternalAudioCalls, [
      'https://example.test/audio-128.mp4',
    ]);
    expect(engine.clearExternalAudioCalls, isEmpty);

    // Settle for quality switch.
    engine.duration = const Duration(minutes: 5);
    engine.position = const Duration(seconds: 90);
    engine.playing = true;
    engine.emitDuration(const Duration(minutes: 5));
    engine.emitPosition(const Duration(seconds: 90));
    engine.emitPlaying(true);
    await tester.pump();

    // Quality switch to muxed → clearExternalAudio called, setExternalAudio NOT
    // called again.
    await tester.tap(find.byKey(const ValueKey('video-more')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('video-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-quality')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-quality-p480')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();

    expect(
      engine.setExternalAudioCalls.length,
      1,
      reason: 'setExternalAudio not called for muxed rendition',
    );
    expect(
      engine.clearExternalAudioCalls.length,
      1,
      reason: 'clearExternalAudio called when switching to muxed',
    );

    await tester.pump(const Duration(seconds: 5)); // auto-hide timer
    await tester.pumpWidget(const SizedBox()); // cancels the auto-pause timer
  });
}
