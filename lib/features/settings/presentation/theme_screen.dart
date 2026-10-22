import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/db/library_sort.dart';
import '../../../core/platform/system_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../library/data/library_providers.dart';
import '../data/settings_providers.dart';

/// Lark's Theme page (A11.1): live density previews above the actual
/// appearance controls. Changing a control updates the app immediately and
/// persists through the existing providers; there is no Apply button.
class ThemeScreen extends ConsumerWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final accent = ref.watch(accentProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final wallpaper = ref.watch(playerWallpaperProvider);
    final density = ref.watch(densityProvider);
    final coverShape = ref.watch(coverShapeProvider);
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final cardWidth = ((screenWidth - 44) / 2).clamp(160.0, 260.0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Theme'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _ThemeSectionHeader(
            'View style',
            subtitle: 'See how song rows and the mini player scale.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ListDensity>(
              key: const Key('theme-density'),
              showSelectedIcon: false,
              segments: [
                for (final option in ListDensity.values)
                  ButtonSegment(value: option, label: Text(option.label)),
              ],
              selected: {density},
              onSelectionChanged: (selection) =>
                  ref.read(densityProvider.notifier).set(selection.first),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 392,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _PreviewPhone(
                  width: cardWidth,
                  title: 'Songs',
                  countLabel: '1,284 songs',
                  density: density,
                  coverShape: coverShape,
                  artists: false,
                ),
                const SizedBox(width: 12),
                _PreviewPhone(
                  width: cardWidth,
                  title: 'Artists',
                  countLabel: '86 artists',
                  density: density,
                  coverShape: coverShape,
                  artists: true,
                ),
              ],
            ),
          ),
          const _ThemeSectionHeader('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              key: const Key('theme-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('System'),
                  icon: Icon(Icons.brightness_auto),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('Light'),
                  icon: Icon(Icons.light_mode),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('Dark'),
                  icon: Icon(Icons.dark_mode),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (selection) =>
                  ref.read(themeModeProvider.notifier).set(selection.first),
            ),
          ),
          const _ThemeSectionHeader(
            'Accent',
            subtitle: 'Used for controls, playing rows and highlights.',
          ),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: Accents.all.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final option = Accents.all[index];
                return _AccentSwatch(
                  option: option,
                  selected: option.name == accent.name,
                  onTap: () => ref.read(accentProvider.notifier).set(option),
                );
              },
            ),
          ),
          const _ThemeSectionHeader(
            'Text size',
            subtitle: 'Scales the whole interface, including the player.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<double>(
              showSelectedIcon: false,
              segments: [
                for (final value in FontScaleController.presets)
                  ButtonSegment(
                    value: value,
                    label: Text('${(value * 100).round()}%'),
                  ),
              ],
              selected: {fontScale},
              onSelectionChanged: (selection) =>
                  ref.read(fontScaleProvider.notifier).set(selection.first),
            ),
          ),
          const _ThemeSectionHeader('Player background'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (wallpaper != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      File(wallpaper),
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.broken_image_outlined,
                        color: theme.hintColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                OutlinedButton.icon(
                  onPressed: () async {
                    final path = await ref
                        .read(fileChannelProvider)
                        .pickImageCopy();
                    if (path != null) {
                      ref.read(playerWallpaperProvider.notifier).set(path);
                    }
                  },
                  icon: const Icon(Icons.image_outlined),
                  label: Text(wallpaper == null ? 'Choose photo' : 'Change'),
                ),
                if (wallpaper != null) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: () =>
                        ref.read(playerWallpaperProvider.notifier).set(null),
                    child: const Text('Remove'),
                  ),
                ],
              ],
            ),
          ),
          if (palette != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: Text(
                'Theme changes are saved automatically.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.contentWeak,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

SpotilarkPalette _paletteOf(ThemeData theme) {
  final palette = theme.extension<SpotilarkPalette>();
  if (palette != null) return palette;
  // Widget tests and any host that forgot the extension still get a sensible
  // preview instead of a null-check crash.
  return SpotilarkPalette(
    accent: theme.colorScheme.primary,
    background: theme.scaffoldBackgroundColor,
    surface: theme.colorScheme.surfaceContainerHighest,
    contentMain: theme.colorScheme.onSurface,
    contentWeak: theme.colorScheme.onSurface.withValues(alpha: 0.6),
  );
}

class _ThemeSectionHeader extends StatelessWidget {
  const _ThemeSectionHeader(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette?.contentWeak,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A small, non-interactive phone mock. It uses the real density and cover
/// shape providers, so it is a preview of the actual library rather than a
/// decorative screenshot.
class _PreviewPhone extends StatelessWidget {
  const _PreviewPhone({
    required this.width,
    required this.title,
    required this.countLabel,
    required this.density,
    required this.coverShape,
    required this.artists,
  });

  final double width;
  final String title;
  final String countLabel;
  final ListDensity density;
  final CoverShape coverShape;
  final bool artists;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _paletteOf(theme);
    final artSize = density.artSize * 0.62;
    final rowPadding = switch (density) {
      ListDensity.small => 4.0,
      ListDensity.medium => 5.5,
      ListDensity.big => 7.0,
    };
    final titleSize = switch (density) {
      ListDensity.small => 10.5,
      ListDensity.medium => 11.5,
      ListDensity.big => 12.5,
    };

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.28 : 0.08,
            ),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                palette.background,
                palette.surface.withValues(alpha: 0.75),
              ],
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 13, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '9:41',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 8,
                            color: palette.contentWeak,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          Icons.signal_cellular_alt,
                          size: 9,
                          color: palette.contentWeak,
                        ),
                        const SizedBox(width: 3),
                        Icon(Icons.wifi, size: 9, color: palette.contentWeak),
                        const SizedBox(width: 3),
                        Icon(
                          Icons.battery_full,
                          size: 9,
                          color: palette.contentWeak,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.search,
                          size: 15,
                          color: palette.contentMain,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      countLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.contentWeak,
                        fontSize: 8.5,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 0.5,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              Expanded(
                child: ListView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
                  itemCount: 3,
                  itemBuilder: (context, index) {
                    final isCurrent = index == 0;
                    final subtitle = artists
                        ? '${12 + index * 4} songs'
                        : ['M83', 'Tame Impala', 'The Weeknd'][index];
                    final rowTitle = artists
                        ? ['M83', 'Tame Impala', 'The Weeknd'][index]
                        : [
                            'Midnight City',
                            'The Less I Know the Better',
                            'Blinding Lights',
                          ][index];
                    return Padding(
                      padding: EdgeInsets.symmetric(vertical: rowPadding),
                      child: Row(
                        children: [
                          _PreviewArt(
                            side: artSize,
                            shape: coverShape,
                            index: index,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rowTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontSize: titleSize,
                                    fontWeight: isCurrent
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isCurrent
                                        ? palette.accent
                                        : palette.contentMain,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: titleSize - 2,
                                    color: palette.contentWeak,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isCurrent)
                            Icon(
                              Icons.graphic_eq,
                              size: titleSize + 2,
                              color: palette.accent,
                            )
                          else if (!artists)
                            Text(
                              ['3:42', '4:05', '3:20'][index],
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: titleSize - 2,
                                color: palette.contentWeak,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              _MiniNowPlaying(
                previewId: title,
                density: density,
                coverShape: coverShape,
                title: 'Midnight City',
                subtitle: 'M83 · Hurry Up, We\'re Dreaming',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewArt extends StatelessWidget {
  const _PreviewArt({
    required this.side,
    required this.shape,
    required this.index,
  });

  final double side;
  final CoverShape shape;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _paletteOf(theme);
    final colors = [
      [palette.accent, palette.accent.withValues(alpha: 0.42)],
      [theme.colorScheme.primary, theme.colorScheme.tertiary],
      [theme.colorScheme.secondary, theme.colorScheme.primary],
    ][index % 3];
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        borderRadius: shape == CoverShape.circle
            ? null
            : BorderRadius.circular(side * shape.cornerRatio),
        shape: shape == CoverShape.circle
            ? BoxShape.circle
            : BoxShape.rectangle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Icon(
        Icons.music_note_rounded,
        size: side * 0.55,
        color: Colors.black.withValues(alpha: 0.52),
      ),
    );
  }
}

class _MiniNowPlaying extends StatelessWidget {
  const _MiniNowPlaying({
    required this.previewId,
    required this.density,
    required this.coverShape,
    required this.title,
    required this.subtitle,
  });

  final String previewId;
  final ListDensity density;
  final CoverShape coverShape;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _paletteOf(theme);
    final height = switch (density) {
      ListDensity.small => 40.0,
      ListDensity.medium => 46.0,
      ListDensity.big => 52.0,
    };
    final artSide = switch (density) {
      ListDensity.small => 22.0,
      ListDensity.medium => 27.0,
      ListDensity.big => 32.0,
    };
    final titleSize = switch (density) {
      ListDensity.small => 8.5,
      ListDensity.medium => 9.5,
      ListDensity.big => 10.5,
    };

    return AnimatedContainer(
      key: ValueKey('theme-preview-mini-$previewId'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      height: height,
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.55 : 0.75,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _PreviewArt(side: artSide, shape: coverShape, index: 0),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: titleSize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: titleSize - 1.5,
                    color: palette.contentWeak,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.play_arrow_rounded,
            size: artSide + 2,
            color: palette.accent,
          ),
        ],
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AccentOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    return SizedBox(
      width: 64,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: option.color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? theme.colorScheme.onSurface
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check, color: theme.colorScheme.surface)
                    : null,
              ),
              const SizedBox(height: 4),
              Text(
                option.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: selected ? palette?.accent : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
