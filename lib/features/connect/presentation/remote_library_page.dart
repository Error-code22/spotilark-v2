import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import '../../library/presentation/widgets/library_states.dart';
import '../../playback/data/playback_providers.dart';
import '../data/connect_providers.dart';
import '../domain/connect_protocol.dart';
import 'remote_library_provider.dart';
import 'remote_playback.dart';

/// Screen for browsing a paired host's library (client-side).
class RemoteLibraryPage extends ConsumerStatefulWidget {
  const RemoteLibraryPage({super.key});

  static const routeName = 'settings-connect-remote-library';

  @override
  ConsumerState<RemoteLibraryPage> createState() => _RemoteLibraryPageState();
}

class _RemoteLibraryPageState extends ConsumerState<RemoteLibraryPage> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Load first page after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(remoteLibraryProvider.notifier).loadFirst();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (currentScroll >= maxScroll - 200) {
      ref.read(remoteLibraryProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(remoteLibraryProvider);
    final notifier = ref.read(remoteLibraryProvider.notifier);
    final clientState = ref.watch(connectClientProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final canBrowse = ref.watch(
      connectClientProvider.select((s) => s.canBrowseRemoteLibrary),
    );

    // Host name for UI strings (falls back to neutral labels).
    final hostName = clientState.hostName ?? 'this device';
    final hostLabel = clientState.pairing?.hostName ?? hostName;

    // If capability is lost while on this screen, show a friendly message.
    if (!canBrowse) {
      return Scaffold(
        appBar: AppBar(title: Text('On $hostLabel')),
        body: LibraryMessage(
          icon: Icons.computer_outlined,
          title: 'Cannot browse',
          message: 'Update Spotilark on $hostLabel to browse its library.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('On $hostLabel'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search library…',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          notifier.setQuery('');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 0,
                ),
              ),
              onChanged: notifier.setQuery,
            ),
          ),
        ),
      ),
      body: _buildBody(context, state, notifier, accent),
    );
  }

  Widget _buildBody(
    BuildContext context,
    RemoteLibraryState state,
    RemoteLibraryNotifier notifier,
    Color accent,
  ) {
    // Error state
    if (state.error != null && !state.loading && state.items.isEmpty) {
      return _ErrorView(message: state.error!, onRetry: notifier.retry);
    }

    // Empty state (loaded but no items)
    if (!state.loading && state.items.isEmpty) {
      return LibraryMessage(
        icon: Icons.music_off,
        title: 'No tracks',
        message: 'Library is empty.',
      );
    }

    // Content with items
    return RefreshIndicator(
      onRefresh: notifier.loadFirst,
      child: ListView.builder(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 100),
        itemCount: state.items.isEmpty ? 0 : state.items.length + 1,
        itemBuilder: (context, index) {
          if (index >= state.items.length) {
            // Footer for loading more / end of list
            return _buildFooter(context, state, accent);
          }
          final item = state.items[index];
          return _LibraryItemTile(
            item: item,
            accent: accent,
            onTap: () => _onItemTap(index),
          );
        },
      ),
    );
  }

  Widget _buildFooter(
    BuildContext context,
    RemoteLibraryState state,
    Color accent,
  ) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Text('Loading more…'),
            ],
          ),
        ),
      );
    }
    if (!state.hasMore) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Text(
            'End of list',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Future<void> _onItemTap(int index) async {
    final clientState = ref.read(connectClientProvider);
    final clientController = ref.read(connectClientProvider.notifier);
    final libraryState = ref.read(remoteLibraryProvider);

    // Not connected — show connection lost message
    if (!clientState.isConnected) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lost the connection.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Attempt remote playback
    try {
      final handler = ref.read(audioHandlerProvider);
      final success = await startRemotePlayback(
        clientController: clientController,
        clientState: clientState,
        rows: libraryState.items,
        startIndex: index,
        audioHandler: handler,
      );

      if (!mounted) return;
      if (!success) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The host refused the request. Reconnect.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The host refused the request. Reconnect.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}

/// Individual library item row with host badge and long-press menu.
class _LibraryItemTile extends ConsumerWidget {
  const _LibraryItemTile({
    required this.item,
    required this.accent,
    required this.onTap,
  });

  final ConnectLibraryItem item;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clientState = ref.watch(connectClientProvider);
    final artUrl = clientState.artworkUrlFor(item.id);
    final hostLabel = clientState.pairing?.hostName ??
        clientState.hostName ??
        'device';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      onTap: onTap,
      onLongPress: () => _showContextMenu(context, ref),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (artUrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  artUrl,
                  fit: BoxFit.cover,
                  width: 48,
                  height: 48,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return Center(child: Icon(Icons.music_note, color: accent, size: 24));
                  },
                  errorBuilder: (context, error, stackTrace) {
                    return Center(child: Icon(Icons.music_note, color: accent, size: 24));
                  },
                ),
              )
            else
              Center(child: Icon(Icons.music_note, color: accent, size: 24)),
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  hostLabel.length > 10
                      ? '${hostLabel.substring(0, 10)}…'
                      : hostLabel,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontSize: 8,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      title: Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      subtitle: Text(
        item.artist.isEmpty ? 'Unknown artist' : item.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: Text(
        formatDurationMs(item.durationMs),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }

  void _showContextMenu(BuildContext context, WidgetRef ref) {
    final controller = ref.read(connectClientProvider.notifier);
    final state = ref.read(connectClientProvider);

    // Only show "Open track" on host library rows (hide "Play on host" since already on host)
    if (!state.canOpenTrack) return;

    final hostLabel = state.pairing?.hostName ??
        state.hostName ??
        'device';

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text('Open track on $hostLabel'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                final trackRef = <String, dynamic>{
                  'kind': 'local',
                  'id': item.id,
                };
                controller.openTrack(trackRef: trackRef, target: 'host');
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Error view with retry button.
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: colors.error),
            const SizedBox(height: 16),
            Text(
              'Couldn\'t load',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              onPressed: () => onRetry(),
            ),
          ],
        ),
      ),
    );
  }
}
