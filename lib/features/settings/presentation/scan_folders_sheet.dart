/// Lets the user choose the folders the desktop scanner walks.
///
/// Android needs none of this — MediaStore already knows where the music
/// lives — so this sheet is only offered on desktop. The default music
/// folder is pre-selected; the user can add more (a USB drive, an external
/// disk, a shared folder) and remove any of them.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/data/library_providers.dart';
import '../../library/data/scan_roots.dart';

/// The "Music folders" sheet (Settings → Library → Music folders).
class ScanFoldersSheet extends ConsumerWidget {
  const ScanFoldersSheet({super.key});

  /// Whether this platform scans folders at all.
  static bool get isSupported => !Platform.isAndroid && !Platform.isIOS;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roots = ref.watch(scanRootsProvider);
    final theme = Theme.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Music folders',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Spotilark reads the audio files in these folders and leaves '
              'them exactly where they are. Nothing is copied or uploaded.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            const SizedBox(height: 12),
            if (roots.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No folder yet — add one below.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.hintColor,
                  ),
                ),
              )
            else
              for (final root in roots)
                _RootTile(
                  path: root.path,
                  onRemove: () async {
                    await ref
                        .read(scanRootsProvider.notifier)
                        .remove(root.path);
                    await ref.read(libraryControllerProvider.notifier).rescan();
                  },
                ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _addFolder(context, ref),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Add folder'),
            ),
            if (roots.isNotEmpty) ...[
              const SizedBox(height: 4),
              TextButton(
                onPressed: () async {
                  await ref.read(scanRootsProvider.notifier).resetToDefaults();
                  await ref.read(libraryControllerProvider.notifier).rescan();
                },
                child: const Text('Restore defaults'),
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(libraryControllerProvider.notifier).rescan();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Rescan now'),
            ),
          ],
        ),
      ),
    );
  }

  /// Asks for a folder path and adds it when the folder really exists.
  Future<void> _addFolder(BuildContext context, WidgetRef ref) async {
    final path = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _AddFolderDialog(),
    );

    if (path == null || path.isEmpty) return;
    final added = await ref.read(scanRootsProvider.notifier).add(path);
    if (!added) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'That folder does not exist, or it is already in the list.',
          ),
        ),
      );
      return;
    }
    await ref.read(libraryControllerProvider.notifier).rescan();
  }
}

class _RootTile extends StatelessWidget {
  const _RootTile({required this.path, required this.onRemove});

  final String path;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final exists = Directory(path).existsSync();
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        exists ? Icons.folder : Icons.folder_off_outlined,
        color: exists ? null : theme.hintColor,
      ),
      title: Text(
        path,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyMedium,
      ),
      subtitle: exists
          ? null
          : Text(
              'Folder not found',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
      trailing: IconButton(
        tooltip: 'Remove folder',
        icon: const Icon(Icons.close),
        onPressed: onRemove,
      ),
    );
  }
}

/// Add-folder dialog: owns its [TextEditingController] and disposes it when
/// the dialog unmounts — never after `showDialog` resolves, which crashes on
/// the dialog's exit animation.
class _AddFolderDialog extends StatefulWidget {
  const _AddFolderDialog();

  @override
  State<_AddFolderDialog> createState() => _AddFolderDialogState();
}

class _AddFolderDialogState extends State<_AddFolderDialog> {
  late final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a music folder'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Paste the full path of the folder, for example '
            '${Platform.isWindows ? r'C:\Music' : '/home/you/Music'}.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Folder path',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (value) =>
                Navigator.of(context).pop(value.trim()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
