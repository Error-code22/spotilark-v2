import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/library_sort.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import '../../../../core/widgets/playing_wave.dart';
import '../../data/library_providers.dart';
import 'album_art.dart';

/// One row in a song list: cover + title + artist.
///
/// Structure taken from Lark's `item_media` layout (extracted layout trees
/// lines 300–301): a rounded `iv_cover` on the left, `tv_title` (one line,
/// ellipsized) above `tv_artist` (one line, ellipsized, weaker colour).
///
/// Cover art (M4): real album covers via `albumId`, fetched through the
/// Kotlin channel and memoized in [ArtCache] — the placeholder shows until
/// bytes arrive, and a miss caches so it never refetches. Active-row mark:
/// an animated wave (session 26) that follows the transport state.
class SongTile extends ConsumerWidget {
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
    this.playing = false,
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
  /// accent and marked with the playing wave, like Lark's active row.
  final bool isPlaying;

  /// Transport state: only an actually-playing current row animates its
  /// wave; paused playback freezes the bars at their current heights.
  final bool playing;

  factory SongTile.fromTrack(
    Track track, {
    Key? key,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    bool isPlaying = false,
    bool playing = false,
    ListDensity density = ListDensity.medium,
    Widget? trailing,
  }) {
    return SongTile(
      key: key,
      title: track.title,
      artist: track.artist,
      durationMs: track.durationMs,
      albumId: track.albumId,
      density: density,
      onTap: onTap,
      onLongPress: onLongPress,
      isPlaying: isPlaying,
      playing: playing,
      trailing: trailing,
    );
  }

  /// [ms] → `m:ss`. Delegates to the shared formatter (core/utils/format.dart)
  /// so library rows, seek bar and queue can never drift apart.
  static String formatDuration(int ms) => formatDurationMs(ms);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final duration = formatDuration(durationMs);
    final artSize = density.artSize;
    final shape = ref.watch(coverShapeProvider);
    final radius = BorderRadius.circular(artSize * shape.cornerRatio);

    // Active row: title in the accent colour, cover shows the live wave
    // (Lark tints the playing row with the brand accent).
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
            AlbumArt(albumId: albumId, size: artSize, borderRadius: radius),
            if (isPlaying)
              ClipRRect(
                borderRadius: radius,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.45),
                  child: Center(
                    child: PlayingWave(
                      size: artSize * 0.5,
                      color: accent,
                      animate: playing,
                    ),
                  ),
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
