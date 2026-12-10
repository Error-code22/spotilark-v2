import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../lyrics/lyrics_providers.dart';

/// Lyrics settings — shows enabled sources and the online toggle.
/// No AI/Groq sync in this build; lyrics come from open keyless sources only.
class LyricsSettingsScreen extends ConsumerWidget {
  const LyricsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onlineEnabled = ref.watch(lyricsOnlineProvider);
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lyrics'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _OnlineTile(
            enabled: onlineEnabled,
            onChanged: (v) =>
                ref.read(lyricsOnlineProvider.notifier).set(v),
            accent: accent,
          ),
          const Divider(height: 32),
          _SourcesSection(accent: accent),
          const Divider(height: 32),
          _NoteTile(
            icon: Icons.info_outline,
            title: 'AI / Groq sync',
            message:
                'Not enabled in this build. Lyrics are fetched from open '
                'keyless sources only. No API keys, no paid tiers, no '
                'server-side processing.',
            accent: accent,
          ),
          _NoteTile(
            icon: Icons.description_outlined,
            title: 'Local .lrc files',
            message:
                'Sidecar `.lrc` files next to audio tracks are always used '
                'first. Online fetch only runs when no local lyrics exist.',
            accent: accent,
          ),
          _NoteTile(
            icon: Icons.cloud_sync_outlined,
            title: 'Cached lyrics',
            message:
                'Fetched lyrics are stored locally in the app database. '
                'They persist across restarts and work offline.',
            accent: accent,
          ),
        ],
      ),
    );
  }
}

/// Online fetch toggle tile.
class _OnlineTile extends ConsumerWidget {
  const _OnlineTile({
    required this.enabled,
    required this.onChanged,
    required this.accent,
  });

  final bool enabled;
  final ValueChanged<bool> onChanged;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Search lyrics online'),
      subtitle: Text(
        enabled
            ? 'Enabled — fetches from LRCLIB, SyncLRC, Lyrics.ovh'
            : 'Disabled — only local .lrc files are used',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: enabled ? accent : weak,
        ),
      ),
      value: enabled,
      onChanged: onChanged,
      secondary: Icon(
        Icons.lyrics_outlined,
        color: enabled ? accent : weak,
      ),
    );
  }
}

/// Section listing the available lyrics sources.
class _SourcesSection extends StatelessWidget {
  const _SourcesSection({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Enabled sources (in priority order)',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.textTheme.bodySmall?.color,
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _SourceTile(
                name: 'LRCLIB',
                sync: 'Line-synced (LRC) + plain',
                details:
                    'Broad community database. Keyless. Tries exact match '
                    '(title+artist+album+duration) then search.',
                accent: accent,
              ),
              const Divider(height: 1, indent: 56),
              _SourceTile(
                name: 'SyncLRC',
                sync: 'Word-synced (Enhanced LRC) + line + plain',
                details:
                    'Keyless, 30 req/min. Enhanced LRC with karaoke-style '
                    'word timestamps when available.',
                accent: accent,
              ),
              const Divider(height: 1, indent: 56),
              _SourceTile(
                name: 'Genius (optional)',
                sync: 'Plain text only',
                details:
                    'Only compiled in with `--dart-define '
                    'GENIUS_ACCESS_TOKEN=…`. Never beats a synced source.',
                accent: accent,
              ),
              const Divider(height: 1, indent: 56),
              _SourceTile(
                name: 'Lyrics.ovh',
                sync: 'Plain text only',
                details:
                    'Last-resort fallback. Simple artist/title lookup. '
                    'Plain text, no sync.',
                accent: accent,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A single source info tile.
class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.name,
    required this.sync,
    required this.details,
    required this.accent,
  });

  final String name;
  final String sync;
  final String details;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Icon(Icons.music_note_outlined, color: accent, size: 24),
      title: Text(name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(
            sync,
            style: theme.textTheme.bodySmall?.copyWith(color: accent),
          ),
          const SizedBox(height: 2),
          Text(
            details,
            style: theme.textTheme.bodySmall?.copyWith(color: weak, height: 1.3),
          ),
        ],
      ),
      dense: true,
      minVerticalPadding: 8,
    );
  }
}

/// A simple informational note tile.
class _NoteTile extends StatelessWidget {
  const _NoteTile({
    required this.icon,
    required this.title,
    required this.message,
    required this.accent,
  });

  final IconData icon;
  final String title;
  final String message;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: accent),
      title: Text(title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          message,
          style: theme.textTheme.bodySmall?.copyWith(color: weak, height: 1.4),
        ),
      ),
      dense: true,
      minVerticalPadding: 12,
    );
  }
}