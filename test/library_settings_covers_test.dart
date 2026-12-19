/// The "Fetch missing covers" tile on the Library settings screen: idle hint,
/// running progress, and done summaries.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/library/data/cover_art_providers.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/settings/presentation/library_settings_screen.dart';

class _FakeBackfillController extends CoverArtBackfillController {
  _FakeBackfillController(this.snapshot);

  final CoverArtBackfillState snapshot;

  @override
  CoverArtBackfillState build() => snapshot;
}

class _FakeLibraryController extends LibraryController {
  int fetchCalls = 0;

  @override
  LibraryStatus build() => LibraryStatus.idle;

  @override
  Future<int> fetchMissingCovers() async {
    fetchCalls++;
    return 0;
  }
}

Future<_FakeLibraryController> _pumpScreen(
  WidgetTester tester,
  CoverArtBackfillState state,
) async {
  // Tall surface so the maintenance tile near the bottom of the ListView is
  // built and tappable (the default test window is only 800x600).
  tester.view.physicalSize = const Size(500, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final library = _FakeLibraryController();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        coverArtBackfillProvider.overrideWith(
          () => _FakeBackfillController(state),
        ),
        libraryControllerProvider.overrideWith(() => library),
      ],
      child: const MaterialApp(home: LibrarySettingsScreen()),
    ),
  );
  // Fixed pump: the running state shows an indefinitely animating spinner.
  await tester.pump();
  return library;
}

void main() {
  testWidgets('idle tile shows the hint and both tap targets start a fetch', (
    tester,
  ) async {
    final library = await _pumpScreen(tester, const CoverArtBackfillState());

    expect(
      find.text('Looks up covers online for albums with no local art'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('fetch-missing-covers-button')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('fetch-missing-covers-button')));
    await tester.pump();
    expect(library.fetchCalls, 1);

    await tester.tap(find.text('Fetch missing covers'));
    await tester.pump();
    expect(library.fetchCalls, 2);
  });

  testWidgets('running tile shows progress and ignores taps', (tester) async {
    final library = await _pumpScreen(
      tester,
      const CoverArtBackfillState(
        status: CoverArtBackfillStatus.running,
        total: 5,
        processed: 2,
      ),
    );

    expect(
      find.byKey(const ValueKey('fetch-missing-covers-progress')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('fetch-missing-covers-button')),
      findsNothing,
    );
    expect(find.text('Searching catalogs… 2/5'), findsOneWidget);

    await tester.tap(find.text('Fetch missing covers'));
    await tester.pump();
    expect(library.fetchCalls, 0);
  });

  testWidgets('done tile summarises added, not found, and failed counts', (
    tester,
  ) async {
    await _pumpScreen(
      tester,
      const CoverArtBackfillState(
        status: CoverArtBackfillStatus.done,
        added: 2,
        notFound: 1,
        failed: 1,
      ),
    );

    expect(
      find.text('Last run: 2 added, 1 not found, 1 failed'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('fetch-missing-covers-button')),
      findsOneWidget,
    );
  });

  testWidgets('done tile explains an offline stop', (tester) async {
    await _pumpScreen(
      tester,
      const CoverArtBackfillState(
        status: CoverArtBackfillStatus.done,
        added: 1,
        failed: 3,
        offline: true,
      ),
    );

    expect(
      find.text('Offline — 1 added, 3 failed. Try again later.'),
      findsOneWidget,
    );
  });

  testWidgets('done tile with nothing to do says so', (tester) async {
    await _pumpScreen(
      tester,
      const CoverArtBackfillState(status: CoverArtBackfillStatus.done),
    );

    expect(find.text('All albums already have covers'), findsOneWidget);
  });
}
