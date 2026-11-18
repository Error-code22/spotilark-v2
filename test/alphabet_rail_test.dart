// M8c — the A–Z rail (Lark's IndexRecyclerView): grouping rules, the rail's
// presence only on alphabetised sorts, and an actual far jump.
import 'package:audio_service/audio_service.dart';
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
import 'package:spotilark/features/library/presentation/widgets/alphabet_list.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

import 'support/fake_library_scanner.dart';

const _names = [
  'Alpha',
  'Bravo',
  'Charlie',
  'Delta',
  'Echo',
  'Foxtrot',
  'Golf',
  'Hotel',
  'India',
  'Juliet',
  'Kilo',
  'Lima',
  'Mike',
  'November',
  'Oscar',
  'Papa',
  'Quebec',
  'Romeo',
  'Sierra',
  'Tango',
  'Uniform',
  'Victor',
  'Whiskey',
  'Xray',
  'Yankee',
  'Zulu',
];

List<Override> _stubs(AppDatabase db, List<Map<String, Object?>> rows) => [
  databaseProvider.overrideWithValue(db),
  // The scanner is the platform seam: injecting it keeps the test
  // hermetic on every platform (no real music folder is walked).
  libraryScannerProvider.overrideWithValue(
    scannerFromMaps(audio: rows, videoPermission: false),
  ),
  mediaItemProvider.overrideWith((ref) => Stream<MediaItem?>.value(null)),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState()),
  ),
];

Map<String, Object?> _row(int id, String title) => {
  'id': id,
  'title': title,
  'artist': 'Various',
  'album': 'Mix',
  'albumId': 1,
  'durationMs': 60000,
  'dateAddedSec': 0,
  'folderPath': '/music',
  'fileName': '$title.mp3',
  'isHidden': false,
};

void _mockMediaStore(WidgetTester tester, List<Map<String, Object?>> rows) {
  // The MediaStore channel is Android-only; the library seam is injected
  // instead (see [_stubs]). The channel mock stays for the cover-art calls
  // that still go through it on Android.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('spotilark/media_store'),
    (call) async {
      switch (call.method) {
        case 'hasAudioPermission':
        case 'requestAudioPermission':
          return true;
        case 'hasVideoPermission':
        case 'requestVideoPermission':
          return false;
        case 'scanAudio':
          return rows;
        case 'scanVideo':
          return <Object?>[];
        case 'albumArt':
        case 'videoThumb':
          return null;
      }
      return null;
    },
  );
}

Future<void> _closeDb(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

void main() {
  group('groupByLetter', () {
    test('sorts A–Z, puts # last, and preserves order inside a bucket', () {
      final sections = groupByLetter<String>([
        'beta',
        'Alpha',
        '10cc',
        'äther',
        'Beta',
      ], (s) => s);

      expect(sections.map((s) => s.letter), ['A', 'B', '#']);
      expect(sections[0].items, ['Alpha']);
      expect(sections[1].items, ['beta', 'Beta']);
      expect(sections[2].items, ['10cc', 'äther']);
    });

    test('an empty label buckets under #', () {
      final sections = groupByLetter<String>(['', 'Zulu'], (s) => s);
      expect(sections.map((s) => s.letter), ['Z', '#']);
    });
  });

  testWidgets('rail renders, jumps to a far letter, and vanishes for non-A–Z', (
    tester,
  ) async {
    final rows = [
      for (var i = 0; i < _names.length; i++) _row(i + 1, '${_names[i]} song'),
    ];
    _mockMediaStore(tester, rows);
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: _stubs(db, rows),
        child: const MaterialApp(home: MainScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // A–Z is the default sort: headers + rail. The last section is far below
    // the fold, so neither its header nor its row is built yet.
    expect(find.text('Alpha song'), findsOneWidget);
    expect(find.text('Zulu song'), findsNothing);
    expect(find.text('A'), findsWidgets, reason: 'header + rail letter');

    // Tap the rail's Z (the only built 'Z' at this point) → jump.
    await tester.tap(find.text('Z'));
    await tester.pumpAndSettle();
    expect(find.text('Zulu song'), findsOneWidget);

    // Switch to "Newest" — grouping by title letter would lie about the
    // order, so the tab must fall back to the plain list (no rail).
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Newest'));
    await tester.pumpAndSettle();
    expect(find.text('Z'), findsNothing);

    await _closeDb(tester, db);
  });
}
