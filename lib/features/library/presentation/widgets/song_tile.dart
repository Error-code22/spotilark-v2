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
    this.artUrl,
    this.artFallbackUrl,
    this.density = ListDensity.medium,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.isPlaying = false,
    this.playing = false,
    this.progress,
    this.progressLabel,
    this.online = false,
  });

  final String title;
  final String artist;
  final int durationMs;
  final int? albumId;

  /// Remote thumbnail for YouTube playlist rows. Local rows leave this null
  /// and keep using [albumId]; a load miss falls back to the placeholder.
  final String? artUrl;

  /// Second remote candidate tried once if [artUrl] fails (YouTube maxres
  /// stills are not published for every upload).
  final String? artFallbackUrl;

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

  /// 0..1 checkpoint marker for Continue listening. Null keeps the normal
  /// two-line Lark row; non-null adds a slim progress bar under the artist.
  final double? progress;

  /// Short right-aligned caption next to [progress], e.g. "1 h 12 min left".
  final String? progressLabel;

  /// True when the row belongs to a remote (YouTube) source — paints a small
  /// cloud badge on the cover art without changing the row layout.
  final bool online;

  factory SongTile.fromTrack(
    Track track, {
    Key? key,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    bool isPlaying = false,
    bool playing = false,
    ListDensity density = ListDensity.medium,
    Widget? trailing,
    double? progress,
    String? progressLabel,
    bool online = false,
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
      progress: progress,
      progressLabel: progressLabel,
      online: online,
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
            if (artUrl != null && artUrl!.isNotEmpty)
              _NetworkArt(
                url: artUrl!,
                fallbackUrl: artFallbackUrl,
                size: artSize,
                borderRadius: radius,
                fallback: AlbumArt(
                  albumId: albumId,
                  size: artSize,
                  borderRadius: radius,
                ),
              )
            else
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
            if (online)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.cloud_outlined,
                      size: 10,
                      color: Colors.white,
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
      isThreeLine: progress != null,
      subtitle: artist.isEmpty && progress == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (artist.isNotEmpty)
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(
                        context,
                      ).extension<SpotilarkPalette>()?.contentWeak,
                    ),
                  ),
                if (progress != null) ...[
                  if (artist.isNotEmpty) const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress!.clamp(0.0, 1.0),
                            minHeight: 3,
                            color: accent,
                            backgroundColor: accent.withValues(alpha: 0.16),
                          ),
                        ),
                      ),
                      if (progressLabel != null &&
                          progressLabel!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          progressLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).extension<SpotilarkPalette>()?.contentWeak,
                              ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
      trailing:
          trailing ??
          (duration.isEmpty
              ? null
              : Text(duration, style: Theme.of(context).textTheme.bodySmall)),
    );
  }
}

/// Network cover used by imported YouTube playlist rows. The fallback paints
/// immediately, so a slow or failed thumbnail never leaves a hole in the list.
class _NetworkArt extends StatefulWidget {
  const _NetworkArt({
    required this.url,
    this.fallbackUrl,
    required this.size,
    required this.borderRadius,
    required this.fallback,
  });

  final String url;
  final String? fallbackUrl;
  final double size;
  final BorderRadius borderRadius;
  final Widget fallback;

  @override
  State<_NetworkArt> createState() => _NetworkArtState();
}

class _NetworkArtState extends State<_NetworkArt> {
  var _triedFallback = false;

  @override
  void didUpdateWidget(covariant _NetworkArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _triedFallback = false;
  }

  @override
  Widget build(BuildContext context) {
    final url = _triedFallback ? widget.fallbackUrl : widget.url;
    if (url == null || url.isEmpty) return widget.fallback;
    final decode = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(16, 2048);

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Image.network(
        url,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: decode,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : widget.fallback,
        errorBuilder: (_, _, _) {
          final retry = !_triedFallback && widget.fallbackUrl != null;
          if (retry) {
            // errorBuilder runs during layout; swap after this frame.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _triedFallback = true);
            });
          }
          return widget.fallback;
        },
      ),
    );
  }
}
