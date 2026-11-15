import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/library_providers.dart';
import 'widgets/library_states.dart';

/// Restore point for folders hidden from the "Video folders" card list.
///
/// Hidden paths live in `app_settings`, so they survive rescans, restarts and
/// backup/restore. Hiding only affects the folder cards — the Videos tab and
/// every video inside the folder remain playable.
class HiddenVideoFoldersScreen extends ConsumerWidget {
  const HiddenVideoFoldersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hiddenVideoFoldersProvider);
    final paths = hidden.toList()..sort();
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hidden video folders'),
        actions: [
          if (paths.isNotEmpty)
            TextButton(
              onPressed: () =>
                  ref.read(hiddenVideoFoldersProvider.notifier).showAll(),
              child: const Text('Restore all'),
            ),
        ],
      ),
      body: paths.isEmpty
          ? const LibraryMessage(
              icon: Icons.folder_off_outlined,
              title: 'No hidden video folders',
              message:
                  'Use the folder menu on the Video folders screen to hide '
                  'a folder. Its videos stay in the Videos tab.',
            )
          : ListView.builder(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 16,
              ),
              itemCount: paths.length,
              itemBuilder: (context, index) {
                final path = paths[index];
                return ListTile(
                  key: ValueKey('hidden-video-folder-$path'),
                  leading: Icon(
                    Icons.folder_off_outlined,
                    color: accent,
                    size: 28,
                  ),
                  title: Text(
                    _folderName(path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    path,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: 'Restore folder',
                    icon: Icon(Icons.restore, color: accent),
                    onPressed: () =>
                        ref.read(hiddenVideoFoldersProvider.notifier).show(path),
                  ),
                );
              },
            ),
    );
  }
}

String _folderName(String path) {
  final i = path.lastIndexOf('/');
  return i >= 0 && i < path.length - 1 ? path.substring(i + 1) : path;
}
