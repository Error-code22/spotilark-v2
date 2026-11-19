import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/db/library_sort.dart';
import 'package:spotilark/features/library/data/m3u_import.dart';
import 'package:spotilark/features/library/data/playlist_import_providers.dart';
import 'package:spotilark/features/library/presentation/widgets/m3u_import_sheet.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  // A path, not a real file: the discovery provider below is faked, so no I/O
  // happens. The track row must use the same folder for the relative match.
  final musicDir = p.join(p.separator, 'music');

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  Future<void> openSheet(WidgetTester tester) async {
    final discovered = DiscoveredPlaylist(
      file: File(p.join(musicDir, 'road.m3u')),
      playlist: parseM3u(
        '#EXTM3U\n#EXTINF:12,Song\nsong.mp3\n',
        fallbackName: 'road',
      ),
    );

    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        playlistDiscoveryProvider.overrideWithValue(
          (roots) async => [discovered],
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showM3uImportSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Let the library stream deliver its first value (the sheet watches it).
    await tester.pump(const Duration(milliseconds: 20));
  }

  /// Unmount → dispose → close with fake time advanced (drift timers).
  Future<void> closeDb(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 10));
    final closing = db.close();
    await tester.pump(const Duration(milliseconds: 10));
    await closing;
  }

  testWidgets('lists a discovered playlist with its track count', (
    tester,
  ) async {
    await openSheet(tester);

    expect(find.text('road'), findsOneWidget);
    expect(find.textContaining('1 track'), findsOneWidget);

    await closeDb(tester);
  });

  testWidgets('importing saves the matched tracks as a playlist', (
    tester,
  ) async {
    await db.applyScan([
      TracksCompanion.insert(
        id: const Value(1),
        title: 'Song',
        folderPath: Value(musicDir),
        fileName: const Value('song.mp3'),
      ),
    ]);
    await openSheet(tester);

    await tester.tap(find.text('road'));
    // Not pumpAndSettle: while the import runs the row shows an indeterminate
    // spinner, which never "settles". Pump until the snackbar lands instead.
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(find.text('Imported 1 track'), findsOneWidget);

    final names = <String>[];
    final subscription = db
        .watchPlaylists(sort: LibrarySort.aToZ)
        .listen((rows) => names.addAll(rows.map((row) => row.name)));
    await tester.pump(const Duration(milliseconds: 10));
    subscription.cancel().ignore();
    expect(names, ['road']);

    final members = <Track>[];
    final memberSub = db.watchPlaylistTracks(1).listen(members.addAll);
    await tester.pump(const Duration(milliseconds: 10));
    memberSub.cancel().ignore();
    expect(members.single.title, 'Song');

    await closeDb(tester);
  });
}
