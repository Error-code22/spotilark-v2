import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/presentation/library_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';

/// Route table — one file, the single source of navigation truth (PLAN.md §2.5).
///
/// M0 ships a minimal shell. Growth path (see PLAN.md §5):
///   M1 library tabs → M3 player (+queue/lyrics/eq routes) → M7 video.
/// Deep links map 1:1 to paths here, mirroring Lark's URI scheme.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/library',
    routes: [
      GoRoute(
        path: '/library',
        name: 'library',
        builder: (_, _) => const LibraryScreen(),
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
