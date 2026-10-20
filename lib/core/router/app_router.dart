import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/presentation/group_tracks_screen.dart';
import '../../features/library/presentation/main_screen.dart';
import '../../features/library/presentation/playlist_detail_screen.dart';
import '../../features/search/presentation/search_screen.dart';
import '../../features/settings/presentation/about_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/video/presentation/video_player_screen.dart';

import '../db/app_database.dart' show AlbumTracks, ArtistTracks, FolderTracks;

/// Route table — one file, the single source of navigation truth (PLAN.md §2.5).
///
/// M4: the six-tab host at /library plus the three group detail screens
/// (Lark's artist/album/folder playlist fragments). Deep links map 1:1 to
/// paths here, mirroring Lark's URI scheme.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/library',
    routes: [
      GoRoute(
        path: '/library',
        name: 'library',
        builder: (_, _) => const MainScreen(),
      ),
      // M7 — Lark's MainProcessVideoPlayerActivity as a route. The Videos
      // tab passes the full sorted list + index (prev/next walks the tab's
      // order). Defensive: a hand-typed deep link has no extra — the screen
      // renders its error state instead of crashing (M8 gives /video an
      // id-based form).
      GoRoute(
        path: '/video',
        name: 'video',
        builder: (_, state) => VideoPlayerScreen(
          args: state.extra as VideoArgs? ?? VideoArgs.empty,
        ),
      ),
      GoRoute(
        path: '/artist',
        name: 'artist',
        builder: (_, state) => GroupTracksScreen(
          title: state.extra as String? ?? 'Unknown artist',
          query: ArtistTracks(state.extra as String? ?? ''),
        ),
      ),
      GoRoute(
        path: '/album',
        name: 'album',
        builder: (_, state) => GroupTracksScreen(
          title: state.extra as String? ?? 'Unknown album',
          query: AlbumTracks(state.extra as String? ?? ''),
        ),
      ),
      GoRoute(
        path: '/folder',
        name: 'folder',
        builder: (_, state) => GroupTracksScreen(
          title: state.extra as String? ?? 'Folder',
          query: FolderTracks(state.extra as String? ?? ''),
        ),
      ),
      // M8b — Lark's LocalPlaylistFragment (§17.1). The id lives in the
      // path so deep links work; a hand-typed bad id renders the screen's
      // "not found" state instead of crashing.
      GoRoute(
        path: '/playlist/:id',
        name: 'playlist',
        builder: (_, state) => PlaylistDetailScreen(
          playlistId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
        ),
        routes: [
          // Lark's fragment_add_songs (§17.1) — child route, so Back from
          // it returns to the detail screen.
          GoRoute(
            path: 'add',
            name: 'playlist-add',
            builder: (_, state) => PlaylistAddSongsScreen(
              playlistId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
            ),
          ),
        ],
      ),
      // M8f — local search over the loaded library (Lark's head magnifier).
      GoRoute(
        path: '/search',
        name: 'search',
        builder: (_, _) => const SearchScreen(),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (_, _) => const SettingsScreen(),
        routes: [
          // Session 26 — the About page (version/build/licenses) is a child
          // route so Back returns to Settings, matching every other sub-page.
          GoRoute(
            path: 'about',
            name: 'settings-about',
            builder: (_, _) => const AboutScreen(),
          ),
        ],
      ),
    ],
    errorBuilder: (_, _) => const _NotFoundScreen(),
  );
});

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();

  @override
  Widget build(BuildContext context) {
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text('Screen not found')),
    );
  }
}
