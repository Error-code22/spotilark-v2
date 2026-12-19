// Track tile widget — used in all track lists
// Ported from spotilark-app v1 — ADD DON'T DELETE
//
// Tap cover = play, tap row = select, long press = context menu.
// Shows storage badge (LOC/YT/CD) and playing indicator overlay.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/lark_theme.dart';
import 'cover_art_widget.dart';

/// Storage source badge, ported from v1's _StorageBadge.
enum TrackStorage { local, stream, cloud }

/// A track row with cover art, title/artist, duration, storage badge,
/// playing indicator, and selection support.
class TrackTile extends ConsumerWidget {
  const TrackTile({
    super.key,
    required this.videoId,
    required this.title,
    this.artist = '',
    this.uploader = '',
    this.duration = Duration.zero,
    this.thumbnailUrl,
    this.storage,
    this.index,
    this.showIndex = false,
    this.onTap,        // tap row = select
    this.onPlay,       // tap cover = play
    this.onLongPress,  // long press override
    this.isSelected = false,
    this.selectionMode = false,
    this.isPlaying = false,
    this.trailing,
  });

  final String videoId;
  final String title;
  final String artist;
  final String uploader;
  final Duration duration;
  final String? thumbnailUrl;
  final TrackStorage? storage;
  final int? index;
  final bool showIndex;
  final VoidCallback? onTap;
  final VoidCallback? onPlay;
  final VoidCallback? onLongPress;
  final bool isSelected;
  final bool selectionMode;
  final bool isPlaying;
  final List<Widget>? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final lark = theme.extension<LarkThemeExtension>()?.palette;
    final primary = lark?.brandMain ?? theme.colorScheme.primary;
    final contentSoft = lark?.contentSoft ??
        theme.colorScheme.onSurface.withValues(alpha: 0.5);
    final isCurrentTrack = isPlaying;

    return GestureDetector(
      onLongPress: () {
        if (onLongPress != null) {
          onLongPress!();
        }
      },
      child: InkWell(
        onTap: selectionMode ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: isSelected
                ? primary.withValues(alpha: 0.15)
                : isCurrentTrack
                    ? primary.withValues(alpha: 0.08)
                    : Colors.transparent,
          ),
          child: Row(
            children: [
              // Selection checkbox (selection mode only)
              if (selectionMode)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? primary : Colors.transparent,
                      border: Border.all(
                        color: isSelected
                            ? primary
                            : theme.colorScheme.onSurface
                                .withValues(alpha: 0.3),
                        width: 2,
                      ),
                    ),
                    child: isSelected
                        ? const Icon(Icons.check, size: 14, color: Colors.white)
                        : null,
                  ),
                ),

              // Cover art — tap to play
              GestureDetector(
                onTap: selectionMode ? null : onPlay,
                child: Stack(
                  children: [
                    CoverArt(
                      url: thumbnailUrl,
                      size: 40,
                      borderRadius: 6,
                      coverHint: null,
                      localFilePath: null,
                    ),
                    if (isCurrentTrack)
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.4),
                            child: Center(
                              child: _PlayingIndicator(
                                color: Colors.white,
                                isPlaying: isPlaying,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(width: 12),

              // Title + artist
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'LarkMessage',
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: isCurrentTrack
                            ? primary
                            : theme.colorScheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      uploader.isNotEmpty ? uploader : artist,
                      style: TextStyle(
                        fontFamily: 'LarkDescription',
                        fontSize: 12,
                        color: contentSoft,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),

              // Duration
              if (duration.inMilliseconds > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    _formatDuration(duration),
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface
                          .withValues(alpha: 0.4),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),

              // Storage badge
              if (storage != null) _StorageBadge(storage: storage!),

              // Custom trailing widgets
              if (trailing != null) ...trailing!,
            ],
          ),
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }
}

// ─── PLAYING INDICATOR ────────────────────────────────────────────────────────
class _PlayingIndicator extends StatefulWidget {
  final Color color;
  final bool isPlaying;

  const _PlayingIndicator({required this.color, this.isPlaying = true});

  @override
  State<_PlayingIndicator> createState() => _PlayingIndicatorState();
}

class _PlayingIndicatorState extends State<_PlayingIndicator> {
  // Low-frequency timer steps instead of a 60 fps repeating controller, so a
  // single current row doesn't force the whole desktop window to redraw
  // every vsync for a tiny equalizer glyph.
  static const _tick = Duration(milliseconds: 100);
  Timer? _timer;
  double _value = 0;
  bool _forward = true;

  void _start() {
    if (_timer != null) return;
    _timer = Timer.periodic(_tick, (_) {
      if (!mounted) return;
      setState(() {
        _value += (_forward ? 1 : -1) * (_tick.inMilliseconds / 800);
        if (_value >= 1) {
          _value = 1;
          _forward = false;
        } else if (_value <= 0) {
          _value = 0;
          _forward = true;
        }
      });
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _start();
  }

  @override
  void didUpdateWidget(_PlayingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying) {
      _start();
    } else {
      _stop();
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(3, (i) {
        final height = widget.isPlaying
            ? 8.0 + (i % 2 == 0 ? _value : 1 - _value) * 8
            : 8.0;
        return Container(
          width: 3,
          height: height,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: BorderRadius.circular(2),
          ),
        );
      }),
    );
  }
}

// ─── STORAGE BADGE ────────────────────────────────────────────────────────────
class _StorageBadge extends StatelessWidget {
  final TrackStorage storage;

  const _StorageBadge({required this.storage});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (storage) {
      TrackStorage.local => ('LOC', Colors.amber),
      TrackStorage.stream => ('YT', Colors.red),
      TrackStorage.cloud => ('CD', Colors.blue),
    };

    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 8,
          fontWeight: FontWeight.w900,
          color: color,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
