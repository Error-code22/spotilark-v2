import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../library/data/cover_art_providers.dart';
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
              onPressed: () =>
                  ref.read(libraryControllerProvider.notifier).rescan(),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Rescan'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
            ),
            onTap: () => ref.read(libraryControllerProvider.notifier).rescan(),
          ),
          _FetchMissingCoversTile(accent: accent),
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

/// Maintenance action: look up online covers for albums with no local art.
class _FetchMissingCoversTile extends ConsumerWidget {
  const _FetchMissingCoversTile({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(coverArtBackfillProvider);
    final running = state.isRunning;
    final subtitle = switch (state.status) {
      CoverArtBackfillStatus.running =>
        state.total > 0
            ? 'Searching catalogs… ${state.processed}/${state.total}'
            : 'Searching catalogs…',
      CoverArtBackfillStatus.done => _summary(state),
      CoverArtBackfillStatus.idle =>
        'Looks up covers online for albums with no local art',
    };

    void start() =>
        ref.read(libraryControllerProvider.notifier).fetchMissingCovers();

    return ListTile(
      key: const ValueKey('fetch-missing-covers'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.image_search_outlined, color: accent),
      title: const Text('Fetch missing covers'),
      subtitle: Text(subtitle),
      trailing: running
          ? const SizedBox(
              key: ValueKey('fetch-missing-covers-progress'),
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : FilledButton.tonalIcon(
              key: const ValueKey('fetch-missing-covers-button'),
              onPressed: start,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Fetch'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
            ),
      onTap: running ? null : start,
    );
  }

  static String _summary(CoverArtBackfillState state) {
    if (state.offline) {
      return 'Offline — ${state.added} added, ${state.failed} failed. '
          'Try again later.';
    }
    final parts = <String>[];
    if (state.added > 0) parts.add('${state.added} added');
    if (state.notFound > 0) parts.add('${state.notFound} not found');
    if (state.failed > 0) parts.add('${state.failed} failed');
    if (parts.isEmpty) return 'All albums already have covers';
    return 'Last run: ${parts.join(', ')}';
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
    (10000, '10 seconds', 'Skip 2–5s game clips and short voice notes'),
    (15000, '15 seconds', 'Skip voice notes and short effects (default)'),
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
                  // Apply immediately so short clips disappear (or return)
                  // without making the user find "Rescan library" too.
                  ref.read(libraryControllerProvider.notifier).rescan();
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
