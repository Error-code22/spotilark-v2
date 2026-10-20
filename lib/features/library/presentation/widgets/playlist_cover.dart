import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Playlist artwork: the user's chosen cover when present, otherwise Lark's
/// neutral queue-music tile. Keeping the fallback in one widget guarantees the
/// tab and the detail header can never disagree.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.coverPath,
    required this.size,
    this.borderRadius = 10,
  });

  final String? coverPath;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(
        Icons.queue_music,
        size: size * 0.5,
        color:
            Theme.of(context).extension<SpotilarkPalette>()?.accent ??
            SpotilarkPalette.defaultAccent,
      ),
    );

    final path = coverPath;
    if (path == null || path.isEmpty) return fallback;
    final file = File(path);
    if (!file.existsSync()) return fallback;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.file(
        file,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
