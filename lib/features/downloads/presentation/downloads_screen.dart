// Downloads — what is saved, what is still arriving, and what failed.
//
// This is the SnapTube half of the app made honest: no format matrix, no
// hidden extractor. One file per track, in app data, with a size and a delete
// button. Desktop can save audio or a combined video (with a cover sidecar);
// mobile stays audio-only.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../video/presentation/video_player_screen.dart';
import '../data/download_models.dart';
import '../data/download_playback.dart';
import '../data/download_providers.dart';
import 'download_opt_in_dialog.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? theme.colorScheme.primary;
    final isMobile = Platform.isAndroid;

    // The platform's real manager — never the desktop yt-dlp engine on Android.
    final state = ref.watch(activeDownloadStateProvider);
    final manager = ref.read(activeDownloadManagerProvider);

    final saved = state.tracks.values.toList()
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    final active = state.activeJobs;
    final finished = state.finishedJobs;

    // Reloads the on-disk index. Pull-to-refresh is awkward with a mouse on
    // desktop, so the same action also lives in the app bar.
    Future<void> refresh() => manager.reload();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: refresh,
          ),
          if (finished.isNotEmpty)
            IconButton(
              tooltip: 'Clear finished',
              icon: const Icon(Icons.clear_all),
              onPressed: manager.clearFinished,
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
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
                'Saving audio for offline is not supported on this platform.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.hintColor,
                  height: 1.4,
                ),
              ),
            ),
          ],
          // Mobile opt-in gate.
          if (isMobile) ...[
            const Divider(),
            _MobileOptInGate(manager: manager),
          ],
          if (active.isNotEmpty) ...[
            const Divider(),
            const _Section('Downloading'),
            for (final job in active) _ActiveJobTile(job: job, manager: manager),
          ],
          if (finished.isNotEmpty) ...[
            const Divider(),
            const _Section('Finished'),
            for (final job in finished) _FinishedJobTile(job: job, manager: manager),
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
                isMobile
                    ? 'Search YouTube, tap the ⋮ on a result and choose '
                          '"Download for offline". The audio stream is saved '
                          'as-is, cover included.'
                    : 'Search YouTube, tap the ⋮ on a result and choose '
                          '"Download audio" or "Download video". The cover is '
                          'saved next to the file; videos above 720p need '
                          'ffmpeg on PATH.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.hintColor,
                  height: 1.5,
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }
}

/// Shows the one-time opt-in dialog for mobile YouTube downloads.
class _MobileOptInGate extends StatefulWidget {
  const _MobileOptInGate({required this.manager});

  final ActiveDownloadManager manager;

  @override
  State<_MobileOptInGate> createState() => _MobileOptInGateState();
}

class _MobileOptInGateState extends State<_MobileOptInGate> {
  bool? _optedIn;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await widget.manager.hasOptIn;
    if (!mounted) return;
    setState(() => _optedIn = value);
  }

  Future<void> _enable() async {
    final confirmed = await showYouTubeDownloadOptInDialog(context);
    if (!confirmed) return;
    await widget.manager.setOptIn(true);
    if (!mounted) return;
    setState(() => _optedIn = true);
  }

  @override
  Widget build(BuildContext context) {
    final optedIn = _optedIn;
    if (optedIn == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (optedIn) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: FilledButton.tonalIcon(
        icon: const Icon(Icons.cloud_download_outlined),
        label: const Text('Enable YouTube audio downloads'),
        onPressed: _enable,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
        ),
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
  const _ActiveJobTile({required this.job, required this.manager});

  final DownloadJob job;
  final ActiveDownloadManager manager;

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
        onPressed: () => manager.cancel(job.request.videoId),
      ),
    );
  }
}

class _FinishedJobTile extends ConsumerWidget {
  const _FinishedJobTile({required this.job, required this.manager});

  final DownloadJob job;
  final ActiveDownloadManager manager;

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
              onPressed: () => manager.retry(job.request.videoId),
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
    final artwork = track.artworkPath;
    final cover = artwork != null && artwork.isNotEmpty
        ? Uri.file(artwork).toString()
        : track.thumbnailUrl;

    return ListTile(
      leading: AlbumArt(
        albumId: null,
        imageUrl: cover,
        size: 48,
        icon: track.isVideo ? Icons.videocam : Icons.music_note,
        brandedPlaceholder: true,
        borderRadius: BorderRadius.circular(8),
      ),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      onTap: () async {
        if (track.isVideo) {
          context.push(
            '/video',
            extra: VideoArgs(
              videos: const [],
              initialIndex: 0,
              localFilePath: track.path,
              localTitle: track.title,
            ),
          );
          return;
        }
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
    await ref.read(activeDownloadManagerProvider).remove(track.videoId);
  }
}
