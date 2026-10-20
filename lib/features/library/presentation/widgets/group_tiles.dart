import 'package:flutter/material.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import 'album_art.dart';

/// Shared row for the Artists / Albums tabs — Lark's `item_list_artist_medium`
/// / `item_list_album_medium`: circular art + title + count
/// (Screen-Spec §1.3, §3.5). Density scales the art + padding.
class GroupTile extends StatelessWidget {
  const GroupTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.albumId,
    required this.onTap,
    this.icon = Icons.music_note,
    this.artSize = 48,
  });

  final String title;
  final String subtitle;
  final int? albumId;
  final VoidCallback onTap;
  final IconData icon;
  final double artSize;

  @override
  Widget build(BuildContext context) {
    final weak = Theme.of(context).extension<SpotilarkPalette>()?.contentWeak;

    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: artSize <= 40 ? 0 : 2,
      ),
      onTap: onTap,
      leading: AlbumArt(
        albumId: albumId,
        size: artSize,
        icon: icon,
        // Albums have a real cover slot; artists keep the person glyph.
        brandedPlaceholder: albumId != null,
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: weak),
      ),
    );
  }
}

/// Folder row — Lark's `item_audio_folder_medium`: folder glyph + name +
/// song count (the nested preview strip is deferred polish, M4 design §7).
class FolderTile extends StatelessWidget {
  const FolderTile({
    super.key,
    required this.folder,
    required this.onTap,
    this.artSize = 48,
  });

  final FolderGroup folder;
  final VoidCallback onTap;
  final double artSize;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final weak = palette?.contentWeak;
    final count = '${folder.count} ${folder.count == 1 ? 'song' : 'songs'}';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      onTap: onTap,
      leading: Container(
        width: artSize,
        height: artSize,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.folder, size: artSize * 0.55, color: accent),
      ),
      title: Text(
        folder.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      subtitle: Text(
        count,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: weak),
      ),
    );
  }
}

/// Artist subtitle: "12 songs" (+ total duration when known).
String artistSubtitle(ArtistGroup a) {
  final count = '${a.count} ${a.count == 1 ? 'song' : 'songs'}';
  if (a.totalMs <= 0) return count;
  return '$count · ${formatTotalDurationMs(a.totalMs)}';
}

/// Album subtitle: "12 songs" — the artist name needs an extra query, so v1
/// keeps it at count only (Lark's album rows show count too).
String albumSubtitle(AlbumGroup a) =>
    '${a.count} ${a.count == 1 ? 'song' : 'songs'}';
