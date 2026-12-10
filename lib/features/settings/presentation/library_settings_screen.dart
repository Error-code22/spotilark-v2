import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../library/data/library_providers.dart';

/// Library settings: scan filter, links to related screens, and rescan action.
class LibrarySettingsScreen extends ConsumerWidget {
  const LibrarySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minDuration = ref.watch(scanMinDurationProvider);
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _ScanFilterTile(
            minDurationMs: minDuration,
            onTap: () => _showScanFilterSheet(context, ref),
            accent: accent,
          ),
          const Divider(height: 32),
          _SectionHeader(title: 'Library tools'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.visibility_off_outlined, color: accent),
            title: const Text('Hidden files'),
            subtitle: const Text('Scanner-hidden (dot-folders, .nomedia)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/hidden-files'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_sweep_outlined, color: accent),
            title: const Text('Removed songs'),
            subtitle: const Text('User-hidden via multi-select / track menu'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/removed'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.content_copy_outlined, color: accent),
            title: const Text('Duplicates'),
            subtitle: const Text('Find and remove duplicate tracks'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/duplicates'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.bar_chart_outlined, color: accent),
            title: const Text('Listening stats'),
            subtitle: const Text('Play counts, totals, top tracks'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/stats'),
          ),
          const Divider(height: 32),
          _SectionHeader(title: 'Maintenance'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.refresh_outlined, color: accent),
            title: const Text('Rescan library'),
            subtitle: const Text('Full scan of configured folders'),
            trailing: FilledButton.tonalIcon(
              onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Rescan'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
            onTap: () => ref.read(libraryControllerProvider.notifier).rescan(),
          ),
        ],
      ),
    );
  }

  static void _showScanFilterSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _ScanFilterSheet(),
    );
  }
}

/// Tile showing the current minimum duration filter.
class _ScanFilterTile extends ConsumerWidget {
  const _ScanFilterTile({
    required this.minDurationMs,
    required this.onTap,
    required this.accent,
  });

  final int minDurationMs;
  final VoidCallback onTap;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.filter_list_outlined, color: accent),
      title: const Text('Minimum track duration'),
      subtitle: Text(
        _durationLabel(minDurationMs),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: minDurationMs == 0 ? weak : accent,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  static String _durationLabel(int milliseconds) {
    if (milliseconds == 0) return 'Off (include all audio)';
    final seconds = milliseconds ~/ 1000;
    if (seconds < 60) return '$seconds seconds';
    final minutes = seconds ~/ 60;
    return '$minutes ${minutes == 1 ? 'minute' : 'minutes'}';
  }
}

/// Bottom sheet for choosing the minimum duration filter (copied from settings_screen.dart).
class _ScanFilterSheet extends ConsumerWidget {
  const _ScanFilterSheet();

  static const _options = [
    (0, 'Off', 'Include every audio file'),
    (15000, '15 seconds', 'Skip voice notes and short effects'),
    (30000, '30 seconds', 'Skip short clips and jingles'),
    (60000, '1 minute', 'Music-only libraries'),
    (120000, '2 minutes', 'Long-form libraries'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(scanMinDurationProvider);
    final theme = Theme.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Scan filters',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Short audio is omitted from the library. The files stay on '
              'your device and come back when you lower the filter.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            const SizedBox(height: 10),
            for (final option in _options)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(
                  current == option.$1
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                  color: current == option.$1
                      ? theme.colorScheme.primary
                      : theme.hintColor,
                ),
                title: Text(option.$2),
                subtitle: Text(option.$3),
                onTap: () {
                  ref.read(scanMinDurationProvider.notifier).set(option.$1);
                  Navigator.of(context).pop();
                },
              ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(libraryControllerProvider.notifier).rescan();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Rescan now'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.textTheme.bodySmall?.color,
        ),
      ),
    );
  }
}