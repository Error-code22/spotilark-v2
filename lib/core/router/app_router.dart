import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/presentation/group_tracks_screen.dart';
import '../../features/library/presentation/main_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';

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
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (_, _) => const SettingsScreen(),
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
