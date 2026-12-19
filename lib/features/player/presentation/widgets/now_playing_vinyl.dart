// Spotilark landscape now-playing, "vinyl" style (mockup v3).
// Needs now_playing_landscape.dart (for ThinWaveformSeekBar) in the same folder.
// Colors come from the theme. For the lavender/purple look in the mockup, use
//   ColorScheme.fromSeed(seedColor: Color(0xFF4B3380))
// or later feed in colors extracted from the artwork.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../playback/data/playback_providers.dart' show NowPlayingCoverStyle;
import 'now_playing_landscape.dart' show ThinWaveformSeekBar;

// ---------------------------------------------------------------------------
// Spinning vinyl record
// ---------------------------------------------------------------------------

class VinylDisc extends StatefulWidget {
  const VinylDisc({
    super.key,
    required this.isPlaying,
    this.labelArtwork,
    this.labelColor,
    this.secondsPerTurn = 12.0, // calm display spin (not literal 33 rpm)
  });

  final bool isPlaying;

  /// Optional artwork shown on the center label (clipped to a circle).
  final Widget? labelArtwork;
  final Color? labelColor;
  final double secondsPerTurn;

  @override
  State<VinylDisc> createState() => _VinylDiscState();
}

class _VinylDiscState extends State<VinylDisc>
    with SingleTickerProviderStateMixin {
  // Step the record at ~20 fps instead of repainting on every display vsync.
  // Spinning a large record layer at 60 fps is one of the most expensive
  // always-on animations in the player; 20 fps still reads as smooth at a
  // 12-second-per-turn calm speed while cutting frames by two thirds.
  static const _frameInterval = Duration(milliseconds: 50);

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (widget.secondsPerTurn * 1000).round()),
  );
  Timer? _spinTimer;

  void _startSpin() {
    if (_spinTimer != null) return;
    final step = _frameInterval.inMilliseconds / (widget.secondsPerTurn * 1000);
    _spinTimer = Timer.periodic(_frameInterval, (_) {
      if (!mounted) return;
      _c.value = (_c.value + step) % 1.0;
    });
  }

  void _stopSpin() {
    _spinTimer?.cancel();
    _spinTimer = null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _startSpin();
  }

  @override
  void didUpdateWidget(VinylDisc old) {
    super.didUpdateWidget(old);
    if (widget.secondsPerTurn != old.secondsPerTurn && _spinTimer != null) {
      _stopSpin();
      _startSpin();
    }
    if (widget.isPlaying) {
      _startSpin();
    } else {
      _stopSpin(); // freezes at the current angle
    }
  }

  @override
  void dispose() {
    _stopSpin();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = widget.labelColor ?? cs.primary;

    // RepaintBoundary + RotationTransition keeps the rotating layer cached,
    // which matters on weak devices.
    return RepaintBoundary(
      child: RotationTransition(
        turns: _c,
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, c) {
              final d = c.maxWidth;
              return Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(size: Size.square(d), painter: _RecordPainter()),
                  // Center label
                  Container(
                    width: d * 0.40,
                    height: d * 0.40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: label,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: widget.labelArtwork,
                  ),
                  // Spindle hole
                  Container(
                    width: d * 0.035,
                    height: d * 0.035,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cs.surface,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RecordPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;

    canvas.drawCircle(center, r, Paint()..color = const Color(0xFF1B1A26));

    // Grooves
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF2E2D3D);
    for (var f = 0.55; f < 0.98; f += 0.09) {
      canvas.drawCircle(center, r * f, groove);
    }

    // Subtle sheen so the rotation is visible even with a plain label.
    final sheen = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.07),
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.05),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.08, 0.16, 0.5, 0.58, 0.66],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, sheen);
  }

  @override
  bool shouldRepaint(_RecordPainter old) => false;
}

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class VinylNowPlaying extends StatelessWidget {
  const VinylNowPlaying({
    super.key,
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
    this.labelArtwork,
    this.videoChild,
    this.samples,
    this.lyricLines = const [],
    this.activeLyricIndex = -1,
    this.showLyrics = true,
    this.isFavorite = false,
    this.speedLabel = '1.0x',
    this.onFavorite,
    this.onRepeat,
    this.onEqualizer,
    this.onSpeed,
    this.onToggleLyrics,
    this.onLyricsTap,
    this.onQueue,
    this.coverStyle = NowPlayingCoverStyle.vinyl,
    this.onCoverStyleChanged,
    this.onMoreAboutArtist,
  });

  final String title;
  final String artist;
  final Duration position;
  final Duration duration;
  final bool isPlaying;

  /// Artwork for the record's center label (usually the cover).
  final Widget? labelArtwork;

  /// When playing a video, pass the video widget here. It replaces the record
  /// with a rounded 16:9 video view on the left.
  final Widget? videoChild;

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
  final VoidCallback? onRepeat;
  final VoidCallback? onEqualizer;
  final VoidCallback? onSpeed;
  final VoidCallback? onToggleLyrics;

  /// Tap on the lyric card, e.g. open full-screen lyrics.
  final VoidCallback? onLyricsTap;
  final VoidCallback? onQueue;

  /// Whether the artwork is the spinning vinyl record or a rounded square
  /// cover. Only applies while [videoChild] is null.
  final NowPlayingCoverStyle coverStyle;
  final ValueChanged<NowPlayingCoverStyle>? onCoverStyleChanged;

  /// Opens more information about [artist] (the artist's tracks screen).
  final VoidCallback? onMoreAboutArtist;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ColoredBox(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
      child: SafeArea(
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, c) {
              final h = c.maxHeight;
              final w = c.maxWidth;
              // Phone landscape is only ~360-420 dp tall; compact spacing and
              // control sizes keep the full transport + pills on screen there
              // while desktop windows keep the original mockup proportions.
              final compact = h < 500;
              final showArtwork = videoChild == null;
              // Reserve a strip under the artwork for the cover-style switch
              // and the "More about <artist>" action so nothing overlaps the
              // record or square cover at any height.
              final actionZoneHeight = compact ? 80.0 : 108.0;
              final artAreaHeight = showArtwork
                  ? math.max(120.0, h - actionZoneHeight)
                  : h;
              final d = math.min(artAreaHeight * 0.88, w * 0.46);
              final visible =
                  d * 0.72; // 28% of the record is cropped off-screen
              final artTop = (artAreaHeight - d) / 2;
              final squareSide = math.max(0.0, visible - 24);
              final titleSize = compact
                  ? (w * 0.030).clamp(20.0, 32.0)
                  : (w * 0.032).clamp(26.0, 44.0);
              // Below ~340 dp the lyric card would squeeze the pills off the
              // screen, so let the controls take priority.
              final showCompactLyrics = showLyrics && h >= 340;

              return Stack(
                children: [
                  // Left: record (or square cover, or video).
                  if (!showArtwork)
                    Positioned(
                      left: 32,
                      top: 0,
                      bottom: 0,
                      width: w * 0.42,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: videoChild,
                          ),
                        ),
                      ),
                    )
                  else if (coverStyle == NowPlayingCoverStyle.vinyl)
                    Positioned(
                      left: -d * 0.28,
                      top: artTop,
                      width: d,
                      height: d,
                      child: VinylDisc(
                        key: const ValueKey('now-playing-vinyl-cover'),
                        isPlaying: isPlaying,
                        labelArtwork: labelArtwork,
                      ),
                    )
                  else
                    Positioned(
                      left: 12,
                      top: (artAreaHeight - squareSide) / 2,
                      width: squareSide,
                      height: squareSide,
                      child: _SquareCover(
                        key: const ValueKey('now-playing-square-cover'),
                        artwork: labelArtwork,
                        compact: compact,
                      ),
                    ),
                  if (showArtwork)
                    Positioned(
                      left: 0,
                      top: artAreaHeight + (compact ? 2 : 6),
                      width: visible,
                      child: _ArtworkActions(
                        artist: artist,
                        compact: compact,
                        coverStyle: coverStyle,
                        onCoverStyleChanged: onCoverStyleChanged,
                        onMoreAboutArtist: onMoreAboutArtist,
                      ),
                    ),

                  // Right: info.
                  Positioned.fill(
                    left: showArtwork ? visible + 40 : w * 0.42 + 64,
                    child: Padding(
                      padding: compact
                          ? const EdgeInsets.fromLTRB(0, 12, 20, 12)
                          : const EdgeInsets.fromLTRB(0, 24, 32, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: titleSize,
                                        fontWeight: FontWeight.w600,
                                        height: 1.05,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                    SizedBox(height: compact ? 4 : 6),
                                    Text(
                                      artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: compact ? 14 : 16,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Collapse player',
                                onPressed: onCollapse,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: compact ? 8 : 20),
                          ThinWaveformSeekBar(
                            position: position,
                            duration: duration,
                            samples: samples,
                            height: compact ? 30 : 46,
                            onSeek: onSeek,
                          ),
                          SizedBox(height: compact ? 6 : 12),
                          _VinylControls(
                            isPlaying: isPlaying,
                            isFavorite: isFavorite,
                            compact: compact,
                            onPlayPause: onPlayPause,
                            onNext: onNext,
                            onPrevious: onPrevious,
                            onBack10: onBack10,
                            onForward10: onForward10,
                            onFavorite: onFavorite,
                            onRepeat: onRepeat,
                          ),
                          SizedBox(height: compact ? 8 : 16),
                          // Pills sit above the lyric preview: the preview
                          // flexes to fill leftover height, so pills placed
                          // after it get pushed off short windows.
                          Wrap(
                            spacing: compact ? 6 : 8,
                            runSpacing: compact ? 6 : 8,
                            children: [
                              _Pill(
                                key: const ValueKey('eq-tab'),
                                compact: compact,
                                icon: Icons.tune_rounded,
                                label: 'Equalizer',
                                onTap: onEqualizer,
                              ),
                              _Pill(
                                key: const ValueKey('speed-tab'),
                                compact: compact,
                                label: speedLabel,
                                onTap: onSpeed,
                              ),
                              _Pill(
                                key: const ValueKey('lyrics-tab'),
                                compact: compact,
                                icon: Icons.lyrics_outlined,
                                label: 'Lyrics',
                                selected: showLyrics,
                                onTap: onToggleLyrics,
                              ),
                              _Pill(
                                key: const ValueKey('queue-tab'),
                                compact: compact,
                                icon: Icons.queue_music_rounded,
                                label: 'Queue',
                                onTap: onQueue,
                              ),
                            ],
                          ),
                          if (showCompactLyrics) ...[
                            SizedBox(height: compact ? 8 : 12),
                            Flexible(
                              child: _LyricCard(
                                key: const ValueKey('lyrics-card'),
                                lines: lyricLines,
                                activeIndex: activeLyricIndex,
                                onTap: onLyricsTap,
                                compact: compact,
                              ),
                            ),
                          ] else
                            const Spacer(),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Controls under the artwork in the landscape player: a segmented
/// Vinyl/Square cover switch and a `More about <artist>` shortcut.
class _ArtworkActions extends StatelessWidget {
  const _ArtworkActions({
    required this.artist,
    required this.compact,
    required this.coverStyle,
    this.onCoverStyleChanged,
    this.onMoreAboutArtist,
  });

  final String artist;
  final bool compact;
  final NowPlayingCoverStyle coverStyle;
  final ValueChanged<NowPlayingCoverStyle>? onCoverStyleChanged;
  final VoidCallback? onMoreAboutArtist;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final trimmedArtist = artist.trim();
    final styleSwitch = Container(
      key: const ValueKey('cover-style-switch'),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CoverStyleSegment(
            key: const ValueKey('cover-style-vinyl'),
            icon: Icons.album_rounded,
            label: 'Vinyl',
            compact: compact,
            selected: coverStyle == NowPlayingCoverStyle.vinyl,
            onTap: onCoverStyleChanged == null
                ? null
                : () => onCoverStyleChanged!(NowPlayingCoverStyle.vinyl),
          ),
          _CoverStyleSegment(
            key: const ValueKey('cover-style-square'),
            icon: Icons.crop_square_rounded,
            label: 'Square',
            compact: compact,
            selected: coverStyle == NowPlayingCoverStyle.square,
            onTap: onCoverStyleChanged == null
                ? null
                : () => onCoverStyleChanged!(NowPlayingCoverStyle.square),
          ),
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Narrow/short landscape windows shrink the switch instead of
        // clipping it against the artwork column.
        FittedBox(fit: BoxFit.scaleDown, child: styleSwitch),
        if (onMoreAboutArtist != null && trimmedArtist.isNotEmpty) ...[
          SizedBox(height: compact ? 6 : 8),
          Material(
            color: cs.surface.withValues(alpha: 0.55),
            shape: const StadiumBorder(),
            child: InkWell(
              key: const ValueKey('more-about-artist'),
              customBorder: const StadiumBorder(),
              onTap: onMoreAboutArtist,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 12 : 16,
                  vertical: compact ? 6 : 9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.person_search_rounded,
                      size: compact ? 16 : 18,
                      color: cs.onSurface,
                    ),
                    SizedBox(width: compact ? 5 : 7),
                    Flexible(
                      child: Text(
                        'More about $trimmedArtist',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 12.5 : 14,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CoverStyleSegment extends StatelessWidget {
  const _CoverStyleSegment({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.compact,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = selected ? cs.onPrimary : cs.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? cs.primary : Colors.transparent,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 13,
              vertical: compact ? 5 : 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: compact ? 14 : 16, color: fg),
                SizedBox(width: compact ? 4 : 6),
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: compact ? 12.5 : 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded square album cover used when the vinyl disc is switched off.
class _SquareCover extends StatelessWidget {
  const _SquareCover({super.key, this.artwork, this.compact = false});

  final Widget? artwork;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(compact ? 18 : 24);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 28,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child:
            artwork ??
            ColoredBox(
              color: cs.primaryContainer,
              child: Center(
                child: Icon(
                  Icons.music_note_rounded,
                  size: compact ? 42 : 64,
                  color: cs.onPrimaryContainer,
                ),
              ),
            ),
      ),
    );
  }
}

class _VinylControls extends StatelessWidget {
  const _VinylControls({
    required this.isPlaying,
    required this.isFavorite,
    required this.onPlayPause,
    required this.onNext,
    required this.onPrevious,
    required this.onBack10,
    required this.onForward10,
    this.compact = false,
    this.onFavorite,
    this.onRepeat,
  });

  final bool isPlaying;
  final bool isFavorite;
  final bool compact;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback onBack10;
  final VoidCallback onForward10;
  final VoidCallback? onFavorite;
  final VoidCallback? onRepeat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final buttonSize = compact ? 48.0 : 60.0;
    final playIconSize = compact ? 27.0 : 32.0;
    final skipIconSize = compact ? 26.0 : 30.0;
    // The expanded player re-themes its surface to a dark purple scheme, but
    // IconButton would otherwise inherit the grey onSurfaceVariant default and
    // nearly vanish against that background.
    final iconColor = cs.onSurface;
    return Row(
      children: [
        IconButton(
          key: const ValueKey('detail-heart'),
          tooltip: 'Favorite',
          color: isFavorite ? cs.primary : iconColor,
          iconSize: compact ? 24 : 24,
          onPressed: onFavorite,
          icon: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          ),
        ),
        IconButton(
          tooltip: 'Back 10 seconds',
          color: iconColor,
          iconSize: compact ? 24 : 24,
          onPressed: onBack10,
          icon: const Icon(Icons.replay_10_rounded),
        ),
        IconButton(
          tooltip: 'Previous',
          color: iconColor,
          iconSize: skipIconSize,
          onPressed: onPrevious,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        SizedBox(width: compact ? 4 : 6),
        SizedBox(
          width: buttonSize,
          height: buttonSize,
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
              size: playIconSize,
            ),
          ),
        ),
        SizedBox(width: compact ? 4 : 6),
        IconButton(
          tooltip: 'Next',
          color: iconColor,
          iconSize: skipIconSize,
          onPressed: onNext,
          icon: const Icon(Icons.skip_next_rounded),
        ),
        IconButton(
          tooltip: 'Forward 10 seconds',
          color: iconColor,
          iconSize: compact ? 24 : 24,
          onPressed: onForward10,
          icon: const Icon(Icons.forward_10_rounded),
        ),
        IconButton(
          key: const ValueKey('mode-tab'),
          tooltip: 'Repeat',
          color: iconColor,
          iconSize: compact ? 24 : 24,
          onPressed: onRepeat,
          icon: const Icon(Icons.repeat_rounded),
        ),
      ],
    );
  }
}

/// Three-line lyric preview: previous, current (large), next.
class _LyricCard extends StatelessWidget {
  const _LyricCard({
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
      fontSize: compact ? 13 : 15,
      color: cs.onSurfaceVariant,
      height: 1.35,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 16 : 20,
          vertical: compact ? 8 : 14,
        ),
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(18),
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
                    SizedBox(height: compact ? 1 : 2),
                    Text(
                      _at(activeIndex),
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 20 : 24,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: cs.onSurface,
                      ),
                    ),
                    SizedBox(height: compact ? 1 : 2),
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
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
    this.compact = false,
  });

  final IconData? icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = selected ? cs.onPrimary : cs.onSurface;
    return Material(
      color: selected ? cs.primary : cs.surface.withValues(alpha: 0.55),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 6 : 9,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: compact ? 16 : 18, color: fg),
                SizedBox(width: compact ? 4 : 6),
              ],
              Text(
                label,
                style: TextStyle(color: fg, fontSize: compact ? 13 : 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
