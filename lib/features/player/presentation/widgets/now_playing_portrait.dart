// Spotilark portrait now-playing (phones), matching the lavender mockup.
// Needs now_playing_landscape.dart (for ThinWaveformSeekBar) in the same folder.
// Colors come from the theme. For the lavender/purple look use
//   ColorScheme.fromSeed(seedColor: Color(0xFF4B3380))
// or feed in colors extracted from the artwork later.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'now_playing_landscape.dart' show ThinWaveformSeekBar;

class PortraitNowPlaying extends StatelessWidget {
  const PortraitNowPlaying({
    super.key,
    required this.artwork,
    required this.title,
    required this.artist,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onSeek,
    required this.onBack10,
    required this.onForward10,
    required this.onCollapse,
    this.samples,
    this.lyricLines = const [],
    this.activeLyricIndex = -1,
    this.showLyrics = true,
    this.isFavorite = false,
    this.speedLabel = '1.0x',
    this.onFavorite,
    this.onMore,
    this.onRepeat,
    this.onEqualizer,
    this.onSpeed,
    this.onToggleLyrics,
    this.onLyricsTap,
    this.onQueue,
    this.onZoom,
    this.compact = false,
  });

  /// Your existing artwork widget (or video). Shown as a large rounded square.
  final Widget artwork;
  final String title;
  final String artist;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final List<double>? samples;
  final List<String> lyricLines;
  final int activeLyricIndex;
  final bool showLyrics;
  final bool isFavorite;
  final String speedLabel;

  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onBack10;
  final VoidCallback onForward10;
  final VoidCallback onCollapse;
  final VoidCallback? onFavorite;
  final VoidCallback? onMore;
  final VoidCallback? onRepeat;
  final VoidCallback? onEqualizer;
  final VoidCallback? onSpeed;
  final VoidCallback? onToggleLyrics;

  /// Tap on the lyrics card, e.g. open full-screen lyrics.
  final VoidCallback? onLyricsTap;
  final VoidCallback? onQueue;

  /// When set (desktop right-side panel), shows a button that zooms the panel
  /// into the full-screen landscape player.
  final VoidCallback? onZoom;

  /// Tightens spacing and the cover ratio for the shorter desktop side panel
  /// so the controls and pill row fit without scrolling at common heights.
  /// In compact mode the waveform/time labels/transport/favorite are omitted
  /// here and rendered by the desktop bottom pill instead.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    // The floating desktop panel paints its own cover-tinted rounded window;
    // the compact layout stays transparent so that surface shows through.
    return ColoredBox(
      color: compact
          ? Colors.transparent
          : cs.surfaceContainerHighest.withValues(alpha: 0.5),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            final h = c.maxHeight;
            // Cover: as wide as the screen allows. The compact desktop panel
            // gives the cover a larger share of its height (~46%) so it reads
            // as the hero, while the phone keeps ~42% so controls always fit.
            final cover = math.min(
              math.max(0.0, w - 52),
              h * (compact ? 0.46 : 0.42),
            );

            // The scroll view is only a safety net for very short windows.
            // The outer Column is constrained to at least the viewport height
            // (so spaceBetween acts like the mockup's Spacer) while remaining
            // scrollable when the content is taller than a short window. No
            // Expanded/Spacer is used inside the scroll view: flex children in
            // an unbounded height would throw.
            return SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: h),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    compact ? 0 : 4,
                    20,
                    compact ? 10 : 16,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                tooltip: 'Collapse player',
                                onPressed: onCollapse,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (onZoom != null)
                                    IconButton(
                                      key: const ValueKey('zoom-player'),
                                      tooltip: 'Full-screen player',
                                      onPressed: onZoom,
                                      icon: const Icon(
                                        Icons.open_in_full_rounded,
                                      ),
                                    ),
                                  IconButton(
                                    key: const ValueKey('track-more'),
                                    tooltip: 'More',
                                    onPressed: onMore,
                                    icon: const Icon(Icons.more_vert_rounded),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          SizedBox(height: compact ? 2 : 8),

                          // Cover
                          SizedBox(
                            key: const ValueKey('now-playing-cover'),
                            width: cover,
                            height: cover,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(22),
                                boxShadow: [
                                  BoxShadow(
                                    color: cs.primary.withValues(alpha: 0.28),
                                    blurRadius: 28,
                                    offset: const Offset(0, 14),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(22),
                                child: artwork,
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 12 : 22),

                          // Title row
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w600,
                                        height: 1.1,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // The compact desktop right panel leaves the
                              // favorite control in the bottom pill.
                              if (!compact)
                                IconButton(
                                  key: const ValueKey('detail-heart'),
                                  tooltip: 'Favorite',
                                  onPressed: onFavorite,
                                  icon: Icon(
                                    isFavorite
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                  ),
                                ),
                            ],
                          ),

                          // The compact desktop right panel delegates the
                          // waveform, time labels and transport buttons to the
                          // bottom pill; only the full mobile portrait player
                          // renders them here.
                          if (!compact) ...[
                            const SizedBox(height: 14),

                            // Thin waveform + times
                            ThinWaveformSeekBar(
                              position: position,
                              duration: duration,
                              samples: samples,
                              height: 44,
                              onSeek: onSeek,
                            ),
                            const SizedBox(height: 10),

                            // Controls
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: _controlButtons(cs),
                            ),
                          ],

                          // Lyrics card fills the remaining space on tall phones.
                          if (showLyrics) ...[
                            SizedBox(height: compact ? 12 : 16),
                            _LyricsCard(
                              key: const ValueKey('lyrics-card'),
                              lines: lyricLines,
                              activeIndex: activeLyricIndex,
                              onTap: onLyricsTap,
                              compact: compact,
                            ),
                          ],
                        ],
                      ),
                      SizedBox(height: compact ? 8 : 14),

                      // Pill row, anchored to the bottom by spaceBetween.
                      // Wrap instead of Row so long labels / large text scales
                      // fold onto a second line rather than overflow.
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 8,
                        children: [
                          _Pill(
                            key: const ValueKey('eq-tab'),
                            icon: Icons.tune_rounded,
                            tooltip: 'Equalizer',
                            onTap: onEqualizer,
                          ),
                          _Pill(
                            key: const ValueKey('speed-tab'),
                            label: speedLabel,
                            onTap: onSpeed,
                          ),
                          _Pill(
                            key: const ValueKey('lyrics-tab'),
                            icon: Icons.lyrics_outlined,
                            label: 'Lyrics',
                            selected: showLyrics,
                            onTap: onToggleLyrics,
                          ),
                          _Pill(
                            key: const ValueKey('queue-tab'),
                            icon: Icons.queue_music_rounded,
                            tooltip: 'Queue',
                            onTap: onQueue,
                          ),
                          _Pill(
                            key: const ValueKey('mode-tab'),
                            icon: Icons.repeat_rounded,
                            tooltip: 'Repeat',
                            onTap: onRepeat,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _controlButtons(ColorScheme cs) {
    return [
      IconButton(
        tooltip: 'Back 10 seconds',
        iconSize: 28,
        onPressed: onBack10,
        icon: const Icon(Icons.replay_10_rounded),
      ),
      IconButton(
        tooltip: 'Previous',
        iconSize: 34,
        onPressed: onPrevious,
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      SizedBox(
        width: 64,
        height: 64,
        child: FilledButton(
          style: FilledButton.styleFrom(
            shape: const CircleBorder(),
            padding: EdgeInsets.zero,
            backgroundColor: cs.primary,
            foregroundColor: cs.onPrimary,
          ),
          onPressed: onPlayPause,
          child: Icon(
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 34,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Next',
        iconSize: 34,
        onPressed: onNext,
        icon: const Icon(Icons.skip_next_rounded),
      ),
      IconButton(
        tooltip: 'Forward 10 seconds',
        iconSize: 28,
        onPressed: onForward10,
        icon: const Icon(Icons.forward_10_rounded),
      ),
    ];
  }
}

/// Three lines: previous (dim), current (large), next (dim).
class _LyricsCard extends StatelessWidget {
  const _LyricsCard({
    super.key,
    required this.lines,
    required this.activeIndex,
    this.onTap,
    this.compact = false,
  });

  final List<String> lines;
  final int activeIndex;
  final VoidCallback? onTap;
  final bool compact;

  String _at(int i) => (i >= 0 && i < lines.length) ? lines[i] : '';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dim = TextStyle(
      fontSize: compact ? 13 : 14,
      height: 1.35,
      color: cs.onSurfaceVariant,
    );

    return Material(
      color: cs.surface.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: compact ? 9 : 12,
            ),
            child: lines.isEmpty
                ? Text('No lyrics for this song', style: dim)
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Column(
                      key: ValueKey(activeIndex),
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _at(activeIndex - 1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dim,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _at(activeIndex),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 17 : 18,
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _at(activeIndex + 1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dim,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    this.icon,
    this.label,
    this.tooltip,
    this.selected = false,
    this.onTap,
  });

  final IconData? icon;
  final String? label;
  final String? tooltip;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = selected ? cs.onPrimary : cs.onSurface;

    final child = Material(
      color: selected ? cs.primary : cs.surface.withValues(alpha: 0.55),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: label != null ? 14 : 10,
              vertical: 8,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) Icon(icon, size: 20, color: fg),
                if (icon != null && label != null) const SizedBox(width: 6),
                if (label != null)
                  Text(label!, style: TextStyle(color: fg, fontSize: 14)),
              ],
            ),
          ),
        ),
      ),
    );

    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}
