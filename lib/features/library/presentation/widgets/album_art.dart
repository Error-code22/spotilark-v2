import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/art_cache.dart';

/// Circular album cover with Lark's placeholder until bytes arrive.
///
/// The placeholder is the accent-tinted circle + note glyph (Lark's
/// `ic_placeholder_cover`); real art fades in over it. `albumId == null` or
/// a cached miss keeps the placeholder forever — one channel call at most.
class AlbumArt extends ConsumerWidget {
  const AlbumArt({
    super.key,
    required this.albumId,
    this.size = 48,
    this.icon = Icons.music_note,
    this.borderRadius,
  });

  final int? albumId;
  final double size;
  final IconData icon;

  /// Rounded-rectangle cover (the player's morphing square); null keeps the
  /// library's circle.
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        shape: borderRadius == null ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: borderRadius,
      ),
      child: Icon(icon, size: size * 0.5, color: accent),
    );

    if (albumId == null) return placeholder;

    final art = ref.watch(albumArtProvider(albumId!)).value;
    if (art == null) return placeholder;

    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.circular(size / 2),
      child: Image.memory(
        art,
        width: size,
        height: size,
        fit: BoxFit.cover,
        // Decode errors (corrupt embedded art) fall back to the placeholder
        // rather than a red screen.
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Rounded thumbnail for a video card; placeholder = dark tile + glyph.
class VideoThumb extends ConsumerWidget {
  const VideoThumb({
    super.key,
    required this.videoId,
    this.width = double.infinity,
    this.height = 120,
  });

  final int videoId;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placeholder = Container(
      width: width,
      height: height,
      color: Colors.black.withValues(alpha: 0.25),
      child: const Icon(Icons.videocam_off, color: Colors.white54),
    );

    final thumb = ref.watch(videoThumbProvider(videoId)).value;
    if (thumb == null) return placeholder;

    return Image.memory(
      thumb,
      width: width,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
