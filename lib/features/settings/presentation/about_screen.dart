import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/settings_providers.dart';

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
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(Icons.graphic_eq, size: 48, color: accent),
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
