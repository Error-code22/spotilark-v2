import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/db/database_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';

/// M0 placeholder for the library. Proves the three foundation pieces work:
///   • Riverpod   — the counter below rebuilds ONLY itself (scoped rebuild)
///   • Database   — the item count is a real drift round-trip
///   • Router     — the settings button navigates via go_router
/// This screen is replaced by the real 6-tab library in M1/M4.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Spotilark'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go('/settings'),
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('M0 — Foundation',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text('Accent (runtime-swappable):',
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 24),

            // Scoped-rebuild demo: only this widget rebuilds on press.
            _CounterDemo(accent: accent),

            const SizedBox(height: 32),

            // Real drift round-trip: how many LibraryItems rows exist.
            const _DbCount(),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: accent,
        foregroundColor: Colors.black,
        onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
        child: const Icon(Icons.brightness_6),
      ),
    );
  }
}

/// Isolated counter — a [StatefulWidget] inside a Consumer that only watches
/// its own local state, so tapping it never rebuilds the parent screen.
class _CounterDemo extends ConsumerStatefulWidget {
  const _CounterDemo({required this.accent});
  final Color accent;

  @override
  ConsumerState<_CounterDemo> createState() => _CounterDemoState();
}

class _CounterDemoState extends ConsumerState<_CounterDemo> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: widget.accent),
          onPressed: () => setState(() => _count++),
          child: const Text('Tap'),
        ),
        const SizedBox(width: 16),
        Text('$_count', style: Theme.of(context).textTheme.headlineMedium),
      ],
    );
  }
}

/// Reads the live row count from drift via the databaseProvider.
class _DbCount extends ConsumerWidget {
  const _DbCount();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    return FutureBuilder<int>(
      future: db.countItems(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const CircularProgressIndicator();
        }
        if (snap.hasError) {
          return Text('DB error: ${snap.error}',
              style: const TextStyle(color: Colors.red));
        }
        return Text('Library items in DB: ${snap.data}');
      },
    );
  }
}
