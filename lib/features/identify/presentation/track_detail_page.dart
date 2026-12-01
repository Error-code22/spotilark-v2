/// Phone-side track detail page (M11).
///
/// Shows track metadata from the PC library and a "Play on PC" button.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../connect/data/connect_providers.dart';
import '../../connect/domain/connect_protocol.dart';
import '../../connect/presentation/remote_library_provider.dart';

/// Track detail page for a track from the remote (PC) library.
class TrackDetailPage extends ConsumerWidget {
  const TrackDetailPage({super.key, required this.trackId});

  final int trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Fetch the track from the remote library provider's cached items.
    // We use a FutureProvider to find the track by ID from the loaded pages.
    final trackAsync = ref.watch(_remoteTrackByIdProvider(trackId));
    final controller = ref.read(connectClientProvider.notifier);
    final state = ref.watch(connectClientProvider);
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(title: const Text('Track')),
      body: trackAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (track) {
          if (track == null) {
            return const Center(child: Text('Track not found'));
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
            children: [
              Center(
                child: Container(
                  width: 132,
                  height: 132,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Icon(Icons.music_note, color: accent, size: 56),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                track.title,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (track.artist.isNotEmpty)
                Text(
                  track.artist,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              const SizedBox(height: 20),
              _InfoRow(
                label: 'Album',
                value: track.album.isEmpty ? '—' : track.album,
              ),
              _InfoRow(
                label: 'Duration',
                value: _formatDurationMs(track.durationMs),
              ),
              _InfoRow(label: 'Format', value: track.mimeType),
              _InfoRow(label: 'Size', value: _formatBytes(track.sizeBytes)),
              const SizedBox(height: 24),
              if (state.canPlayTrackOnHost)
                FilledButton.icon(
                  icon: const Icon(Icons.computer),
                  label: const Text('Play on PC'),
                  onPressed: () {
                    final trackRef = <String, dynamic>{
                      'kind': 'local',
                      'id': track.id,
                    };
                    controller.playTrackOnHost(trackRef: trackRef);
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _formatDurationMs(int ms) {
    if (ms <= 0) return '—';
    final seconds = (ms / 1000).round();
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    return '${minutes}:${remainingSeconds.toString().padLeft(2, '0')}';
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final digits = value >= 10 || unit == 0 ? 0 : 1;
    return '${value.toStringAsFixed(digits)} ${units[unit]}';
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

/// Provider to find a remote track by ID from the loaded library pages.
///
/// This searches through all pages that have been loaded so far. If the track
/// isn't found (e.g., it's on a page not yet loaded), we return null and the
/// UI shows "Track not found".
final _remoteTrackByIdProvider =
    FutureProvider.family<ConnectLibraryItem?, int>((ref, trackId) async {
      final notifier = ref.read(remoteLibraryProvider.notifier);
      final state = ref.read(remoteLibraryProvider);

      // Check already loaded items
      for (final item in state.items) {
        if (item.id == trackId) return item;
      }

      // If we haven't loaded all pages yet, try loading more until we find it
      // or reach the end. We limit to a reasonable number of extra pages.
      const maxExtraPages = 5;
      var pagesLoaded = 0;
      var currentState = state;

      while (currentState.hasMore && pagesLoaded < maxExtraPages) {
        await notifier.loadMore();
        if (!ref.mounted) return null;
        currentState = ref.read(remoteLibraryProvider);
        pagesLoaded++;

        for (final item in currentState.items) {
          if (item.id == trackId) return item;
        }
      }

      return null;
    });
