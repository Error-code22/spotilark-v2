/// Smart playlists — rule-based playlists that auto-populate from the library.
///
/// Tapping a row opens its detail screen with all matching tracks.
/// Tapping "+" opens the editor to create a new one.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../data/library_providers.dart';
import '../data/smart_playlist.dart';

/// List of all smart playlists.
class SmartPlaylistsPage extends ConsumerWidget {
  const SmartPlaylistsPage({super.key});

  static const routeName = 'smartPlaylists';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(smartPlaylistControllerProvider);
    return _PlaylistsList(lists);
  }
}

/// List of smart playlists with add/edit/delete.
class _PlaylistsList extends ConsumerWidget {
  const _PlaylistsList(this.lists);

  final List<SmartPlaylist> lists;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Playlists')),
      body: lists.isEmpty
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.filter_list, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('No smart playlists yet'),
                  Text(
                    'Tap + to create one',
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            )
          : ListView.builder(
              itemCount: lists.length,
              itemBuilder: (context, index) {
                final playlist = lists[index];
                return ListTile(
                  leading: const Icon(Icons.filter_list),
                  title: Text(playlist.name),
                  subtitle: Text(
                    '${playlist.rules.length} '
                    'rule${playlist.rules.length == 1 ? '' : 's'}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SmartPlaylistDetail(playlist: playlist),
                    ),
                  ),
                  onLongPress: () => _openEditor(context, playlist),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(context, null),
        child: const Icon(Icons.add),
      ),
    );
  }

  void _openEditor(BuildContext context, SmartPlaylist? playlist) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SmartPlaylistEditor(playlist: playlist),
      ),
    );
  }
}

/// Edit/create a smart playlist.
class SmartPlaylistEditor extends ConsumerStatefulWidget {
  const SmartPlaylistEditor({super.key, this.playlist});

  final SmartPlaylist? playlist;

  @override
  ConsumerState<SmartPlaylistEditor> createState() =>
      _SmartPlaylistEditorState();
}

class _SmartPlaylistEditorState extends ConsumerState<SmartPlaylistEditor> {
  final _nameController = TextEditingController();
  late List<SmartPlaylistRule> _rules;

  @override
  void initState() {
    super.initState();
    final p = widget.playlist;
    _nameController.text = p?.name ?? '';
    _rules = List<SmartPlaylistRule>.from(p?.rules ?? const []);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.playlist == null ? 'New Playlist' : 'Edit Playlist'),
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: _save,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Rules (all must match)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          Expanded(
            child: _rules.isEmpty
                ? const Center(
                    child: Text(
                      'No rules yet — tap + to add one',
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    itemCount: _rules.length,
                    itemBuilder: (context, index) {
                      final rule = _rules[index];
                      return ListTile(
                        leading: const Icon(Icons.tune),
                        title: Text('${rule.field} ${rule.op}'),
                        subtitle: Text(rule.value),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () {
                            setState(() => _rules.removeAt(index));
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addRuleDialog,
        child: const Icon(Icons.add),
      ),
    );
  }

  void _addRuleDialog() async {
    const fields = [
      'title',
      'artist',
      'album',
      'albumArtist',
      'genre',
      'durationMs',
      'playCount',
      'trackNumber',
      'year',
      'isFavorite',
      'isVideo',
    ];
    const ops = [
      'equals',
      'notEquals',
      'contains',
      'notContains',
      'startsWith',
      'greaterThan',
      'lessThan',
      'greaterThanOrEqual',
      'lessThanOrEqual',
      'isTrue',
      'isFalse',
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _AddRuleDialog(
        fields: fields,
        ops: ops,
        onSave: (rule) {
          setState(() {
            _rules.add(rule);
          });
        },
      ),
    );
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Give the playlist a name first')),
      );
      return;
    }

    final controller = ref.read(smartPlaylistControllerProvider.notifier);
    final rules = List<SmartPlaylistRule>.from(_rules);
    final existing = widget.playlist;
    if (existing == null) {
      await controller.createPlaylist(name, rules);
    } else {
      await controller.updatePlaylist(existing, name, rules);
    }
    if (mounted) Navigator.of(context).pop();
  }
}

/// Detail screen for a smart playlist — shows all matching tracks.
class SmartPlaylistDetail extends ConsumerWidget {
  const SmartPlaylistDetail({super.key, required this.playlist});

  final SmartPlaylist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracksAsync = ref.watch(tracksProvider);
    final current = ref
        .watch(smartPlaylistControllerProvider)
        .firstWhere((p) => p.id == playlist.id, orElse: () => playlist);

    return Scaffold(
      appBar: AppBar(
        title: Text(current.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SmartPlaylistEditor(playlist: current),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context, ref, current),
          ),
        ],
      ),
      body: tracksAsync.when(
        data: (tracks) {
          final matching = evaluateSmartPlaylist(current, tracks);
          return _TracksList(tracks: matching);
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    SmartPlaylist target,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text('"${target.name}" will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(smartPlaylistControllerProvider.notifier).delete(target);
    if (context.mounted) Navigator.of(context).pop();
  }
}

/// Track list inside a smart playlist.
class _TracksList extends StatelessWidget {
  const _TracksList({required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.filter_list, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('No matching tracks'),
            Text(
              'Try adjusting the rules',
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        final seconds = track.durationMs ~/ 1000;
        return ListTile(
          leading: const Icon(Icons.music_note),
          title: Text(track.title),
          subtitle: Text(track.artist),
          trailing: Text(
            '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
          ),
          onTap: () {
            // Playback wiring is a separate step.
          },
        );
      },
    );
  }
}

/// Add-rule dialog for the smart playlist editor. Its [TextEditingController]
/// lives inside this stateful widget and is disposed when the dialog unmounts
/// — never after `showDialog` resolves, which crashes on the exit animation.
class _AddRuleDialog extends StatefulWidget {
  const _AddRuleDialog({
    required this.fields,
    required this.ops,
    required this.onSave,
  });

  final List<String> fields;
  final List<String> ops;
  final void Function(SmartPlaylistRule) onSave;

  @override
  State<_AddRuleDialog> createState() => _AddRuleDialogState();
}

class _AddRuleDialogState extends State<_AddRuleDialog> {
  var field = '';
  var op = '';
  late final _valueController = TextEditingController();

  @override
  void initState() {
    super.initState();
    field = widget.fields.isNotEmpty ? widget.fields.first : '';
    op = widget.ops.isNotEmpty ? widget.ops.first : '';
  }

  @override
  void dispose() {
    _valueController.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _valueController.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop();
    widget.onSave(SmartPlaylistRule(field: field, op: op, value: value));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Rule'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: field.isEmpty ? null : field,
              decoration: const InputDecoration(labelText: 'Field'),
              items: [
                for (final f in widget.fields)
                  DropdownMenuItem(value: f, child: Text(f)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => field = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: op.isEmpty ? null : op,
              decoration: const InputDecoration(labelText: 'Operator'),
              items: [
                for (final o in widget.ops)
                  DropdownMenuItem(value: o, child: Text(o)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => op = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _valueController,
              decoration: const InputDecoration(labelText: 'Value'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}
