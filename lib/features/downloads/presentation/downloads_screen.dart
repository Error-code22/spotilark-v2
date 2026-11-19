// Downloads — what is saved, what is still arriving, and what failed.
//
// This is the SnapTube half of the app made honest: no format matrix, no
// hidden extractor. One audio file per track, in app data, with a size and a
// delete button. Video downloads are deliberately absent (they need muxing,
// which needs ffmpeg).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../data/download_models.dart';
import '../data/download_playback.dart';
import '../data/download_providers.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? theme.colorScheme.primary;
    final state = ref.watch(downloadManagerProvider);
    final saved = state.tracks.values.toList()
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    final active = state.activeJobs;
    final finished = state.finishedJobs;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
        actions: [
          if (finished.isNotEmpty)
            IconButton(
              tooltip: 'Clear finished',
              icon: const Icon(Icons.clear_all),
              onPressed: ref
                  .read(downloadManagerProvider.notifier)
                  .clearFinished,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ListTile(
            leading: Icon(Icons.offline_pin_outlined, color: accent),
            title: Text(
              saved.isEmpty
                  ? 'Nothing saved yet'
                  : '${saved.length} '
                        '${saved.length == 1 ? 'track' : 'tracks'} · '
                        '${formatBytes(state.totalBytes)}',
            ),
            subtitle: const Text(
              'Saved in this app\'s data folder, not in your music folders. '
              'Deleting a download never removes the song from playlists.',
            ),
          ),
          if (!ref.watch(downloadsSupportedProvider)) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Saving audio for offline needs the YouTube engine, which is '
                'desktop-only in this build. Android plays YouTube through '
                'NewPipe, which has no download API here.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.hintColor,
                  height: 1.4,
                ),
              ),
            ),
          ],
          if (active.isNotEmpty) ...[
            const Divider(),
            const _Section('Downloading'),
            for (final job in active) _ActiveJobTile(job: job),
          ],
          if (finished.isNotEmpty) ...[
            const Divider(),
            const _Section('Finished'),
            for (final job in finished) _FinishedJobTile(job: job),
          ],
          if (saved.isNotEmpty) ...[
            const Divider(),
            const _Section('Available offline'),
            for (final track in saved) _SavedTrackTile(track: track),
          ],
          if (saved.isEmpty && active.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text(
                'Search YouTube, tap the ⋮ on a result and choose '
                '"Download for offline". No ffmpeg is involved — the audio '
                'stream is saved as-is.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                  height: 1.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).hintColor,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _ActiveJobTile extends ConsumerWidget {
  const _ActiveJobTile({required this.job});

  final DownloadJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running = job.stage == DownloadStage.running;
    final percent = (job.progress * 100).clamp(0, 100).toStringAsFixed(0);
    return ListTile(
      leading: const Icon(Icons.downloading),
      title: Text(
        job.request.title.isEmpty ? job.request.videoId : job.request.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: running ? job.progress : null,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
          ),
          const SizedBox(height: 6),
          Text(running ? '$percent%' : 'Waiting in queue'),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Cancel download',
        icon: const Icon(Icons.close),
        onPressed: () => ref
            .read(downloadManagerProvider.notifier)
            .cancel(job.request.videoId),
      ),
    );
  }
}

class _FinishedJobTile extends ConsumerWidget {
  const _FinishedJobTile({required this.job});

  final DownloadJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final failed = job.stage == DownloadStage.failed;
    final cancelled = job.stage == DownloadStage.cancelled;
    final title = job.request.title.isEmpty
        ? job.request.videoId
        : job.request.title;
    return ListTile(
      leading: Icon(
        failed
            ? Icons.error_outline
            : cancelled
            ? Icons.cancel_outlined
            : Icons.check_circle_outline,
        color: failed ? theme.colorScheme.error : theme.hintColor,
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        failed
            ? job.message ?? 'Download failed.'
            : cancelled
            ? 'Cancelled'
            : 'Saved · ${formatBytes(job.bytes ?? 0)}',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      // A failed download is usually an old yt-dlp or a flaky network; making
      // the user find the song again just to retry is needless friction.
      trailing: failed || cancelled
          ? IconButton(
              tooltip: 'Retry download',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref
                  .read(downloadManagerProvider.notifier)
                  .retry(job.request.videoId),
            )
          : null,
    );
  }
}

class _SavedTrackTile extends ConsumerWidget {
  const _SavedTrackTile({required this.track});

  final DownloadedTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final subtitle = [
      if (track.uploader.isNotEmpty) track.uploader,
      formatBytes(track.bytes),
      if (track.extension.isNotEmpty) track.extension.toUpperCase(),
    ].join(' · ');

    return ListTile(
      leading: const Icon(Icons.audiotrack),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      onTap: () async {
        try {
          await playDownloadedTrack(ref, track);
        } catch (_) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text('Could not play the saved file.'),
            ),
          );
        }
      },
      trailing: IconButton(
        tooltip: 'Delete download',
        icon: Icon(Icons.delete_outline, color: theme.hintColor),
        onPressed: () => _confirmDelete(context, ref),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete download?'),
        content: Text(
          '"${track.title}" will play from YouTube again instead of from '
          'this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(downloadManagerProvider.notifier).remove(track.videoId);
  }
}
