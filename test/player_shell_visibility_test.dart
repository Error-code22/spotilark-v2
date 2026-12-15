// Mini-player pill visibility: route classification and live route tracking.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:spotilark/core/router/app_router.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/player/presentation/player_shell.dart';

void main() {
  group('shouldHidePlayerShellForLocation', () {
    test('hides on settings and utility routes', () {
      for (final location in [
        '/settings',
        '/settings/',
        '/settings/theme',
        '/settings/connect',
        '/settings/connect/remote-library',
        '/identify',
        '/playlist/add',
        '/playlist/42/add',
        '/settings?tab=about',
      ]) {
        expect(
          shouldHidePlayerShellForLocation(location),
          isTrue,
          reason: '$location should hide the pill',
        );
      }
    });

    test('shows on home, library, playlist and content routes', () {
      for (final location in [
        '',
        '/',
        '/library',
        '/playlist',
        '/playlist/42',
        '/playlist/42?entry=3',
        '/search',
        '/search?q=test',
        '/artist',
        '/album',
        '/folder',
        '/video',
        '/video-folders',
        '/favorites',
        '/recent',
        '/continue',
        '/memories',
        '/smartPlaylists',
        '/media/12',
        '/track/12',
        '/unknown-route',
        '/settings-other',
      ]) {
        expect(
          shouldHidePlayerShellForLocation(location),
          isFalse,
          reason: '$location should keep the pill visible',
        );
      }
    });
  });

  testWidgets('routeLocationProvider follows go, push and pop', (tester) async {
    final router = GoRouter(
      initialLocation: '/library',
      routes: [
        GoRoute(
          path: '/library',
          builder: (_, _) => const _LocationLabel(),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const _LocationLabel(),
        ),
        GoRoute(
          path: '/playlist/:id',
          builder: (_, _) => const _LocationLabel(),
          routes: [
            GoRoute(
              path: 'add',
              builder: (_, _) => const _LocationLabel(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appRouterProvider.overrideWithValue(router)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('loc:/library'), findsOneWidget);

    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('loc:/settings'), findsOneWidget);

    router.push('/playlist/42');
    await tester.pumpAndSettle();
    expect(find.text('loc:/playlist/42'), findsOneWidget);

    // Pushing a nested sub-route (the playlist "add songs" utility page).
    router.push('/playlist/42/add');
    await tester.pumpAndSettle();
    expect(find.text('loc:/playlist/42/add'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('loc:/playlist/42'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('loc:/settings'), findsOneWidget);

    router.go('/library?tab=playlists');
    await tester.pumpAndSettle();
    expect(find.text('loc:/library'), findsOneWidget);
  });
}

class _LocationLabel extends ConsumerWidget {
  const _LocationLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(child: Text('loc:${ref.watch(routeLocationProvider)}')),
    );
  }
}
