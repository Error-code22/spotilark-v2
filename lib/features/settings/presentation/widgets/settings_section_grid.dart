// Settings section grid — ported from spotilark-app v1 settings sections
// ADD DON'T DELETE
//
// A grid of section buttons, each with an icon/logo, that navigates to the
// corresponding settings page when pressed.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';

/// A settings section definition.
class SettingsSection {
  const SettingsSection({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
}

/// All settings sections, ported from v1's settings_screen.dart.
///
/// The route is a go_router path that the grid navigates to on tap.
final List<SettingsSection> kSettingsSections = const [
  SettingsSection(
    id: 'appearance',
    icon: Icons.palette_outlined,
    title: 'Appearance',
    subtitle: 'Theme, accent, fonts',
    route: '/settings/theme',
  ),
  SettingsSection(
    id: 'playback',
    icon: Icons.music_note_outlined,
    title: 'Playback',
    subtitle: 'Sleep timer, speed, gapless',
    route: '/settings/playback',
  ),
  SettingsSection(
    id: 'audioEffects',
    icon: Icons.equalizer_outlined,
    title: 'Audio Effects',
    subtitle: 'EQ, bass boost, virtualizer',
    route: '/settings/eq',
  ),
  SettingsSection(
    id: 'audioQuality',
    icon: Icons.high_quality_outlined,
    title: 'Audio Quality',
    subtitle: 'Streaming and downloads',
    route: '/settings/quality',
  ),
  SettingsSection(
    id: 'library',
    icon: Icons.library_music_outlined,
    title: 'Library',
    subtitle: 'Scan folders, filters',
    route: '/settings/library',
  ),
  SettingsSection(
    id: 'downloads',
    icon: Icons.download_done_outlined,
    title: 'Downloads',
    subtitle: 'yt-dlp, ffmpeg, opt-in',
    route: '/settings/downloads',
  ),
  SettingsSection(
    id: 'tools',
    icon: Icons.build_circle_outlined,
    title: 'Tools',
    subtitle: 'YouTube engine (yt-dlp)',
    route: '/settings/ytdlp',
  ),
  SettingsSection(
    id: 'connect',
    icon: Icons.laptop_chromebook_outlined,
    title: 'Connect',
    subtitle: 'Laptop remote & pairing',
    route: '/settings/connect',
  ),
  SettingsSection(
    id: 'musicServer',
    icon: Icons.router_outlined,
    title: 'Music server',
    subtitle: 'Home & School laptop libraries',
    route: '/server-settings',
  ),
  SettingsSection(
    id: 'lyrics',
    icon: Icons.lyrics_outlined,
    title: 'Lyrics',
    subtitle: 'AI sync & Groq key',
    route: '/settings/lyrics',
  ),
  SettingsSection(
    id: 'feedback',
    icon: Icons.feedback_outlined,
    title: 'Feedback',
    subtitle: 'Report bugs, request features',
    route: '/settings/feedback',
  ),
  SettingsSection(
    id: 'about',
    icon: Icons.info_outlined,
    title: 'About',
    subtitle: 'Version and legal',
    route: '/settings/about',
  ),
];

/// Grid of settings section buttons. Each button shows an icon, title, and
/// subtitle, and navigates to [SettingsSection.route] on tap.
class SettingsSectionGrid extends StatelessWidget {
  const SettingsSectionGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final isDark = theme.brightness == Brightness.dark;

    // The shell adds the mini-pill height to MediaQuery.padding.bottom while a
    // track is loaded; honour it so the last row is never hidden under the pill.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Desktop/tablet: wide, short cards (icon beside text) so all sections
        // fit on one screen. Phone portrait keeps the original square-ish grid.
        final wide = constraints.maxWidth >= 700;
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + bottomInset),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: wide ? 420 : 320,
            childAspectRatio: wide ? 2.6 : 1.1,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: kSettingsSections.length,
          itemBuilder: (context, index) {
            final section = kSettingsSections[index];
            return _SectionButton(
              section: section,
              accent: accent,
              isDark: isDark,
              wide: wide,
            );
          },
        );
      },
    );
  }
}

/// One section button in the grid.
class _SectionButton extends StatelessWidget {
  final SettingsSection section;
  final Color accent;
  final bool isDark;
  final bool wide;

  const _SectionButton({
    required this.section,
    required this.accent,
    required this.isDark,
    this.wide = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final iconBox = Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        section.icon,
        color: accent,
        size: 20,
      ),
    );
    final title = Text(
      section.title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.onSurface,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: wide ? TextAlign.start : TextAlign.center,
    );
    final subtitle = Text(
      section.subtitle,
      style: TextStyle(
        fontSize: 11,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
      ),
      maxLines: wide ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      textAlign: wide ? TextAlign.start : TextAlign.center,
    );
    return Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push(section.route),
        child: Padding(
          padding: EdgeInsets.all(wide ? 14 : 10),
          child: wide
              ? Row(
                  children: [
                    iconBox,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [title, const SizedBox(height: 2), subtitle],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    iconBox,
                    const SizedBox(height: 8),
                    title,
                    const SizedBox(height: 4),
                    subtitle,
                  ],
                ),
        ),
      ),
    );
  }
}
