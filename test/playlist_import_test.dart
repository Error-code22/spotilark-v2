import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/ui/app_toast.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/widgets/playlist_import.dart';
import 'package:spotilark/features/streaming/online_playlist.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/spotify_playlist.dart';
import 'package:spotilark/features/streaming/spotify_url_importer.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

class _FakeSpotifyImporter implements SpotifyPlaylistImporter {
  final requested = <String>[];

  @override
  Future<ImportedPlaylist> importPlaylist(String url) async {
    requested.add(url);
    return const ImportedPlaylist(
      title: 'My Spotify Mix',
      thumbnailUrl: 'https://i.scdn.co/image/cover',
      tracks: [
        SpotifyTrack(
          title: 'Track One',
          artist: 'Artist One',
          durationMs: 180000,
        ),
      ],
    );
  }
}

class _FakeSearch implements OnlineSearch {
  final queries = <String>[];

  @override
  Future<List<OnlineTrack>> search(String query) async {
    queries.add(query);
    return const [
      OnlineTrack(
        videoId: 'dQw4w9WgXcQ',
        title: 'Track One (Official Audio)',
        uploader: 'Artist One',
        duration: Duration(seconds: 180),
      ),
    ];
  }
}

class _TwoTrackSpotifyImporter implements SpotifyPlaylistImporter {
  final requested = <String>[];

  @override
  Future<ImportedPlaylist> importPlaylist(String url) async {
    requested.add(url);
    return const ImportedPlaylist(
      title: 'Two Tracks',
      tracks: [
        SpotifyTrack(title: 'One', artist: 'A'),
        SpotifyTrack(title: 'Two', artist: 'B'),
      ],
    );
  }
}

class _GatedSearch implements OnlineSearch {
  final queries = <String>[];
  final gate = Completer<void>();

  @override
  Future<List<OnlineTrack>> search(String query) async {
    queries.add(query);
    final first = query.startsWith('A - ');
    if (first) await gate.future;
    return [
      OnlineTrack(
        videoId: first ? 'AAAAAAAAAAA' : 'BBBBBBBBBBB',
        title: query,
        uploader: 'Uploader',
        duration: const Duration(seconds: 120),
      ),
    ];
  }
}

class _FakeImporter implements OnlinePlaylistImporter {
  @override
  Future<OnlinePlaylist> import(String url) async {
    return OnlinePlaylist(
      title: 'YouTube Mix',
      sourceUrl: url,
      tracks: const [OnlineTrack(videoId: 'dQw4w9WgXcQ', title: 'YT Track')],
    );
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

void main() {
  testWidgets(
    'Spotify link imports via embed importer, matches, saves, opens',
    (tester) async {
      final spotify = _FakeSpotifyImporter();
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
                  onPressed: () => importPlaylistFromLink(
                    context,
                    'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
                  ),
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
            spotifyPlaylistImporterProvider.overrideWithValue(spotify),
            onlineSearchProvider.overrideWithValue(search),
            onlinePlaylistImporterProvider.overrideWithValue(_FakeImporter()),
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

      expect(spotify.requested, [
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
      ]);
      expect(search.queries, ['Artist One - Track One']);
      expect(controller.saved, hasLength(1));
      final saved = controller.saved.single;
      expect(saved.title, 'My Spotify Mix');
      expect(
        saved.sourceUrl,
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
      );
      expect(saved.uploader, 'Spotify');
      expect(saved.thumbnailUrl, 'https://i.scdn.co/image/cover');
      expect(saved.tracks.single.videoId, 'dQw4w9WgXcQ');
      // The clean Spotify metadata survives; the YouTube hit's noisy title
      // ("Track One (Official Audio)") is not stored.
      expect(saved.tracks.single.title, 'Track One');
      expect(saved.tracks.single.uploader, 'Artist One');

      expect(find.text('Imported 1 track'), findsOneWidget);
      expect(find.text('Opened playlist 7'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      router.dispose();
    },
  );

  testWidgets('invalid link is rejected with a toast and no importer call', (
    tester,
  ) async {
    final spotify = _FakeSpotifyImporter();
    final controller = _FakeController();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          spotifyPlaylistImporterProvider.overrideWithValue(spotify),
          playlistControllerProvider.overrideWithValue(controller),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(child: const ToastOverlay()),
                Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () =>
                          importPlaylistFromLink(context, 'not a link'),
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

    expect(spotify.requested, isEmpty);
    expect(controller.saved, isEmpty);
    expect(
      find.text('That does not look like a Spotify or YouTube playlist link.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('playlist add sheet offers New playlist and Import playlist', (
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

    expect(find.text('New playlist'), findsOneWidget);
    expect(find.text('Import playlist'), findsOneWidget);
    expect(
      find.text('Paste a Spotify or YouTube playlist link'),
      findsOneWidget,
    );

    await tester.tap(find.text('Import playlist'));
    await tester.pumpAndSettle();
    expect(
      find.text('Paste a Spotify or YouTube playlist link'),
      findsOneWidget,
    );
    expect(find.text('Import'), findsOneWidget);
  });

  testWidgets(
    'import prompt shows live progress while matching, then opens playlist',
    (tester) async {
      final spotify = _TwoTrackSpotifyImporter();
      final search = _GatedSearch();
      final controller = _FakeController();

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => importPlaylistLinkPrompt(context),
                  child: const Text('open import'),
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
            spotifyPlaylistImporterProvider.overrideWithValue(spotify),
            onlineSearchProvider.overrideWithValue(search),
            onlinePlaylistImporterProvider.overrideWithValue(_FakeImporter()),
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

      await tester.tap(find.text('open import'));
      await tester.pumpAndSettle();
      expect(find.text('Import playlist'), findsOneWidget);

      // Locale-prefixed share link from the mobile app.
      await tester.enterText(
        find.byType(TextField),
        'https://open.spotify.com/intl-pt/playlist/'
        '37i9dQZF1DXcBWIGoYBM5M?si=x',
      );
      await tester.tap(find.text('Import'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // One track is still searching: the dialog stays up with live progress.
      expect(spotify.requested, [
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
      ]);
      expect(find.text('Importing playlist'), findsOneWidget);
      expect(find.textContaining('Matching tracks on YouTube'), findsOneWidget);
      expect(find.textContaining('(1 / 2)'), findsOneWidget);
      expect(controller.saved, isEmpty);
      expect(find.textContaining('Opened playlist'), findsNothing);

      search.gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Importing playlist'), findsNothing);
      expect(controller.saved, hasLength(1));
      expect(controller.saved.single.tracks, hasLength(2));
      expect(find.text('Imported 2 tracks'), findsOneWidget);
      expect(find.text('Opened playlist 7'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      router.dispose();
    },
  );
}
