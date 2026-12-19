// Regression test — the multi-select SelectionBar must stay above the
// always-visible mini-player pill even when NO track is loaded, while the
// tab body still extends full-height behind the floating transparent pill
// (so list rows show through its margins instead of a blank board).
//
// PlayerShell injects the mini-bar strip height into the route MediaQuery.
// MainScreen deliberately does not let SafeArea consume that bottom padding
// for its body; scrollables use it for bottom scroll clearance and SongsTab
// lifts the SelectionBar by it.
import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/main_screen.dart';
import 'package:spotilark/features/library/presentation/widgets/selection_bar.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';
import 'package:spotilark/features/player/presentation/widgets/mini_player.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

import 'support/fake_library_scanner.dart';

List<Override> _stubs(AppDatabase db, {required bool desktopPill}) => [
  databaseProvider.overrideWithValue(db),
  libraryScannerProvider.overrideWithValue(
    scannerFromMaps(
      audio: [
        _row(1, 'Bohemian Rhapsody', 'Queen', 'Jazz', 11, 354000),
        _row(2, 'Dancing Queen', 'ABBA', 'Gold', 22, 230000),
      ],
      videoPermission: false,
    ),
  ),
  // NO track loaded — the regression case.
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState()),
  ),
  miniPlayerDesktopProvider.overrideWithValue(desktopPill),
];

/// One MediaStore audio row as the Kotlin scanner would report it.
Map<String, Object?> _row(
  int id,
  String title,
  String artist,
  String album,
  int albumId,
  int durationMs,
) {
  return {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'albumId': albumId,
    'durationMs': durationMs,
    'dateAddedSec': 0,
    'folderPath': '/music',
    'fileName': '$title.mp3',
    'isHidden': false,
  };
}

void _mockMediaStore(WidgetTester tester) {
  const channel = MethodChannel('spotilark/media_store');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    switch (call.method) {
      case 'hasAudioPermission':
      case 'requestAudioPermission':
        return true;
      case 'hasVideoPermission':
      case 'requestVideoPermission':
        return false;
      case 'scanAudio':
        return [
          _row(1, 'Bohemian Rhapsody', 'Queen', 'Jazz', 11, 354000),
          _row(2, 'Dancing Queen', 'ABBA', 'Gold', 22, 230000),
        ];
      case 'scanVideo':
        return <Object?>[];
      case 'albumArt':
      case 'videoThumb':
        return null;
    }
    return null;
  });
  addTearDown(() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    );
  });
}

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Bohemian Rhapsody',
      artist: const Value('Queen'),
      album: const Value('Jazz'),
      albumId: const Value(11),
      durationMs: const Value(354000),
    ),
    TracksCompanion.insert(
      id: const Value(2),
      title: 'Dancing Queen',
      artist: const Value('ABBA'),
      album: const Value('Gold'),
      albumId: const Value(22),
      durationMs: const Value(230000),
    ),
  ]);
  return db;
}

/// Unmount, then close with fake time advanced (drift's stream-query close
/// waits on timers that only fire as virtual time moves — see
/// main_screen_test.dart `_closeDb`).
Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

Future<void> _pumpApp(
  WidgetTester tester,
  AppDatabase db, {
  required bool desktopPill,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: _stubs(db, desktopPill: desktopPill),
      child: MaterialApp(
        builder: (context, child) => PlayerShell(child: child!),
        home: const MainScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'desktop: SelectionBar clears the mini-player pill with no track loaded',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      _mockMediaStore(tester);
      final db = await _seededDb();
      await _pumpApp(tester, db, desktopPill: true);

      // The tab body must extend behind the floating pill (no opaque blank
      // board strip below a shrunken list viewport).
      expect(tester.getRect(find.byType(PageView)).bottom, closeTo(720.0, 0.5));

      await tester.longPress(find.text('Bohemian Rhapsody'));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionBar), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);

      final bar = tester.getRect(find.byType(SelectionBar));
      final pill = tester.getRect(find.byType(MiniPlayer));
      expect(
        bar.bottom,
        lessThanOrEqualTo(pill.top),
        reason:
            'SelectionBar ($bar) must not overlap the MiniPlayer pill ($pill)',
      );
      expect(bar.top, greaterThanOrEqualTo(0.0));
      expect(bar.bottom, lessThanOrEqualTo(720.0));
      expect(tester.takeException(), isNull);

      await _closeDb(tester, db);
    },
  );

  testWidgets(
    'mobile: SelectionBar clears the mini-player pill with no track loaded',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      _mockMediaStore(tester);
      final db = await _seededDb();
      await _pumpApp(tester, db, desktopPill: false);

      // The brand never shrinks, so the trailing action cluster yields on
      // narrow widths; the initial frame must be clean (no Ahem overflow).
      expect(tester.takeException(), isNull);

      // The tab body must extend behind the floating pill so list rows show
      // through the transparent margins instead of a scaffold-coloured board.
      expect(tester.getRect(find.byType(PageView)).bottom, closeTo(844.0, 0.5));

      await tester.longPress(find.text('Bohemian Rhapsody'));
      await tester.pumpAndSettle();

      expect(find.byType(SelectionBar), findsOneWidget);
      expect(find.byType(MiniPlayer), findsOneWidget);

      final bar = tester.getRect(find.byType(SelectionBar));
      final pill = tester.getRect(find.byType(MiniPlayer));
      expect(
        bar.bottom,
        lessThanOrEqualTo(pill.top),
        reason:
            'SelectionBar ($bar) must not overlap the MiniPlayer pill ($pill)',
      );
      expect(bar.top, greaterThanOrEqualTo(0.0));
      expect(bar.bottom, lessThanOrEqualTo(844.0));
      expect(tester.takeException(), isNull);

      await _closeDb(tester, db);
    },
  );
}
