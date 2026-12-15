import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/library_providers.dart';

/// Playlist dialogs (Lark §17.2 + the row/sheet actions).
///
/// `showCreatePlaylistDialog` is Lark's `dialog_create_playlist` 1:1: title
/// "New playlist", the name field (hint "Playlist name"), Cancel / Create.
/// Create stays disabled while the field is empty — the same enabled-state
/// binding Lark does through its TextWatcher.

/// Create → [onCreated] receives the new id (the add-songs flow can navigate
/// straight into the fresh playlist; the tab list updates by itself).
Future<void> showCreatePlaylistDialog(
  BuildContext context, {
  void Function(int playlistId)? onCreated,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PlaylistNameDialog(
      action: _NameAction.create,
      title: 'New playlist',
      actionLabel: 'Create',
      onCreated: onCreated,
    ),
  );
}

/// Rename — same dialog shape, prefilled with the current name.
Future<void> showRenamePlaylistDialog(
  BuildContext context, {
  required int playlistId,
  required String currentName,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _PlaylistNameDialog(
      action: _NameAction.rename,
      playlistId: playlistId,
      initialName: currentName,
      title: 'Rename playlist',
      actionLabel: 'Save',
    ),
  );
}

/// Delete confirmation — the playlist goes, memberships with it (Lark posts
/// a MediaFavorUpdateEvent; our drift stream does the same job). The
/// mutation is fire-and-forget: the tab stream drops the row itself.
/// [onDeleted] fires after the confirm — the detail screen pops itself.
Future<void> showDeletePlaylistDialog(
  BuildContext context, {
  required int playlistId,
  required String name,
  VoidCallback? onDeleted,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Consumer(
      builder: (context, ref, _) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text(
          '"$name" will be removed from Spotilark. '
          'The songs themselves stay on your device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.errorContainer,
              foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
            ),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              ref.read(playlistControllerProvider).delete(playlistId);
              onDeleted?.call();
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    ),
  );
}

enum _NameAction { create, rename }

class _PlaylistNameDialog extends ConsumerStatefulWidget {
  const _PlaylistNameDialog({
    required this.action,
    required this.title,
    required this.actionLabel,
    this.playlistId,
    this.initialName = '',
    this.onCreated,
  });

  final _NameAction action;
  final String title;
  final String actionLabel;
  final int? playlistId;
  final String initialName;
  final void Function(int playlistId)? onCreated;

  @override
  ConsumerState<_PlaylistNameDialog> createState() =>
      _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends ConsumerState<_PlaylistNameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialName,
  );
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Rebuild on every keystroke: the Create/Save button's enabled state
    // reads _name.text in build, and typing alone doesn't re-run it —
    // without this listener the button stayed dead after the first input.
    _name.addListener(_onNameChanged);
    // When renaming, select all existing text so typing replaces the name.
    if (widget.action == _NameAction.rename && widget.initialName.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _name.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _name.text.length,
          );
        }
      });
    }
  }

  void _onNameChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _name.removeListener(_onNameChanged);
    _name.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy || _name.text.trim().isEmpty) return;
    setState(() => _busy = true);

    final controller = ref.read(playlistControllerProvider);

    switch (widget.action) {
      case _NameAction.create:
        final id = await controller.create(_name.text);
        if (!mounted) return;
        if (id == null) {
          // Empty after trim or failed insert — keep the dialog open with
          // the typed name intact.
          setState(() => _busy = false);
          return;
        }
        Navigator.of(context).pop();
        widget.onCreated?.call(id);
      case _NameAction.rename:
        await controller.rename(widget.playlistId!, _name.text);
        if (!mounted) return;
        Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 60,
        decoration: const InputDecoration(
          hintText: 'Playlist name',
          counterText: '',
        ),
        onSubmitted: (_) => _confirm(),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy || _name.text.trim().isEmpty ? null : _confirm,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
