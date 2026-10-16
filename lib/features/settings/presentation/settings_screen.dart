import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/theme_controller.dart';

/// M0 placeholder for Settings. The real settings tree (theme picker, sort,
/// density, sleep timer, EQ, lyrics — PLAN.md §4.1 row 10) lands in M8.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/library'),
        ),
      ),
      body: ListView(
        children: [
          const ListTile(
            title: Text('Theme'),
            subtitle: Text('M8 will add the full theme + accent picker'),
          ),
          RadioGroup<ThemeMode>(
            groupValue: mode,
            onChanged: (m) =>
                ref.read(themeModeProvider.notifier).set(m ?? mode),
            child: const Column(
              children: [
                RadioListTile<ThemeMode>(
                  value: ThemeMode.system,
                  title: Text('System'),
                ),
                RadioListTile<ThemeMode>(
                  value: ThemeMode.light,
                  title: Text('Light'),
                ),
                RadioListTile<ThemeMode>(
                  value: ThemeMode.dark,
                  title: Text('Dark'),
                ),
              ],
            ),
          ),
          const Divider(),
          const ListTile(
            title: Text('Spotilark'),
            subtitle: Text('v0.0.1 (M0 — Foundation)'),
            leading: Icon(Icons.music_note),
          ),
        ],
      ),
    );
  }
}
