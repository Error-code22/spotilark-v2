import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../core/db/app_database.dart' show Track;
import '../../../../core/theme/app_theme.dart';
import '../../data/library_providers.dart';
import '../../data/m3u_import.dart';
import '../../data/scan_roots.dart' show scanRootsProvider;

/// Lists `.m3u` / `.m3u8` files found in the user's music folders and imports
/// the one they tap.
///
/// Deliberately no file picker: the folders are already known to the scanner,
/// so the app can show what is there. A playlist copied in from another player
/// (foobar2000, VLC, Winamp) is then two taps away.
Future<void> showM3uImportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _M3uImportSheet(),
  );
}

class _DiscoveredPlaylist {
  const _DiscoveredPlaylist({required this.file, required this.playlist});

  final File file;
  final M3uPlaylist playlist;
}

class _M3uImportSheet extends ConsumerStatefulWidget {
  const _M3uImportSheet();

  @override
  ConsumerState<_M3uImportSheet> createState() => _M3uImportSheetState();
}

class _M3uImportSheetState extends ConsumerState<_M3uImportSheet> {
  bool _loading = true;
  List<_DiscoveredPlaylist> _items = const [];
  String? _importingPath;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  Future<void> _scan() async {
    setState(() => _loading = true);
    final roots = [for (final root in ref.read(scanRootsProvider)) root.path];
    final files = await findPlaylistFiles(roots);

    final found = <_DiscoveredPlaylist>[];
    for (final file in files) {
      try {
        final text = await readPlaylistText(file);
        found.add(
          _DiscoveredPlaylist(
            file: file,
            playlist: parseM3u(
              text,
              fallbackName: p.basenameWithoutExtension(file.path),
            ),
          ),
        );
      } catch (_) {
        // A file that cannot be read is not a playlist; keep scanning.
      }
    }

    if (!mounted) return;
    setState(() {
      _loading = false;
      _items = found;
    });
  }

  Future<void> _import(_DiscoveredPlaylist item) async {
    if (_importingPath != null) return;
    setState(() => _importingPath = item.file.path);

    final tracks = ref.read(tracksProvider).value ?? const <Track>[];
    final result = resolveM3u(
      playlist: item.playlist,
      playlistDirectory: p.dirname(item.file.path),
      tracks: tracks,
    );

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    if (result.entries.isEmpty) {
      setState(() => _importingPath = null);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.total == 0
                ? 'That playlist file lists no tracks.'
                : 'None of those tracks are in your library.',
          ),
        ),
      );
      return;
    }

    final id = await ref
        .read(playlistControllerProvider)
        .importLocalPlaylist(name: result.name, entries: result.entries);
    if (!mounted) return;

    if (id == null) {
      setState(() => _importingPath = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the imported playlist.')),
      );
      return;
    }

    final imported = result.entries.length;
    final missing = result.missing;
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          missing == 0
              ? 'Imported $imported '
                    '${imported == 1 ? 'track' : 'tracks'}'
              : 'Imported $imported of ${result.total} tracks — '
                    '$missing not in your library',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final weak = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: palette?.contentWeak);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Import M3U playlist',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text('Found in your library folders', style: weak),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Scan again',
                    icon: const Icon(Icons.refresh),
                    onPressed: _loading ? null : _scan,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(child: _buildBody(context, weak, accent)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, TextStyle? weak, Color accent) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No playlist files found.',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Copy a .m3u or .m3u8 file into a music folder, then scan again. '
              'For Spotify or YouTube links, use Import playlist in Search.',
              style: weak,
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final item = _items[index];
        final playlist = item.playlist;
        final count = playlist.entries.length;
        final busy = _importingPath == item.file.path;
        return ListTile(
          leading: Icon(Icons.queue_music, color: accent),
          title: Text(
            playlist.name ?? p.basenameWithoutExtension(item.file.path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '$count ${count == 1 ? 'track' : 'tracks'} · '
            '${p.dirname(item.file.path)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: weak,
          ),
          trailing: busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_outlined),
          onTap: _importingPath == null ? () => _import(item) : null,
        );
      },
    );
  }
}
