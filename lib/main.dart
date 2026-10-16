import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: SpotilarkApp()));
}

/// App root. Watches the router and the runtime theme mode.
///
/// Accent colour is a runtime value (PLAN.md §2.4 decision 11) — it lives in
/// [SpotilarkPalette] and can be swapped from a theme picker without a rebuild
/// of the widget tree, never hard-coded into any widget.
class SpotilarkApp extends ConsumerWidget {
  const SpotilarkApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'Spotilark',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
