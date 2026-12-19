import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../updater/presentation/update_section.dart';
import '../data/settings_providers.dart';
import '../data/changelog.dart';

/// Lark's About page (Settings → About): identity, the REAL installed
/// version/build (package_info_plus reads the APK manifest, so it can never
/// drift from pubspec) and the open-source licenses Flutter already bundles.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final info = ref.watch(appInfoProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
        children: [
          Center(
            child: Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: accent.withValues(alpha: 0.25)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(29),
                child: Image.asset(
                  'assets/images/cover_placeholder.png',
                  width: 112,
                  height: 112,
                  fit: BoxFit.cover,
                  cacheWidth: 336,
                  filterQuality: FilterQuality.high,
                  semanticLabel: 'Spotilark logo',
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              'Spotilark',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              info == null ? 'Version —' : 'Version ${info.versionLabel}',
              style: theme.textTheme.bodyMedium?.copyWith(color: weak),
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              'A local-first music and video player.\n'
              'Your library, everywhere, instantly.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: weak),
            ),
          ),
          const SizedBox(height: 32),
          _InfoTile(
            icon: Icons.tag,
            label: 'Version',
            value: info?.version ?? '—',
          ),
          _InfoTile(
            icon: Icons.numbers,
            label: 'Build',
            value: info?.buildNumber ?? '—',
          ),
          _InfoTile(
            icon: Icons.android,
            label: 'Package',
            value: info?.packageName ?? '—',
          ),
          const Divider(height: 32),
          const UpdateSection(),
          const Divider(height: 32),
          _WhatsNewSection(),
          const Divider(height: 32),
          Text(
            'The mark',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'One continuous stroke carries the whole idea: press play, feel '
            'the pulse, and let the wave become the S in Spotilark. The line '
            'never lifts between local files and the cloud, and its colours '
            'remember the players that inspired it.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: weak,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          _MarkPoint(
            leading: Icon(Icons.play_arrow_rounded, size: 21, color: accent),
            title: 'The play triangle',
            text: 'The centre of the app: one tap and the library starts.',
          ),
          _MarkPoint(
            leading: Icon(Icons.graphic_eq, size: 21, color: accent),
            title: 'The pulse',
            text:
                'A soundwave for rhythm, energy and the audio thread running '
                'through everything.',
          ),
          _MarkPoint(
            leading: Text(
              'S',
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w800,
                fontSize: 17,
                height: 1.1,
              ),
            ),
            title: 'The S',
            text:
                'The wave folds into an S, turning sound into the Spotilark '
                'name.',
          ),
          _MarkPoint(
            leading: Icon(Icons.all_inclusive, size: 21, color: accent),
            title: 'The continuous line',
            text:
                'One unbroken line: offline files and online listening are '
                'the same library.',
          ),
          _MarkPoint(
            leading: Icon(Icons.palette_outlined, size: 21, color: accent),
            title: 'Blue and green',
            text:
                'Blue for Lark Player’s offline roots, green for Spotify’s '
                'library DNA.',
          ),
          const Divider(height: 32),
          if (kDebugMode) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.wifi_tethering, color: accent),
              title: const Text('Stream resolver test'),
              subtitle: const Text(
                'Debug only · NewPipe on Android, yt-dlp on desktop',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/stream-test'),
            ),
            const Divider(height: 32),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.feedback_outlined, color: accent),
            title: const Text('Send feedback'),
            subtitle: const Text('Report a bug or request a feature'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/feedback'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.description_outlined, color: accent),
            title: const Text('Open-source licenses'),
            subtitle: const Text(
              'Flutter, drift, just_audio, media_kit and friends',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Spotilark',
              applicationVersion: info?.versionLabel ?? '',
            ),
          ),
        ],
      ),
    );
  }
}

/// One line in the "The mark" story: a small glyph plus a short explanation.
class _MarkPoint extends StatelessWidget {
  const _MarkPoint({
    required this.leading,
    required this.title,
    required this.text,
  });

  final Widget leading;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            child: Align(alignment: Alignment.topCenter, child: leading),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Label/value row of the identity block (version, build, package).
class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        icon,
        size: 20,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
      ),
      title: Text(label),
      trailing: Text(
        value,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
        ),
      ),
    );
  }
}

/// "What's new" section: shows the latest release expanded and the previous
/// one collapsed. Uses the static [releaseNotes] list so the screen never
/// hardcodes the installed version — the header still comes from
/// [appInfoProvider].
class _WhatsNewSection extends StatelessWidget {
  const _WhatsNewSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    // Only show the first two entries (newest + previous)
    final entries = releaseNotes.take(2).toList();
    if (entries.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "What's new",
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        ...entries.asMap().entries.map((entry) {
          final index = entry.key;
          final release = entry.value;
          final isLatest = index == 0;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (index > 0) const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isLatest ? 0.15 : 0.08),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'v${release.version}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    release.dateLabel,
                    style: theme.textTheme.bodySmall?.copyWith(color: weak),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...release.changes.map(
                (change) => Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '• ',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isLatest ? accent : weak,
                          fontWeight: isLatest
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          change,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isLatest
                                ? theme.colorScheme.onSurface
                                : weak,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }
}
