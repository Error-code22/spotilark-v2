import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/library_sort.dart';
import '../../../core/theme/app_theme.dart';
import '../data/library_providers.dart';

/// Lark's `SortBottomSheetFragment` (Screen-Spec §3.7): per-tab options with
/// the current choice checked, plus the separate "view style" (density)
/// switch at the bottom.
///
/// Writes straight into [tabSortProvider] / [densityProvider] and closes —
/// no result plumbing; the tab streams re-subscribe on change.
void showSortSheet(BuildContext context, LibraryTab tab) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final controller = ref.read(tabSortProvider.notifier);
        final current = controller.forTab(tab);
        final density = ref.watch(densityProvider);
        final shape = ref.watch(coverShapeProvider);
        // Only tabs whose rows use AlbumArt expose the shape switch (song,
        // artist and album lists). Video thumbs, folders and playlist tiles
        // have their own fixed shapes.
        final showsCoverShape =
            tab == LibraryTab.music ||
            tab == LibraryTab.artists ||
            tab == LibraryTab.albums;

        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(
                    'Sort by',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final option in _optionsFor(tab))
                  ListTile(
                    dense: true,
                    title: Text(option.label),
                    trailing: option == current
                        ? Icon(
                            Icons.check,
                            color: Theme.of(
                              context,
                            ).extension<SpotilarkPalette>()?.accent,
                          )
                        : null,
                    onTap: () {
                      controller.set(tab, option);
                      Navigator.of(context).pop();
                    },
                  ),
                const Divider(height: 24),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                  child: Text(
                    'View style',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    showsCoverShape ? 4 : 24,
                  ),
                  child: SegmentedButton<ListDensity>(
                    segments: [
                      for (final d in ListDensity.values)
                        ButtonSegment(value: d, label: Text(d.label)),
                    ],
                    selected: {density},
                    onSelectionChanged: (selection) =>
                        ref.read(densityProvider.notifier).set(selection.first),
                  ),
                ),
                if (showsCoverShape) ...[
                  const Divider(height: 24),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
                    child: Text(
                      'Cover shape',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    child: SegmentedButton<CoverShape>(
                      segments: [
                        for (final s in CoverShape.values)
                          ButtonSegment(value: s, label: Text(s.label)),
                      ],
                      selected: {shape},
                      onSelectionChanged: (selection) => ref
                          .read(coverShapeProvider.notifier)
                          .set(selection.first),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Video folders' own sort sheet (Lark's "Folders sort") — four options, no
/// view-style/cover-shape section. Kept separate from [showSortSheet] because
/// it writes [videoFolderSortProvider], not the tab sort map.
void showVideoFolderSortSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final current = ref.watch(videoFolderSortProvider);
        final accent = Theme.of(context).extension<SpotilarkPalette>()?.accent;

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  'Folders sort',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final option in videoFolderSortOptions)
                ListTile(
                  dense: true,
                  title: Text(
                    option.label,
                    style: option == current
                        ? TextStyle(color: accent, fontWeight: FontWeight.w600)
                        : null,
                  ),
                  trailing: option == current
                      ? Icon(Icons.swap_vert, color: accent)
                      : null,
                  onTap: () {
                    ref.read(videoFolderSortProvider.notifier).set(option);
                    Navigator.of(context).pop();
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Per-tab applicability, exactly Lark's sheet (§3.7). "Manual arrange" is
/// playlists-only and out of scope; "Most played" needs the play counter,
/// which M4 adds.
List<LibrarySort> _optionsFor(LibraryTab tab) => switch (tab) {
  LibraryTab.music => const [
    LibrarySort.newest,
    LibrarySort.mostPlayed,
    LibrarySort.aToZ,
    LibrarySort.artist,
    LibrarySort.longestDuration,
  ],
  LibraryTab.video => const [
    LibrarySort.newest,
    LibrarySort.mostPlayed,
    LibrarySort.aToZ,
    LibrarySort.longestDuration,
  ],
  LibraryTab.folder || LibraryTab.artists || LibraryTab.albums => const [
    LibrarySort.newest,
    LibrarySort.mostPlayed,
    LibrarySort.aToZ,
    LibrarySort.mostCount,
  ],
  // Playlists (M8b): created order / count / name. Lark's playlist
  // sheet also offers manual arrange — deferred with the reorder UI.
  LibraryTab.playlists => const [
    LibrarySort.newest,
    LibrarySort.mostCount,
    LibrarySort.aToZ,
  ],
};
