import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/db/app_database.dart' show Track;
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../data/duplicate_finder.dart';
import '../data/duplicate_providers.dart';
import '../data/library_providers.dart';
import 'widgets/album_art.dart';
import 'widgets/library_states.dart';

/// "Remove" in Spotilark is a library hide, never a file delete, so the
/// duplicate finder is safe by construction: it can only make rows disappear
/// from the list, and Settings → Removed songs puts them back.
class DuplicateFinderScreen extends ConsumerStatefulWidget {
  const DuplicateFinderScreen({super.key});

  @override
  ConsumerState<DuplicateFinderScreen> createState() =>
      _DuplicateFinderScreenState();
}

class _DuplicateFinderScreenState extends ConsumerState<DuplicateFinderScreen> {
  /// signature -> track id the user chose to keep.
  final _chosen = <String, int>{};

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final groups = ref.watch(duplicatesProvider);
    final copies = groups.fold(0, (sum, group) => sum + group.extraCopies);

    return Scaffold(
      appBar: AppBar(title: const Text('Duplicates')),
      body: groups.isEmpty
          ? const LibraryMessage(
              icon: Icons.content_copy_outlined,
              title: 'No duplicates found',
              message:
                  'Spotilark compares title, artist and length. Files that '
                  'match within a few seconds are shown here.',
            )
          : ListView.builder(
              padding: EdgeInsets.only(
                top: 8,
                bottom: 24 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: groups.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _Summary(
                    groups: groups.length,
                    copies: copies,
                    bytes: groups.fold(
                      0,
                      (sum, group) => sum + group.wastedBytes,
                    ),
                  );
                }
                final group = groups[index - 1];
                return _GroupCard(
                  group: group,
                  keepId: _keepIdFor(group),
                  onSelect: (id) =>
                      setState(() => _chosen[group.signature] = id),
                );
              },
            ),
      bottomNavigationBar: groups.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: () => _removeCopies(groups),
                  icon: const Icon(Icons.cleaning_services_outlined),
                  label: Text(
                    'Keep 1, remove ${copies == 1 ? '1 copy' : '$copies copies'}',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                  ),
                ),
              ),
            ),
    );
  }

  int _keepIdFor(DuplicateGroup group) {
    final chosen = _chosen[group.signature];
    if (chosen != null && group.tracks.any((track) => track.id == chosen)) {
      return chosen;
    }
    return group.suggested.id;
  }

  Future<void> _removeCopies(List<DuplicateGroup> groups) async {
    final toHide = <int>[];
    var files = 0;
    for (final group in groups) {
      final keep = _keepIdFor(group);
      for (final track in group.tracks) {
        if (track.id == keep) continue;
        toHide.add(track.id);
        files++;
      }
    }
    if (toHide.isEmpty) return;

    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove $files ${files == 1 ? 'copy' : 'copies'}?'),
        content: const Text(
          'They will be hidden from your library and playlists. The files '
          'stay on your device: you can bring them back from Settings → '
          'Removed songs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref.read(libraryRepositoryProvider).setTracksHidden(toHide);
    _chosen.clear();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Removed $files ${files == 1 ? 'copy' : 'copies'} · files are still '
          'on disk',
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.groups,
    required this.copies,
    required this.bytes,
  });

  final int groups;
  final int copies;
  final int bytes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak =
        theme.extension<SpotilarkPalette>()?.contentWeak ?? theme.hintColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Text(
        '$groups ${groups == 1 ? 'set' : 'sets'} · $copies extra '
        '${copies == 1 ? 'copy' : 'copies'} · '
        '${formatBytes(bytes)} of duplicate files',
        style: theme.textTheme.bodyMedium?.copyWith(color: weak),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.keepId,
    required this.onSelect,
  });

  final DuplicateGroup group;
  final int keepId;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final weak = palette?.contentWeak ?? theme.hintColor;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: palette?.surface ?? theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.title.isEmpty ? 'Untitled' : group.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        group.artist.isEmpty ? 'Unknown artist' : group.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: weak),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${group.tracks.length} copies',
                  style: theme.textTheme.bodySmall?.copyWith(color: weak),
                ),
              ],
            ),
          ),
          for (final track in group.tracks)
            _CandidateRow(
              track: track,
              selected: track.id == keepId,
              onTap: () => onSelect(track.id),
            ),
        ],
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    required this.track,
    required this.selected,
    required this.onTap,
  });

  final Track track;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final weak = palette?.contentWeak ?? theme.hintColor;
    final format = _formatLine(track);

    return Semantics(
      selected: selected,
      button: true,
      label: 'Keep ${track.fileName.isEmpty ? track.title : track.fileName}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : Colors.transparent,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              AlbumArt(albumId: track.albumId, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            track.fileName.isEmpty
                                ? track.title
                                : track.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        if (selected)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Keep',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.black,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      track.folderPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: weak,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      format,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: weak,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _SelectionDot(selected: selected, accent: accent),
            ],
          ),
        ),
      ),
    );
  }

  /// `FLAC · 892 kbps · 32.4 MB`, dropping the parts the file does not report.
  String _formatLine(Track track) {
    final parts = <String>[];
    final name = track.fileName;
    final dot = name.lastIndexOf('.');
    if (dot >= 0 && dot < name.length - 1) {
      parts.add(name.substring(dot + 1).toUpperCase());
    }
    if ((track.bitrate ?? 0) > 0) parts.add('${track.bitrate} kbps');
    if (track.sizeBytes > 0) parts.add(formatBytes(track.sizeBytes));
    if (parts.isEmpty) return p.basename(track.folderPath);
    return parts.join(' · ');
  }
}

class _SelectionDot extends StatelessWidget {
  const _SelectionDot({required this.selected, required this.accent});

  final bool selected;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final border = Theme.of(context).colorScheme.outline;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? accent : Colors.transparent,
        border: Border.all(color: selected ? accent : border, width: 2),
      ),
      child: selected
          ? const Icon(Icons.check, size: 14, color: Colors.black)
          : null,
    );
  }
}
