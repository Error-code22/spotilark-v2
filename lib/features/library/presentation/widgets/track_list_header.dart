import 'package:flutter/material.dart';

import '../../../../core/db/library_sort.dart';

/// Desktop-only column labels for a song list, in the spirit of Spotify's
/// `# / Title / Duration` header.
///
/// Aligned with [SongTile]: 16dp side padding, the cover column, then the
/// title, with the duration sitting just left of the row's overflow button.
class TrackListHeader extends StatelessWidget {
  const TrackListHeader({super.key, required this.density});

  final ListDensity density;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
      fontWeight: FontWeight.w600,
      letterSpacing: 0.3,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Row(
        children: [
          // Cover column.
          SizedBox(width: density.artSize),
          const SizedBox(width: 16),
          Expanded(child: Text('Title', style: style)),
          Text('Duration', style: style),
          // Room above the row's trailing more-vert button.
          const SizedBox(width: 40),
        ],
      ),
    );
  }
}
