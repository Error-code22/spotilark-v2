// VideoGrid density/layout regression test — verifies no RenderFlex overflow
// at Small (3 cols), Medium (2 cols), and Large (1 col) densities on a 360dp
// phone. The non-wide card's thumb is now flexible (Expanded) so it absorbs
// remaining cell height and the title/duration text block never overflows.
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
    show densityProvider, libraryScannerProvider, videosProvider;
import 'package:spotilark/features/library/presentation/widgets/video_grid.dart';

import 'support/fake_library_scanner.dart';

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  Future<void> video(int id, String title, String folder, int date) {
    return db.into(db.tracks).insert(
      TracksCompanion.insert(
        id: Value(id),
        title: title,
        isVideo: const Value(true),
        folderPath: Value(folder),
        dateAddedSec: Value(date),
        durationMs: const Value(123456),
      ),
    );
  }

  // 4 videos so the grid has multiple rows at each density.
  await video(1, 'Short', '/storage/emulated/0/DCIM', 100);
  await video(2, 'A very long video title that wraps to two lines', '/storage/emulated/0/DCIM', 200);
  await video(3, 'Medium', '/storage/emulated/0/Movies', 300);
  await video(4, 'Another quite long title that should wrap nicely', '/storage/emulated/0/Movies', 400);
  return db;
}

void _mockThumbs(WidgetTester tester) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('spotilark/media_store'),
    (call) async => null,
  );
}

Future<ProviderContainer> _pumpGrid(
  WidgetTester tester,
  AppDatabase db,
  ListDensity density,
) async {
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      libraryScannerProvider.overrideWithValue(FakeLibraryScanner()),
    ],
  );
  // Set the density before pumping so the grid uses the correct column count.
  container.read(densityProvider.notifier).set(density);

  // The phone width from the bug report. setSurfaceSize is the reliable
  // widget-test API (tester.view.physicalSize often does not take effect).
  await tester.binding.setSurfaceSize(const Size(360, 720));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const _TestGridHost(),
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

class _TestGridHost extends ConsumerWidget {
  const _TestGridHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final videos = ref.watch(videosProvider);
    return Scaffold(
      body: videos.when(
        data: (list) => VideoGrid(videos: list),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Text('Error: $e'),
      ),
    );
  }
}

Future<void> _closeDb(
  WidgetTester tester,
  AppDatabase db,
  ProviderContainer container,
) async {
  await tester.pumpWidget(const SizedBox());
  container.dispose();
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  testWidgets('Small density (3 cols): no overflow with long titles', (
    tester,
  ) async {
    _mockThumbs(tester);
    final db = await _seededDb();
    final container = await _pumpGrid(tester, db, ListDensity.small);

    await tester.pumpAndSettle();

    // No RenderFlex overflow exceptions.
    expect(tester.takeException(), isNull);

    // All 4 videos rendered.
    expect(find.text('Short'), findsOneWidget);
    expect(find.text('A very long video title that wraps to two lines'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('Another quite long title that should wrap nicely'), findsOneWidget);

    await _closeDb(tester, db, container);
  });

  testWidgets('Medium density (2 cols): no overflow with long titles', (
    tester,
  ) async {
    _mockThumbs(tester);
    final db = await _seededDb();
    final container = await _pumpGrid(tester, db, ListDensity.medium);

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Short'), findsOneWidget);
    expect(find.text('A very long video title that wraps to two lines'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('Another quite long title that should wrap nicely'), findsOneWidget);

    await _closeDb(tester, db, container);
  });

  testWidgets('Large density (1 col wide): no overflow, wide layout renders', (
    tester,
  ) async {
    _mockThumbs(tester);
    final db = await _seededDb();
    final container = await _pumpGrid(tester, db, ListDensity.big);

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Short'), findsOneWidget);
    expect(find.text('A very long video title that wraps to two lines'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('Another quite long title that should wrap nicely'), findsOneWidget);

    // Wide layout: thumb on left, meta on right (Row inside Expanded).
    // Just verify the cards are present; layout specifics are tested visually.
    await _closeDb(tester, db, container);
  });
}
