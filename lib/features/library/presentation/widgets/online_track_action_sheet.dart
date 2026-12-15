import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/format.dart';
import '../../../connect/data/connect_providers.dart';
import '../../../downloads/data/download_models.dart';
import '../../../downloads/data/download_providers.dart';
import '../../../downloads/presentation/download_opt_in_dialog.dart';
import '../../../streaming/online_search.dart';
import '../../../streaming/stream_models.dart';
import '../../data/library_providers.dart';
import 'playlist_picker.dart';
import '../../../video/presentation/video_player_screen.dart';

/// Per-result menu for YouTube search rows and online playlist members.
///
/// Only actions that work in this build are shown. "Play on PC" appears only
/// while a Connect client is paired and connected to a host.
Future<void> showOnlineTrackActionSheet(
  BuildContext context, {
  required String videoId,
  required String title,
  String uploader = '',
  Duration duration = Duration.zero,
  String? thumbnailUrl,
  required Future<void> Function() onPlay,
  int? playlistId,
  int? playlistEntryId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _OnlineTrackActionSheet(
      hostContext: context,
      sheetContext: sheetContext,
      videoId: videoId,
      title: title,
      uploader: uploader,
      duration: duration,
      thumbnailUrl: thumbnailUrl,
      onPlay: onPlay,
      playlistId: playlistId,
      playlistEntryId: playlistEntryId,
    ),
  );
}

class _OnlineTrackActionSheet extends ConsumerWidget {
  const _OnlineTrackActionSheet({
    required this.hostContext,
    required this.sheetContext,
    required this.videoId,
    required this.title,
    required this.uploader,
    required this.duration,
    required this.thumbnailUrl,
    required this.onPlay,
    required this.playlistId,
    required this.playlistEntryId,
  });

  final BuildContext hostContext;
  final BuildContext sheetContext;
  final String videoId;
  final String title;
  final String uploader;
  final Duration duration;
  final String? thumbnailUrl;
  final Future<void> Function() onPlay;
  final int? playlistId;
  final int? playlistEntryId;

  OnlineTrack get _track => OnlineTrack(
    videoId: videoId,
    title: title,
    uploader: uploader,
    duration: duration,
    thumbnailUrl: thumbnailUrl,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final connect = ref.watch(connectClientProvider);
    final canPlayOnPc = connect.isConnected && connect.canPlayOnHost;
    final downloads = ref.watch(activeDownloadStateProvider);
    final downloaded = downloads.trackFor(videoId);
    final activeJob = downloads.jobFor(videoId);
    final canDownload = ref.watch(downloadsSupportedProvider);
    final canDownloadVideo = ref.watch(videoDownloadsSupportedProvider);
    // Capture the notifier before closing: the sheet's ref dies with the sheet.
    final downloadManager = ref.read(activeDownloadManagerProvider);
    final subtitle = [
      if (uploader.isNotEmpty) uploader,
      if (duration > Duration.zero) formatDuration(duration),
    ].join(' · ');

    void close() => Navigator.of(sheetContext).maybePop();

    Future<void> startDownload(
      DownloadMediaKind kind, [
      DownloadQuality quality = DownloadQuality.best,
    ]) async {
      close();
      try {
        // Mobile builds need one-time consent before the first download; ask
        // here instead of failing with a generic "could not queue" after the
        // sheet has closed.
        if (!await downloadManager.hasOptIn) {
          if (!hostContext.mounted) return;
          final confirmed = await showYouTubeDownloadOptInDialog(hostContext);
          if (!confirmed) return;
          await downloadManager.setOptIn(true);
        }
        await downloadManager.download(
          DownloadRequest(
            videoId: videoId,
            title: title,
            uploader: uploader,
            duration: duration,
            thumbnailUrl: thumbnailUrl,
            kind: kind,
            quality: quality,
          ),
        );
        if (hostContext.mounted) {
          _snack(
            hostContext,
            kind == DownloadMediaKind.video
                ? 'Downloading video'
                : 'Downloading for offline',
          );
        }
      } catch (_) {
        if (hostContext.mounted) {
          _snack(hostContext, 'Could not queue the download.');
        }
      }
    }

    /// Show a quality picker, then start the download with the chosen quality.
    Future<void> pickQualityThenDownload(DownloadMediaKind kind) async {
      close();
      if (!hostContext.mounted) return;
      final quality = await showDialog<DownloadQuality>(
        context: hostContext,
        builder: (dialogContext) => AlertDialog(
          title: Text(kind == DownloadMediaKind.video
              ? 'Video quality'
              : 'Audio quality'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: DownloadQuality.values.map((q) {
              return ListTile(
                title: Text(q.label),
                trailing: q == DownloadQuality.best
                    ? const Icon(Icons.check, size: 18)
                    : null,
                onTap: () => Navigator.of(dialogContext).pop(q),
              );
            }).toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (quality != null && hostContext.mounted) {
        await startDownload(kind, quality);
      }
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: _Thumbnail(url: thumbnailUrl, accent: accent),
              title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: subtitle.isEmpty
                  ? null
                  : Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
            const Divider(height: 1),
            _Action(
              icon: Icons.play_arrow,
              label: 'Play audio',
              onTap: () async {
                close();
                try {
                  await onPlay();
                } on StreamResolutionException catch (error) {
                  if (hostContext.mounted) _snack(hostContext, error.message);
                } catch (_) {
                  if (hostContext.mounted) {
                    _snack(
                      hostContext,
                      'Could not play this video. Check your connection.',
                    );
                  }
                }
              },
            ),
            _Action(
              icon: Icons.playlist_add,
              label: 'Add to playlist',
              onTap: () {
                close();
                showPlaylistPicker(
                  hostContext,
                  add: (id) => ref
                      .read(playlistControllerProvider)
                      .addOnlineTrack(id, _track),
                );
              },
            ),
            // Discovery without a recommendation engine: just search the
            // uploader's name, exactly as a person would.
            if (uploader.isNotEmpty)
              _Action(
                icon: Icons.person_search,
                label: 'More from $uploader',
                onTap: () {
                  close();
                  hostContext.push(
                    '/search?q=${Uri.encodeQueryComponent(uploader)}',
                  );
                },
              ),
            // Offline copy. Desktop offers audio and combined video; mobile
            // stays audio-only (NewPipe yields an audio stream).
            if (activeJob != null)
              _Action(
                icon: Icons.close,
                label: activeJob.stage == DownloadStage.running
                    ? 'Cancel download '
                          '(${(activeJob.progress * 100).round()}%)'
                    : 'Remove from download queue',
                onTap: () {
                  close();
                  downloadManager.cancel(videoId);
                },
              )
            else ...[
              if (canDownload &&
                  downloaded?.kind != DownloadMediaKind.audio)
                _Action(
                  icon: Icons.download_outlined,
                  label: canDownloadVideo
                      ? 'Download audio'
                      : 'Download for offline',
                  onTap: () => pickQualityThenDownload(DownloadMediaKind.audio),
                ),
              if (canDownload && canDownloadVideo)
                if (downloaded?.kind != DownloadMediaKind.video)
                  _Action(
                    icon: Icons.videocam_outlined,
                    label: 'Download video',
                    onTap: () => pickQualityThenDownload(
                        DownloadMediaKind.video),
                  ),
            ],
            if (downloaded != null)
              _Action(
                icon: Icons.delete_outline,
                label: 'Delete download',
                destructive: true,
                onTap: () async {
                  close();
                  await downloadManager.remove(videoId);
                  if (hostContext.mounted) {
                    _snack(hostContext, 'Download deleted');
                  }
                },
              ),
            _Action(
              icon: Icons.link,
              label: 'Copy link',
              onTap: () async {
                close();
                await Clipboard.setData(
                  ClipboardData(
                    text: 'https://www.youtube.com/watch?v=$videoId',
                  ),
                );
                if (hostContext.mounted) _snack(hostContext, 'Link copied');
              },
            ),
            const Divider(height: 1),
            _Action(
              icon: Icons.videocam,
              label: 'Play video',
              onTap: () {
                close();
                hostContext.push(
                  '/video',
                  extra: VideoArgs(
                    videos: const [],
                    initialIndex: 0,
                    onlineVideoId: videoId,
                  ),
                );
              },
            ),
            if (canPlayOnPc)
              _Action(
                icon: Icons.computer,
                label: 'Play on ${connect.hostName ?? 'PC'}',
                onTap: () {
                  final sent = ref
                      .read(connectClientProvider.notifier)
                      .playOnHost(
                        videoId: videoId,
                        title: title,
                        uploader: uploader,
                        duration: duration,
                        thumbnailUrl: thumbnailUrl,
                      );
                  close();
                  if (hostContext.mounted) {
                    _snack(
                      hostContext,
                      sent
                          ? 'Playing on ${connect.hostName ?? 'your PC'}'
                          : 'Could not reach ${connect.hostName ?? 'your PC'}',
                    );
                  }
                },
              ),
            if (playlistId != null && playlistEntryId != null) ...[
              const Divider(height: 1),
              _Action(
                icon: Icons.remove_circle_outline,
                label: 'Remove from playlist',
                destructive: true,
                onTap: () async {
                  close();
                  await ref
                      .read(playlistControllerProvider)
                      .removeEntry(playlistId!, playlistEntryId!);
                  if (hostContext.mounted) {
                    _snack(hostContext, 'Removed from playlist');
                  }
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url, required this.accent});

  final String? url;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 48,
      height: 48,
      color: accent.withValues(alpha: 0.15),
      child: Icon(Icons.music_video_outlined, color: accent, size: 22),
    );
    final source = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: source == null || source.isEmpty
          ? fallback
          : Image.network(
              source,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : fallback,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color)),
      onTap: onTap,
    );
  }
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(behavior: SnackBarBehavior.floating, content: Text(text)),
    );
}
