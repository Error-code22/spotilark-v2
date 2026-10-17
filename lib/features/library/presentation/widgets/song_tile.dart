import 'package:flutter/material.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';

/// One row in a song list: cover + title + artist.
///
/// Structure taken from Lark's `item_media` layout (extracted layout trees
/// lines 300–301): a rounded `iv_cover` on the left, `tv_title` (one line,
/// ellipsized) above `tv_artist` (one line, ellipsized, weaker colour).
///
/// Cover art: Lark reads album art via a content URI keyed on `albumId`. M1
/// shows a music-note placeholder; the real art fetch lands in M4. Art is
/// fetched on demand and cached to disk — never generated per-track on the
/// main isolate (PLAN.md §2.4, the banned `palette_generator` pattern).
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.title,
    required this.artist,
    required this.durationMs,
    this.onTap,
    this.trailing,
    this.isPlaying = false,
  });

  final String title;
  final String artist;
  final int durationMs;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// True when this row is the currently-playing track — tinted with the
  /// accent and marked with an equalizer glyph, like Lark's active row.
  final bool isPlaying;

  factory SongTile.fromTrack(
    Track track, {
    VoidCallback? onTap,
    bool isPlaying = false,
  }) {
    return SongTile(
      title: track.title,
      artist: track.artist,
      durationMs: track.durationMs,
      onTap: onTap,
      isPlaying: isPlaying,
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

    // Active row: title in the accent colour, cover shows an equalizer glyph
    // (Lark tints the playing row with the brand accent).
    final titleColor = isPlaying ? accent : null;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      onTap: onTap,
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isPlaying ? 0.30 : 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          isPlaying ? Icons.graphic_eq : Icons.music_note,
          color: accent,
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
                    color: Theme.of(context)
                        .extension<SpotilarkPalette>()
                        ?.contentWeak,
                  ),
            ),
      trailing: trailing ??
          (duration.isEmpty
              ? null
              : Text(
                  duration,
                  style: Theme.of(context).textTheme.bodySmall,
                )),
    );
  }
}
