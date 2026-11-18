// The new "Video folders" surface: storage sections, folder cards, the
// independent sort sheet, and the folder detail grid.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/db/library_sort.dart';
import 'package:spotilark/features/library/data/library_providers.dart'
    show libraryScannerProvider, videoFolderSortProvider, hiddenVideoFoldersProvider;
import 'package:spotilark/features/library/presentation/video_folders_screen.dart';

import 'support/fake_library_scanner.dart';

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  Future<void> video(int id, String title, String folder, int date) {
    return db
        .into(db.tracks)
        .insert(
          TracksCompanion.insert(
            id: Value(id),
            title: title,
            isVideo: const Value(true),
            folderPath: Value(folder),
            dateAddedSec: Value(date),
            durationMs: const Value(10000),
          ),
        );
  }

  await video(1, 'Camera one', '/storage/emulated/0/DCIM', 100);
  await video(2, 'Camera two', '/storage/emulated/0/DCIM', 200);
  await video(3, 'Movie one', '/storage/emulated/0/Movies', 400);
  return db;
}

void _mockThumbs(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('spotilark/media_store'),
    (call) async => null,
  );
}

Future<ProviderContainer> _pump(WidgetTester tester, AppDatabase db) async {
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      // The scanner is the platform seam: injecting it keeps the test
      // hermetic on every platform (no real music folder is walked).
      libraryScannerProvider.overrideWithValue(FakeLibraryScanner()),
    ],
  );

  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const VideoFoldersScreen()),
      GoRoute(
        path: '/video-folder',
        builder: (_, state) =>
            VideoFolderScreen(path: state.extra as String? ?? ''),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _closeDb(
  WidgetTester tester,
  AppDatabase db,
  ProviderContainer container,
) async {
  // Unmount first, then dispose the container BEFORE closing drift: its
  // stream queries hold timers that would otherwise make db.close() wait
  // forever under fakeAsync.
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  testWidgets('lists storage sections and folder cards; sort applies', (
    tester,
  ) async {
    _mockThumbs(tester);
    final db = await _seededDb();
    final container = await _pump(tester, db);

    expect(find.text('Internal storage'), findsOneWidget);
    expect(find.text('DCIM'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('2 videos'), findsOneWidget);
    expect(find.text('1 video'), findsOneWidget);

    // Default: newest folder first (Movies' video is newer).
    expect(
      tester.getTopLeft(find.text('Movies')).dy,
      lessThan(tester.getTopLeft(find.text('DCIM')).dy),
    );

    await tester.tap(find.byTooltip('Folders sort'));
    await tester.pumpAndSettle();
    expect(find.text('Folders sort'), findsOneWidget);
    expect(find.text('Most count'), findsOneWidget);
    expect(find.text('A to Z'), findsOneWidget);

    await tester.tap(find.text('Most count'));
    await tester.pumpAndSettle();
    expect(container.read(videoFolderSortProvider), LibrarySort.mostCount);
    expect(find.text('Folders sort'), findsNothing);
    expect(
      tester.getTopLeft(find.text('DCIM')).dy,
      lessThan(tester.getTopLeft(find.text('Movies')).dy),
    );

    await _closeDb(tester, db, container);
  });

  testWidgets('tapping a folder opens its own grid', (tester) async {
    _mockThumbs(tester);
    final db = await _seededDb();
    final container = await _pump(tester, db);

    await tester.tap(find.text('DCIM'));
    await tester.pumpAndSettle();

    expect(find.text('Camera one'), findsOneWidget);
    expect(find.text('Camera two'), findsOneWidget);
    expect(find.text('Movie one'), findsNothing);
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db, container);
  });

  testWidgets('hiding a folder filters it from the list and restores it', (
    tester,
  ) async {
    _mockThumbs(tester);
    final db = await _seededDb();
    final container = await _pump(tester, db);

    // Both folders show initially.
    expect(find.text('DCIM'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);

    // Hide DCIM via the controller.
    container
        .read(hiddenVideoFoldersProvider.notifier)
        .hide('/storage/emulated/0/DCIM');
    await tester.pumpAndSettle();

    expect(find.text('DCIM'), findsNothing);
    expect(find.text('Movies'), findsOneWidget);

    // Restore it.
    container
        .read(hiddenVideoFoldersProvider.notifier)
        .show('/storage/emulated/0/DCIM');
    await tester.pumpAndSettle();

    expect(find.text('DCIM'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _closeDb(tester, db, container);
  });
}
