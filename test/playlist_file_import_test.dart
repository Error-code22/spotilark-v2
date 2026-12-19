import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/ui/app_toast.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/widgets/playlist_file_import.dart';
import 'package:spotilark/features/library/presentation/widgets/playlist_import.dart';
import 'package:spotilark/features/streaming/online_playlist.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

class _FakeSearch implements OnlineSearch {
  final queries = <String>[];

  @override
  Future<List<OnlineTrack>> search(String query) async {
    queries.add(query);
    if (query.contains('Missing')) return const [];
    final videoId = query.contains('Two') ? 'abcdefghijk' : 'dQw4w9WgXcQ';
    return [
      OnlineTrack(
        videoId: videoId,
        title: '$query (Official Audio)',
        uploader: 'Topic',
        duration: const Duration(minutes: 3),
        thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
      ),
    ];
  }
}

class _FakeController implements PlaylistController {
  final saved = <OnlinePlaylist>[];

  @override
  Future<int?> importOnlinePlaylist(OnlinePlaylist playlist) async {
    saved.add(playlist);
    return 7;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<File> _tempFile(String name, String content) async {
  final dir = Directory.systemTemp.createTempSync('spotilark_file_import_');
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {
      // Temp cleanup is best-effort.
    }
  });
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsStringSync(content);
  return file;
}

void main() {
  testWidgets('CSV file import parses, matches, saves and opens the playlist', (
    tester,
  ) async {
    final file = await _tempFile(
      'Liked Songs.csv',
      'Track URI,Track Name,Artist Name(s),Duration (ms)\n'
          'spotify:track:1,One,Artist A,180000\n'
          'spotify:track:2,Two,Artist B,200000\n',
    );
    final search = _FakeSearch();
    final controller = _FakeController();

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => importPlaylistFromFile(context, file.path),
                child: const Text('import'),
              ),
            ),
          ),
        ),
        GoRoute(
          name: 'playlist',
          path: '/playlist/:id',
          builder: (context, state) => Scaffold(
            body: Text('Opened playlist ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineSearchProvider.overrideWithValue(search),
          playlistControllerProvider.overrideWithValue(controller),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => Stack(
            children: [
              ?child,
              const Positioned.fill(child: ToastOverlay()),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('import'));
    await tester.pumpAndSettle();

    expect(search.queries, containsAll(['Artist A - One', 'Artist B - Two']));
    expect(controller.saved, hasLength(1));
    final saved = controller.saved.single;
    expect(saved.title, 'Liked Songs');
    expect(saved.sourceUrl, Uri.file(file.path).toString());
    expect(saved.uploader, 'Spotify');
    expect(saved.tracks, hasLength(2));
    expect(saved.tracks.map((t) => t.videoId), ['dQw4w9WgXcQ', 'abcdefghijk']);
    expect(saved.tracks.map((t) => t.title), ['One', 'Two']);
    expect(saved.tracks[0].uploader, 'Artist A');
    expect(
      saved.thumbnailUrl,
      'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
    );

    expect(find.text('Imported 2 tracks'), findsOneWidget);
    expect(find.text('Opened playlist 7'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    router.dispose();
  });

  testWidgets('missing file shows a toast and saves nothing', (tester) async {
    final search = _FakeSearch();
    final controller = _FakeController();
    final dir = Directory.systemTemp.createTempSync('spotilark_missing_');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {
        // Temp cleanup is best-effort.
      }
    });
    final missing = File(
      '${dir.path}${Platform.pathSeparator}Missing.csv',
    ).path;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineSearchProvider.overrideWithValue(search),
          playlistControllerProvider.overrideWithValue(controller),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const Positioned.fill(child: ToastOverlay()),
                Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () =>
                          importPlaylistFromFile(context, missing),
                      child: const Text('import'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('import'));
    await tester.pump();

    expect(search.queries, isEmpty);
    expect(controller.saved, isEmpty);
    expect(find.text('Could not find that file.'), findsOneWidget);
  });

  testWidgets('unsupported extension is rejected with a toast', (tester) async {
    final search = _FakeSearch();
    final controller = _FakeController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineSearchProvider.overrideWithValue(search),
          playlistControllerProvider.overrideWithValue(controller),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const Positioned.fill(child: ToastOverlay()),
                Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () => importPlaylistFromFile(
                        context,
                        r'C:\Exports\notes.txt',
                      ),
                      child: const Text('import'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('import'));
    await tester.pump();

    expect(search.queries, isEmpty);
    expect(controller.saved, isEmpty);
    expect(
      find.text('Choose a .csv or .json playlist file exported from Exportify.'),
      findsOneWidget,
    );
  });

  testWidgets('playlist add sheet offers CSV/JSON import dialog', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showPlaylistAddSheet(context),
                  child: const Text('add'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('add'));
    await tester.pumpAndSettle();

    expect(find.text('Import CSV or JSON'), findsOneWidget);
    expect(
      find.text('Exportify export, including Liked Songs'),
      findsOneWidget,
    );

    await tester.tap(find.text('Import CSV or JSON'));
    await tester.pumpAndSettle();

    expect(find.text('Import CSV / JSON playlist'), findsOneWidget);
    expect(
      find.text('Exportify CSV or JSON export (including Liked Songs)'),
      findsOneWidget,
    );
    expect(find.text('Import'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('all-unmatched file shows a friendly toast', (tester) async {
    final file = await _tempFile(
      'Nothing.json',
      '[{"track_name":"Missing","artist_name":"Nobody","duration_ms":1000}]',
    );
    final search = _FakeSearch();
    final controller = _FakeController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineSearchProvider.overrideWithValue(search),
          playlistControllerProvider.overrideWithValue(controller),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const Positioned.fill(child: ToastOverlay()),
                Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () => importPlaylistFromFile(context, file.path),
                      child: const Text('import'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('import'));
    await tester.pump();

    expect(controller.saved, isEmpty);
    expect(
      find.text(
        'Found 1 track in that file, but none could be matched on YouTube.',
      ),
      findsOneWidget,
    );
  });
}
