import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../playback/data/playback_providers.dart';
import '../data/library_providers.dart';
import 'widgets/song_tile.dart';

/// The library. M1 shows a flat list of every song on the device.
///
/// This is the seed of Lark's six-tab layout (PLAN.md §3.7): top chip tabs +
/// pager, no bottom nav. M4 replaces the flat list with
/// Videos · Songs · Playlists · Folders · Artists · Albums.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  @override
  void initState() {
    super.initState();
    // Kick off the first scan after the first frame, so we don't request
    // permission during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(libraryControllerProvider.notifier).rescan();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final status = ref.watch(libraryControllerProvider);
    final tracks = ref.watch(tracksProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Spotilark'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {}, // local search lands in M9
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go('/settings'),
          ),
        ],
      ),
      body: _buildBody(status, tracks, accent),
      floatingActionButton: FloatingActionButton(
        backgroundColor: accent,
        foregroundColor: Colors.black,
        onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
        child: const Icon(Icons.brightness_6),
      ),
    );
  }

  Widget _buildBody(
    LibraryStatus status,
    AsyncValue<List<Track>> tracks,
    Color accent,
  ) {
    // Scanning with nothing loaded yet — full-screen spinner.
    if (status == LibraryStatus.scanning && !tracks.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    // Permission refused — explain and offer a way out.
    if (status == LibraryStatus.permissionDenied) {
      return _Message(
        icon: Icons.folder_off,
        title: 'Access needed',
        message:
            'Spotilark needs permission to read the music on your device. '
            'Nothing is uploaded — the library stays on your phone.',
        buttonLabel: 'Grant access',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
      );
    }

    // Scan errored.
    if (status == LibraryStatus.error) {
      return _Message(
        icon: Icons.error_outline,
        title: 'Scan failed',
        message: 'Something went wrong reading your library.',
        buttonLabel: 'Try again',
        onPressed: () =>
            ref.read(libraryControllerProvider.notifier).rescan(),
      );
    }

    return tracks.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _Message(
        icon: Icons.error_outline,
        title: 'Library error',
        message: '$e',
        buttonLabel: 'Try again',
        onPressed: () => ref.read(libraryControllerProvider.notifier).rescan(),
      ),
      data: (list) {
        if (list.isEmpty) {
          return _Message(
            icon: Icons.music_off,
            title: 'No music found',
            message: 'Add audio files to your device and they\'ll show up here.',
            buttonLabel: 'Rescan',
            onPressed: () =>
                ref.read(libraryControllerProvider.notifier).rescan(),
          );
        }

        // Pull-to-refresh re-scans; the list stays visible throughout.
        //
        // Tapping a song starts playback of the WHOLE list from that row —
        // so the queue is the library order, exactly like Lark.
        final nowPlaying = ref.watch(mediaItemProvider).value;

        return RefreshIndicator(
          onRefresh: () =>
              ref.read(libraryControllerProvider.notifier).rescan(),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            // The shell injects +minibarHeight into bottom padding while a
            // track is loaded (static, so no per-frame rebuilds) — honour it
            // so the last row never hides under the minibar.
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: list.length,
            itemBuilder: (context, index) {
              final track = list[index];
              final isCurrent = nowPlaying != null &&
                  nowPlaying.id ==
                      PlaybackHandler.sourceForTrackId(track.id).toString();

              return SongTile.fromTrack(
                track,
                isPlaying: isCurrent,
                onTap: () => playTracks(ref, list, startIndex: index),
              );
            },
          ),
        );
      },
    );
  }
}

/// Reusable empty / error / permission state.
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.message,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String message;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64, color: accent),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: accent),
              onPressed: onPressed,
              child: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}
