// M8d — the lyrics PAGE + online fetch flow. The real fetcher and parser run
// against a MockClient; only the network transport is stubbed, so the test
// covers the whole chain → controller → SQLite lyrics row → invalidation
// path. Legacy file IO is disabled with `lyricsCacheDirProvider` null, keeping
// fakeAsync free of path_provider/filesystem futures. The resolver is stubbed
// and counts re-resolutions, which is how the invalidation contract is
// asserted.
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/lyrics/lrc_parser.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/player/presentation/widgets/lyrics_page.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

const _itemId = 'content://media/external/audio/media/1';
const _lrc =
    '[00:01.00]Is this the real life?\n[00:05.00]Is this just fantasy?';

void _noop() {}

/// Online search OFF — the real provider's default is ON.
class _OnlineOff extends LyricsOnlineController {
  @override
  bool build() => false;
}

List<Override> _stubs({
  required AppDatabase db,
  required http.Client client,
  required LrcDocument? Function() resolve,
  required VoidCallback onResolve,
  bool online = true,
}) => [
  databaseProvider.overrideWithValue(db),
  httpClientProvider.overrideWithValue(client),
  // No legacy file IO under fakeAsync; new hits are written to SQLite. The
  // in-memory result still renders (and the invalidation still fires).
  lyricsCacheDirProvider.overrideWith((ref) => Future<String?>.value(null)),
  lyricsForTrackProvider.overrideWith((ref, itemId) async {
    onResolve();
    return resolve();
  }),
  positionTickerProvider.overrideWith(
    (ref) => Stream<Duration>.value(Duration.zero),
  ),
  playbackStateProvider.overrideWith(
    (ref) => Stream<PlaybackState>.value(PlaybackState()),
  ),
  if (!online) lyricsOnlineProvider.overrideWith(_OnlineOff.new),
];

Future<void> _pump(
  WidgetTester tester, {
  required AppDatabase db,
  required http.Client client,
  required LrcDocument? Function() resolve,
  required VoidCallback onResolve,
  bool online = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: _stubs(
        db: db,
        client: client,
        resolve: resolve,
        onResolve: onResolve,
        online: online,
      ),
      child: const MaterialApp(
        home: Scaffold(
          body: LyricsPage(itemId: _itemId, onDismiss: _noop),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester, AppDatabase db) async {
  // Unmount first: cancels the SnackBar timer and disposes the ProviderScope.
  await tester.pumpWidget(const SizedBox());
  final closing = db.close();
  await tester.pump(const Duration(milliseconds: 10));
  await closing;
}

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.applyScan([
    TracksCompanion.insert(
      id: const Value(1),
      title: 'Bohemian Rhapsody',
      artist: const Value('Queen'),
      album: const Value('A Night at the Opera'),
      durationMs: const Value(354000),
      folderPath: const Value('/music'),
      fileName: const Value('bohemian.mp3'),
    ),
  ]);
  return db;
}

void main() {
  testWidgets('auto-fetch: no local lyrics → online search → page renders', (
    tester,
  ) async {
    final db = await _seededDb();
    var resolverCalls = 0;
    var requests = 0;
    LrcDocument? resolved;

    final client = MockClient((request) async {
      requests++;
      if (request.url.host == 'lrclib.net') {
        // What the SQLite write would supply: the resolver flips to the doc.
        resolved = LrcParser.parse(_lrc);
        return http.Response(
          jsonEncode({
            'instrumental': false,
            'syncedLyrics': _lrc,
            'plainLyrics': null,
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    await _pump(
      tester,
      db: db,
      client: client,
      resolve: () => resolved,
      onResolve: () => resolverCalls++,
    );

    expect(find.text('Is this the real life?'), findsOneWidget);
    expect(find.text('Is this just fantasy?'), findsOneWidget);
    expect(requests, 1, reason: 'LRCLIB exact hit short-circuits the chain');
    expect(
      resolverCalls,
      greaterThanOrEqualTo(2),
      reason: 'a hit invalidates the resolver (SQL cache path on device)',
    );
    expect(find.text('Lyrics found · LRCLIB'), findsOneWidget);

    final stored = await (db.select(
      db.trackLyrics,
    )..where((t) => t.trackId.equals(1))).getSingleOrNull();
    expect(stored?.content, _lrc);
    expect(stored?.source, 'LRCLIB');

    await _close(tester, db);
  });

  testWidgets('online search off: no request, empty state says so', (
    tester,
  ) async {
    final db = await _seededDb();
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 404);
    });

    await _pump(
      tester,
      db: db,
      client: client,
      resolve: () => null,
      onResolve: () {},
      online: false,
    );

    expect(find.text('No lyrics found'), findsOneWidget);
    expect(
      find.text('Online lyrics search is off in Settings.'),
      findsOneWidget,
    );
    expect(find.text('Search online'), findsNothing);
    expect(requests, 0);

    await _close(tester, db);
  });

  testWidgets('dead network → failed message; Try again succeeds', (
    tester,
  ) async {
    final db = await _seededDb();
    var mode = 'dead';
    LrcDocument? resolved;
    final client = MockClient((request) async {
      if (mode == 'dead') throw http.ClientException('offline');
      resolved = LrcParser.parse(_lrc);
      return http.Response(
        jsonEncode({
          'instrumental': false,
          'syncedLyrics': _lrc,
          'plainLyrics': null,
        }),
        200,
      );
    });

    await _pump(
      tester,
      db: db,
      client: client,
      resolve: () => resolved,
      onResolve: () {},
    );

    expect(
      find.text("Couldn't reach the lyrics services. Check your connection."),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);

    mode = 'ok';
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Is this the real life?'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await _close(tester, db);
  });

  testWidgets('all sources answer "no match" → notFound message', (
    tester,
  ) async {
    final db = await _seededDb();
    final client = MockClient((_) async => http.Response('{}', 404));

    await _pump(
      tester,
      db: db,
      client: client,
      resolve: () => null,
      onResolve: () {},
    );

    expect(find.text('Nothing found online for this song.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await _close(tester, db);
  });
}
