import 'package:flutter/material.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import 'album_art.dart';

/// One row in a song list: cover + title + artist.
///
/// Structure taken from Lark's `item_media` layout (extracted layout trees
/// lines 300–301): a rounded `iv_cover` on the left, `tv_title` (one line,
/// ellipsized) above `tv_artist` (one line, ellipsized, weaker colour).
///
/// Cover art (M4): real album covers via `albumId`, fetched through the
/// Kotlin channel and memoized in [ArtCache] — the placeholder shows until
/// bytes arrive, and a miss caches so it never refetches.
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.title,
    required this.artist,
    required this.durationMs,
    this.albumId,
    this.density = ListDensity.medium,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.isPlaying = false,
  });

  final String title;
  final String artist;
  final int durationMs;
  final int? albumId;
  final ListDensity density;
  final VoidCallback? onTap;

  /// M8b: playlist rows open their action sheet here (M8c extends it to
  /// multi-select entry on other tabs).
  final VoidCallback? onLongPress;
  final Widget? trailing;

  /// True when this row is the currently-playing track — tinted with the
  /// accent and marked with an equalizer glyph, like Lark's active row.
  final bool isPlaying;

  factory SongTile.fromTrack(
    Track track, {
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    bool isPlaying = false,
    ListDensity density = ListDensity.medium,
    Widget? trailing,
  }) {
    return SongTile(
      title: track.title,
      artist: track.artist,
      durationMs: track.durationMs,
      albumId: track.albumId,
      density: density,
      onTap: onTap,
      onLongPress: onLongPress,
      isPlaying: isPlaying,
      trailing: trailing,
    );
  }

  /// [ms] → `m:ss`. Delegates to the shared formatter (core/utils/format.dart)
  /// so library rows, seek bar and queue can never drift apart.
  static String formatDuration(int ms) => formatDurationMs(ms);

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final duration = formatDuration(durationMs);
    final artSize = density.artSize;

    // Active row: title in the accent colour, cover shows an equalizer glyph
    // over the art (Lark tints the playing row with the brand accent).
    final titleColor = isPlaying ? accent : null;

    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: density == ListDensity.small ? 0 : 2,
      ),
      onTap: onTap,
      onLongPress: onLongPress,
      leading: SizedBox(
        width: artSize,
        height: artSize,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AlbumArt(albumId: albumId, size: artSize),
            if (isPlaying)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.graphic_eq,
                  size: artSize * 0.5,
                  color: accent,
                ),
              ),
          ],
        ),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: titleColor,
          fontWeight: isPlaying ? FontWeight.w600 : null,
        ),
      ),
      subtitle: artist.isEmpty
          ? null
          : Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(
                  context,
                ).extension<SpotilarkPalette>()?.contentWeak,
              ),
            ),
      trailing:
          trailing ??
          (duration.isEmpty
              ? null
              : Text(duration, style: Theme.of(context).textTheme.bodySmall)),
    );
  }
}
