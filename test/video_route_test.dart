// M7 regression — the real navigation path: Videos tab → tap a card →
// go_router `/video` → VideoPlayerScreen. The route passes `VideoArgs` via
// `extra`; if that extra is dropped the player renders its empty state
// ("No video selected") instead of opening the file. This test exercises the
// whole path (real router, real drift library, mocked MediaStore, fake
// engine) rather than pumping the screen directly like the widget test.
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart' show PlaybackHandler;
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/router/app_router.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/video/data/video_engine.dart';
import 'package:spotilark/features/video/presentation/video_player_screen.dart';

import 'support/fake_library_scanner.dart';

class _FakeEngine implements VideoEngine {
  final opened = <String>[];
  bool disposed = false;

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
  }) async => opened.add(path);
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration to) async {}
  @override
  Future<void> setRate(double r) async => rate = r;
  @override
  Future<void> setVolume(double v) async => volume = v;
  @override
  Future<void> setFit(BoxFit f) async => fit = f;
  @override
  Future<void> stop() async {}
  @override
  Future<void> setExternalAudio(String path) async {}
  @override
  Future<void> clearExternalAudio() async {}
  @override
  Future<void> waitForReady({Duration timeout = const Duration(seconds: 10)}) async {}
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
  Widget buildSurface() =>
      const ColoredBox(key: ValueKey('fake-surface'), color: Colors.black);
}

class _FakeAudioHandler implements PlaybackHandler {
  @override
  Future<void> pause() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _RouterHost extends ConsumerWidget {
  const _RouterHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      routerConfig: ref.watch(appRouterProvider),
      // Production wraps the Navigator in PlayerShell. Keep it here: the
      // video screen hides the shell, and the shell's hidden branch is part
      // of the navigation lifecycle under test.
      builder: (context, child) =>
          PlayerShell(child: child ?? const SizedBox.shrink()),
    );
  }
}

Map<String, Object?> _videoRow() => {
  'id': 1,
  'title': 'Clip',
  'durationMs': 5000,
  'sizeBytes': 0,
  'dateAddedSec': 0,
  'dateModifiedSec': 0,
  'mimeType': 'video/mp4',
  'folderPath': '/storage/emulated/0/DCIM',
  'fileName': 'a.mp4',
  'isHidden': false,
};

void _mockMediaStore(WidgetTester tester) {
  // The MediaStore channel is Android-only; the library seam is injected
  // instead (see the provider overrides). The channel mock stays for the
  // cover-art calls that still go through it on Android.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('spotilark/media_store'),
    (call) async {
      switch (call.method) {
        case 'hasAudioPermission':
        case 'requestAudioPermission':
        case 'hasVideoPermission':
        case 'requestVideoPermission':
          return true;
        case 'scanAudio':
          return <Object?>[];
        case 'scanVideo':
          return [_videoRow()];
        case 'albumArt':
        case 'videoThumb':
          return null;
      }
      return null;
    },
  );
}

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Clip',
      durationMs: const Value(5000),
      mimeType: const Value('video/mp4'),
      isVideo: const Value(true),
      folderPath: const Value('/storage/emulated/0/DCIM'),
      fileName: const Value('a.mp4'),
    ),
  ]);
  return db;
}

Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  testWidgets(
    'Videos tab card opens /video with its args (not the empty state)',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      _mockMediaStore(tester);
      // Platform-channel calls from the player (orientation/system UI) must
      // resolve inside fakeAsync.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );

      final db = await _seededDb();
      final engines = <_FakeEngine>[];
      _FakeEngine factory() {
        final engine = _FakeEngine();
        engines.add(engine);
        return engine;
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            // The scanner is the platform seam: injecting it keeps the test
            // hermetic on every platform (no real music folder is walked).
            libraryScannerProvider.overrideWithValue(
              scannerFromMaps(video: [_videoRow()]),
            ),
            mediaItemProvider.overrideWith(
              (ref) => Stream<MediaItem?>.value(null),
            ),
            playbackStateProvider.overrideWith(
              (ref) => Stream<PlaybackState>.value(PlaybackState()),
            ),
            audioHandlerProvider.overrideWithValue(_FakeAudioHandler()),
            videoEngineFactoryProvider.overrideWithValue(factory),
          ],
          child: const _RouterHost(),
        ),
      );
      await tester.pumpAndSettle();

      // Video tab → one card.
      await tester.tap(find.text('Video'));
      await tester.pumpAndSettle();
      expect(find.text('Clip'), findsOneWidget);

      await tester.tap(find.byType(Card).first);
      // Route transition + initState. The screen's loading spinner animates
      // forever with a fake engine, so no pumpAndSettle here.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // The video screen hides the shell (post-frame). Before the PlayerShell
      // fix this removed the Navigator, GoRouter rebuilt /video from its URL
      // without `extra`, and the empty-args screen hid the shell again — an
      // endless remount loop (2, 3, 4… engines, "No video selected").
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(VideoPlayerScreen), findsOneWidget);
      expect(find.text('No video selected'), findsNothing);
      expect(find.text("Can't play this video"), findsNothing);
      expect(engines, hasLength(1));
      expect(engines.single.opened, ['/storage/emulated/0/DCIM/a.mp4']);

      await _closeDb(tester, db);
    },
  );
}
