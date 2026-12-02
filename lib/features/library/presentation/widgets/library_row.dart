/// Shared library row widgets: cover art + ListTile row structure.
///
/// Extracted from the duplicate ListTile + AlbumArt + Text pattern that was
/// copied across GroupTile, FolderTile, and _LibraryItemTile. Use LibraryRow
/// for any cover + title + subtitle row, and LibraryCover for the leading art.
library;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'album_art.dart';

/// Cover art for library rows.
///
/// - [albumId] set → [AlbumArt] from the desktop cache / MediaStore.
/// - [imageUrl] set → [Image.network] with placeholder fallback.
/// - Neither → accent-tinted icon container ([icon]).
///
/// Optionally paints [badge] positioned bottom-right (e.g. "PC" badge or
/// cloud online badge).
class LibraryCover extends StatelessWidget {
  const LibraryCover({
    super.key,
    this.albumId,
    this.imageUrl,
    this.icon = Icons.music_note,
    this.size = 48,
    this.borderRadius,
    this.brandedPlaceholder = true,
    this.badge,
  });

  /// Library track's album id, used to look up cached cover bytes.
  final int? albumId;

  /// Remote thumbnail URL (YouTube playlist rows, remote PC library).
  final String? imageUrl;

  /// Icon for the placeholder when no art is available.
  final IconData icon;

  /// Side of the square cover.
  final double size;

  /// Override corner radius; defaults to a squircle (25% of size).
  final BorderRadius? borderRadius;

  /// Use the branded cover placeholder for songs without artwork.
  final bool brandedPlaceholder;

  /// Optional badge positioned bottom-right of the cover.
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final radius = borderRadius ?? BorderRadius.circular(size * 0.25);

    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: radius,
      ),
      child: Icon(icon, size: size * 0.5, color: accent),
    );

    Widget cover;
    if (imageUrl != null && imageUrl!.isNotEmpty) {
      cover = ClipRRect(
        borderRadius: radius,
        child: Image.network(
          imageUrl!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          loadingBuilder: (_, child, progress) =>
              progress == null ? child : placeholder,
          errorBuilder: (_, _, _) => placeholder,
        ),
      );
    } else if (albumId != null) {
      cover = ClipRRect(
        borderRadius: radius,
        child: AlbumArt(
          albumId: albumId!,
          size: size,
          borderRadius: radius,
          brandedPlaceholder: brandedPlaceholder,
          icon: icon,
        ),
      );
    } else {
      cover = placeholder;
    }

    if (badge != null) {
      cover = Stack(
        fit: StackFit.expand,
        children: [
          cover,
          Positioned(right: 2, bottom: 2, child: badge!),
        ],
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: cover,
    );
  }
}

/// Shared library row: ListTile with cover + title + subtitle + trailing.
///
/// GroupTile, FolderTile, and any other cover/title/subtitle row use this
/// instead of inlining their own ListTile + AlbumArt + Text structure.
class LibraryRow extends StatelessWidget {
  const LibraryRow({
    super.key,
    required this.title,
    required this.subtitle,
    this.cover,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.contentPadding,
    this.titleStyle,
    this.subtitleStyle,
    this.isThreeLine = false,
  });

  /// Row title (one line, ellipsized).
  final String title;

  /// Row subtitle (one line, ellipsized). Empty hides the subtitle.
  final String subtitle;

  /// Leading cover widget, typically a [LibraryCover].
  final Widget? cover;

  /// Trailing widget, e.g. duration text.
  final Widget? trailing;

  /// Tap handler.
  final VoidCallback? onTap;

  /// Long-press handler.
  final VoidCallback? onLongPress;

  /// ListTile content padding.
  final EdgeInsetsGeometry? contentPadding;

  /// Override title text style.
  final TextStyle? titleStyle;

  /// Override subtitle text style.
  final TextStyle? subtitleStyle;

  /// Enable three-line layout (subtitle gets a Column wrapper).
  final bool isThreeLine;

  @override
  Widget build(BuildContext context) {
    final weak = Theme.of(context).extension<SpotilarkPalette>()?.contentWeak;

    return ListTile(
      contentPadding: contentPadding ??
          const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      onTap: onTap,
      onLongPress: onLongPress,
      leading: cover,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: titleStyle ?? Theme.of(context).textTheme.bodyLarge,
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: subtitleStyle ??
                  Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: weak),
            ),
      trailing: trailing,
      isThreeLine: isThreeLine,
    );
  }
}
