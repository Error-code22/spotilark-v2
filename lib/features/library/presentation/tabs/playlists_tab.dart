import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Playlists tab placeholder. Lark's tab lists Recent played / Liked /
/// user playlists (`MainPlaylistFragment`); ours needs the favorites +
/// playlist schema, which lands with M8's library extensions (M3 design
/// deferrals). Honest empty state rather than a fake list.
class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.playlist_play, size: 64, color: accent),
            const SizedBox(height: 16),
            Text('Playlists',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Liked songs and custom playlists arrive with the favorites '
              'update.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
