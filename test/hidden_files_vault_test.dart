// M12 — Hidden files vault PIN enforcement tests.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/settings/presentation/hidden_files_screen.dart';

late AppDatabase db;

Future<void> pumpHiddenFilesScreen(
  WidgetTester tester, {
  String? initialPin,
  Stream<int>? hiddenCount,
  Stream<List<Track>>? hiddenTracks,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // If a PIN is provided, pre-set it in the database.
  if (initialPin != null) {
    await AppSettingsStore(db).set('playback.vault_pin', initialPin);
  }

  final router = GoRouter(
    initialLocation: '/settings/hidden-files',
    routes: [
      GoRoute(
        path: '/settings/hidden-files',
        builder: (_, _) => const HiddenFilesScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        hiddenCountProvider.overrideWith((ref) => hiddenCount ?? Stream.value(0)),
        hiddenFileCountProvider.overrideWith((ref) => Stream.value(0)),
        // Override hiddenTracksProvider with test data if provided, else empty.
        hiddenTracksProvider.overrideWith(
          (ref) => hiddenTracks ?? Stream.value(const <Track>[]),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('HiddenFilesScreen vault PIN', () {
    testWidgets('no PIN set -> hidden tracks are visible', (tester) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
        Track(
          id: 2,
          title: 'Another Hidden',
          artist: 'Artist 2',
          album: 'Album 2',
          durationMs: 200000,
          isVideo: false,
          isHidden: true,
          fileName: 'song2.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      await pumpHiddenFilesScreen(
        tester,
        hiddenTracks: Stream.value(tracks),
      );

      // Should show the list without any lock UI.
      expect(find.text('Hidden files are locked'), findsNothing);
      expect(find.text('Hidden Song'), findsOneWidget);
      expect(find.text('Another Hidden'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);
      expect(find.text('Unlock'), findsNothing);
    });

    testWidgets('PIN set -> list content is hidden and lock UI is shown', (
      tester,
    ) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
        Track(
          id: 2,
          title: 'Another Hidden',
          artist: 'Artist 2',
          album: 'Album 2',
          durationMs: 200000,
          isVideo: false,
          isHidden: true,
          fileName: 'song2.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      // Should show lock UI, not the track content.
      expect(find.text('Hidden files are locked'), findsOneWidget);
      expect(find.text('Hidden Song'), findsNothing);
      expect(find.text('Another Hidden'), findsNothing);
      expect(find.byKey(const ValueKey('app-bar-unlock')), findsOneWidget);
      expect(find.byKey(const ValueKey('lock-view-unlock')), findsOneWidget);
      expect(find.text('Show all'), findsNothing);
    });

    testWidgets('wrong PIN -> stays locked', (tester) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      // Tap Unlock button in app bar.
      await tester.tap(find.byKey(const ValueKey('app-bar-unlock')));
      await tester.pumpAndSettle();

      // Enter wrong PIN.
      await tester.enterText(find.byType(TextField), '0000');
      // Tap Unlock button in dialog.
      await tester.tap(find.byKey(const ValueKey('dialog-unlock')));
      await tester.pumpAndSettle();

      // Should still be locked with error message.
      expect(find.text('Hidden files are locked'), findsOneWidget);
      expect(find.text('Incorrect PIN'), findsOneWidget);
      expect(find.text('Hidden Song'), findsNothing);
    });

    testWidgets('correct PIN -> list becomes visible', (tester) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
        Track(
          id: 2,
          title: 'Another Hidden',
          artist: 'Artist 2',
          album: 'Album 2',
          durationMs: 200000,
          isVideo: false,
          isHidden: true,
          fileName: 'song2.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      // Tap Unlock button in app bar.
      await tester.tap(find.byKey(const ValueKey('app-bar-unlock')));
      await tester.pumpAndSettle();

      // Enter correct PIN.
      await tester.enterText(find.byType(TextField), '1234');
      // Tap Unlock button in dialog.
      await tester.tap(find.byKey(const ValueKey('dialog-unlock')));
      await tester.pumpAndSettle();

      // Should now show the content.
      expect(find.text('Hidden files are locked'), findsNothing);
      expect(find.text('Hidden Song'), findsOneWidget);
      expect(find.text('Another Hidden'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);
      expect(find.byKey(const ValueKey('app-bar-unlock')), findsNothing);
      expect(find.byKey(const ValueKey('lock-view-unlock')), findsNothing);
    });

    testWidgets('"Show all" is absent while locked', (tester) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      expect(find.text('Show all'), findsNothing);

      // Unlock with correct PIN.
      await tester.tap(find.byKey(const ValueKey('app-bar-unlock')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.byKey(const ValueKey('dialog-unlock')));
      await tester.pumpAndSettle();

      // Now "Show all" should appear.
      expect(find.text('Show all'), findsOneWidget);
    });

    testWidgets('re-lock when screen is reopened', (tester) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      // First visit - unlock.
      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      await tester.tap(find.byKey(const ValueKey('app-bar-unlock')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.byKey(const ValueKey('dialog-unlock')));
      await tester.pumpAndSettle();

      expect(find.text('Hidden Song'), findsOneWidget);

      // Navigate away and back (dispose and recreate).
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      // Should be locked again.
      expect(find.text('Hidden files are locked'), findsOneWidget);
      expect(find.text('Hidden Song'), findsNothing);
    });

    testWidgets('cancel PIN dialog keeps locked', (tester) async {
      final tracks = [
        Track(
          id: 1,
          title: 'Hidden Song',
          artist: 'Artist 1',
          album: 'Album 1',
          durationMs: 180000,
          isVideo: false,
          isHidden: true,
          fileName: 'song1.mp3',
          folderPath: '/music/.hidden',
          albumId: null,
          albumArtist: null,
          trackNumber: null,
          year: null,
          genre: null,
          sizeBytes: 0,
          dateAddedSec: 0,
          dateModifiedSec: 0,
          mimeType: 'audio/mpeg',
          bitrate: null,
          playCount: 0,
          isFavorite: false,
          favoritedAtMs: 0,
          lastPlayedAtMs: 0,
          listenedMs: 0,
          isHiddenSuppressed: false,
          isDeleted: false,
          isUserHidden: false,
        ),
      ];

      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(tracks),
      );

      // Tap Unlock button in app bar.
      await tester.tap(find.byKey(const ValueKey('app-bar-unlock')));
      await tester.pumpAndSettle();

      // Tap Cancel.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Should still be locked.
      expect(find.text('Hidden files are locked'), findsOneWidget);
      expect(find.text('Hidden Song'), findsNothing);
    });

    testWidgets('empty track list shows empty state even when PIN is set', (
      tester,
    ) async {
      await pumpHiddenFilesScreen(
        tester,
        initialPin: '1234',
        hiddenTracks: Stream.value(const <Track>[]),
      );

      // Should show empty state message, not lock UI.
      expect(find.text('Hidden files are locked'), findsNothing);
      expect(find.text('No hidden files'), findsOneWidget);
    });
  });
}