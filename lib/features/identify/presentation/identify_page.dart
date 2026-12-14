/// Phone-side Identify page: record a clip, send to the paired PC, show the match.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/db/database_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../connect/data/connect_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/stream_models.dart';
import '../../streaming/stream_resolver.dart';
import '../../streaming/streaming_providers.dart';
import '../../streaming/online_playback.dart';
import '../../streaming/online_search.dart';
import '../data/identify_flow.dart';
import '../data/identify_providers.dart';
import '../data/recognition_history.dart';
import '../domain/recognizer.dart';

/// Identify page — one-shot music recognition from the phone mic via the PC.
class IdentifyPage extends ConsumerWidget {
  const IdentifyPage({super.key});

  static const routeName = 'identify';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(identifyFlowProvider);

    // Reload history when a recognition completes.
    ref.listen<IdentifyState>(identifyFlowProvider, (prev, next) {
      if (prev?.status != IdentifyStatus.done &&
          next.status == IdentifyStatus.done) {
        ref.invalidate(_recentRecognitionsProvider);
      }
    });

    return Scaffold(
      appBar: AppBar(title: const Text('Identify')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildStateBody(context, ref, flow),
                    const SizedBox(height: 24),
                    _RecentRecognitions(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStateBody(
    BuildContext context,
    WidgetRef ref,
    IdentifyState flow,
  ) {
    switch (flow.status) {
      case IdentifyStatus.idle:
        return _IdleView(
          onStart: () => ref.read(identifyFlowProvider.notifier).start(),
        );
      case IdentifyStatus.recording:
        return _RecordingView(
          elapsed: flow.elapsed,
          onCancel: () => ref.read(identifyFlowProvider.notifier).cancel(),
        );
      case IdentifyStatus.sending:
        return _SendingView(
          onCancel: () => ref.read(identifyFlowProvider.notifier).cancel(),
        );
      case IdentifyStatus.done:
        return _DoneView(
          result: flow.result!,
          onListenAgain: () => ref.read(identifyFlowProvider.notifier).start(),
        );
      case IdentifyStatus.error:
        return _ErrorView(
          error: flow.error ?? 'Identify isn\'t available right now.',
          onTryAgain: () => ref.read(identifyFlowProvider.notifier).start(),
        );
    }
  }
}

/// Idle state: explanation + start button.
class _IdleView extends StatelessWidget {
  const _IdleView({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 32),
        Icon(
          Icons.graphic_eq,
          size: 64,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Hold your phone near the music',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'We\'ll record up to 10 seconds and ask your PC to identify it.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 32),
        FilledButton.icon(
          icon: const Icon(Icons.mic),
          label: const Text('Start listening'),
          onPressed: onStart,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            minimumSize: const Size(double.infinity, 56),
          ),
        ),
      ],
    );
  }
}

/// Recording state: elapsed time, progress bar, cancel button.
class _RecordingView extends StatelessWidget {
  const _RecordingView({required this.elapsed, required this.onCancel});

  final Duration elapsed;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    const maxSeconds = 10;
    final progress = (elapsed.inSeconds / maxSeconds).clamp(0.0, 1.0);
    final elapsedSeconds = elapsed.inSeconds;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 32),
        Icon(Icons.mic, size: 64, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 16),
        Text('Listening…', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          '$elapsedSeconds s / $maxSeconds s',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: progress, minHeight: 8),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.close),
          label: const Text('Cancel'),
          onPressed: onCancel,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            minimumSize: const Size(double.infinity, 56),
          ),
        ),
      ],
    );
  }
}

/// Sending state: spinner + message + cancel.
class _SendingView extends StatelessWidget {
  const _SendingView({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 48),
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text('Asking your PC…', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.close),
          label: const Text('Cancel'),
          onPressed: onCancel,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            minimumSize: const Size(double.infinity, 56),
          ),
        ),
      ],
    );
  }
}

/// Done state: result card + actions + listen again.
class _DoneView extends StatelessWidget {
  const _DoneView({required this.result, required this.onListenAgain});

  final RecognitionSuccess result;
  final VoidCallback onListenAgain;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultCard(result: result),
        const SizedBox(height: 16),
        _ResultActions(result: result),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.replay),
          label: const Text('Listen again'),
          onPressed: onListenAgain,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ],
    );
  }
}

/// Error state: error text + try again.
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onTryAgain});

  final String error;
  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 32),
        Icon(Icons.error_outline, size: 64, color: colors.error),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.error),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
          onPressed: onTryAgain,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
            minimumSize: const Size(double.infinity, 56),
          ),
        ),
      ],
    );
  }
}

/// Result card with artwork, title, artist, album, score.
class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});

  final RecognitionSuccess result;

  @override
  Widget build(BuildContext context) {
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Artwork
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: result.artworkUrl != null
                        ? Image.network(
                            result.artworkUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _fallbackArtwork(accent),
                          )
                        : _fallbackArtwork(accent),
                  ),
                ),
                const SizedBox(width: 12),
                // Title / artist / album / score
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (result.artist.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          result.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                      if (result.album.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          result.album,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                      if (result.score > 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          '(${(result.score * 100).round()}% match)',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackArtwork(Color accent) {
    return Container(
      color: accent.withValues(alpha: 0.15),
      child: Icon(Icons.music_note, color: accent, size: 28),
    );
  }
}

/// Action buttons for a successful recognition.
class _ResultActions extends ConsumerWidget {
  const _ResultActions({required this.result});

  final RecognitionSuccess result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = this.result;
    final controller = ref.read(connectClientProvider.notifier);
    final state = ref.watch(connectClientProvider);

    // Show any error from the PC (e.g., "YouTube blocked this video").
    if (state.error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.error!),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
          ref.read(connectClientProvider.notifier).clearError();
        }
      });
    }

    final actions = <Widget>[];

    // Find on YouTube — always available.
    actions.add(
      OutlinedButton.icon(
        icon: const Icon(Icons.video_library_outlined),
        label: const Text('Find on YouTube'),
        onPressed: () {
          final query = '${result.artist} ${result.title}'.trim();
          if (query.isNotEmpty) {
            context.pushNamed('search', queryParameters: {'q': query});
          }
        },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
        ),
      ),
    );

    actions.add(const SizedBox(height: 8));

    // Play on phone — always offered. Shazam returns a YouTube id for most
    // songs, but not all; the old gate hid this button completely when the
    // id was missing. Now we fall back to searching YouTube for
    // "artist title" and play the first real result.
    actions.add(
      FilledButton.icon(
        icon: const Icon(Icons.phone_android),
        label: const Text('Play on phone'),
        onPressed: () async {
          try {
            final videoId = result.youtubeVideoId;
            if (videoId != null && videoId.isNotEmpty) {
              await playOnlineVideo(ref, videoId);
            } else {
              final query = '${result.artist} ${result.title}'.trim();
              if (query.isEmpty) {
                throw const StreamResolutionException(
                  'This match has no title to search for.',
                );
              }
              final results =
                  await ref.read(onlineSearchProvider).search(query);
              final best = results.firstWhere(
                (r) => isYouTubeVideoId(r.videoId),
                orElse: () => OnlineTrack(videoId: '', title: ''),
              );
              if (best.videoId.isEmpty) {
                throw const StreamResolutionException(
                  'No playable YouTube match found.',
                );
              }
              await playOnlineVideo(ref, best.videoId, hint: best);
            }
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Playing on phone.'),
                  backgroundColor: Colors.green,
                ),
              );
            }
          } on StreamResolutionException catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Could not play on phone: ${e.message}'),
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
              );
            }
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Could not play on phone.'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          }
        },
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
        ),
      ),
    );
    actions.add(const SizedBox(height: 8));

    // Play on PC — shown when host supports play-local-track.
    // The host searches YouTube and plays the result that matches this song.
    if (state.canPlayTrackOnHost) {
      actions.add(
        _PlayOnPcButton(
          result: result,
          onSend: (trackRef) async {
            // Fast path: resolve the Shazam video id to a direct audio URL on
            // the phone, then send kind:'url' so the PC plays it immediately.
            // If phone resolution fails, fall back to the kind:'youtube' map
            // so the host runs yt-dlp.
            final query = '${result.artist} ${result.title}'.trim();
            final videoId = result.youtubeVideoId;
            if (videoId != null && videoId.isNotEmpty) {
              try {
                final resolved = await ref
                    .read(streamResolverProvider)
                    .resolveAudio(videoId, quality: AudioQuality.balanced128);
                final audio = resolved.audio;
                if (audio != null && audio.url.isNotEmpty) {
                  final urlTrackRef = <String, dynamic>{
                    'kind': 'url',
                    'id': audio.url,
                    'videoId': videoId,
                    'artist': result.artist,
                    'title': result.title,
                    'query': query,
                    'durationMs': resolved.extraction.duration.inMilliseconds,
                    if (resolved.extraction.thumbnailUrl != null &&
                        resolved.extraction.thumbnailUrl!.isNotEmpty)
                      'artworkUrl': resolved.extraction.thumbnailUrl,
                    if (audio.headers.isNotEmpty) 'headers': audio.headers,
                  };
                  return await controller.playTrackOnHost(trackRef: urlTrackRef);
                }
              } catch (_) {
                // Fall through to the youtube fallback below.
              }
            }
            return controller.playTrackOnHost(trackRef: trackRef);
          },
        ),
      );
      actions.add(const SizedBox(height: 8));
    }

    // Open track — shown when matchedTrackId exists and host supports open-track.
    // Sends openTrack with trackRef: {kind: 'local', id: matchedTrackId}, target: 'host'
    if (result.matchedTrackId != null && state.canOpenTrack) {
      actions.add(
        OutlinedButton.icon(
          icon: const Icon(Icons.open_in_new),
          label: const Text('Open track on PC'),
          onPressed: () async {
            final trackRef = <String, dynamic>{
              'kind': 'local',
              'id': result.matchedTrackId,
            };

            try {
              final sent =
                  await controller.openTrack(trackRef: trackRef, target: 'host');
              if (sent && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Opening track on your PC.'),
                    backgroundColor: Colors.green,
                  ),
                );
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Failed to open track on PC.'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          },
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: actions,
    );
  }
}

/// "Play on PC" with a spinner that survives rebuilds.
class _PlayOnPcButton extends StatefulWidget {
  const _PlayOnPcButton({required this.result, required this.onSend});

  final RecognitionSuccess result;
  final Future<bool> Function(Map<String, dynamic> trackRef) onSend;

  @override
  State<_PlayOnPcButton> createState() => _PlayOnPcButtonState();
}

class _PlayOnPcButtonState extends State<_PlayOnPcButton> {
  bool _sending = false;

  Future<void> _send() async {
    if (_sending) return;
    final result = widget.result;
    final query = '${result.artist} ${result.title}'.trim();
    if (query.isEmpty) return;

    setState(() => _sending = true);
    try {
      // Build the trackRef the host understands. The parent wraps onSend to
      // try the fast direct-URL path first before falling back to youtube.
      final videoId = result.youtubeVideoId;
      final trackRef = <String, dynamic>{
        if (videoId != null && videoId.isNotEmpty) ...{
          'kind': 'youtube',
          'id': videoId,
          'artist': result.artist,
          'title': result.title,
          'query': query,
        } else ...{
          'kind': 'youtube-search',
          'query': query,
          'artist': result.artist,
          'title': result.title,
        },
      };
      final sent = await widget.onSend(trackRef);
      if (sent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sent to your PC.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      icon: const Icon(Icons.computer),
      label: _sending
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Play on PC'),
      onPressed: _sending ? null : _send,
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 48),
      ),
    );
  }
}

/// Recently heard recognitions list with clear button.
class _RecentRecognitions extends ConsumerWidget {
  const _RecentRecognitions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recognitionsAsync = ref.watch(_recentRecognitionsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Recently heard',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            TextButton(
              onPressed: () => _confirmClear(context, ref),
              child: const Text('Clear'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        recognitionsAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (_, _) => const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Could not load history'),
          ),
          data: (recognitions) {
            if (recognitions.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: Text('No recognitions yet')),
              );
            }
            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: recognitions.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final rec = recognitions[index];
                return _RecognitionTile(record: rec);
              },
            );
          },
        ),
      ],
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('This will delete all saved recognitions.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(databaseProvider).clearRecognitions();
      ref.invalidate(_recentRecognitionsProvider);
    }
  }
}

/// Single recognition row in the history list.
class _RecognitionTile extends StatelessWidget {
  const _RecognitionTile({required this.record});

  final RecognitionRecord record;

  @override
  Widget build(BuildContext context) {
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final dateStr = _formatDate(record.createdAtMs);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 48,
          height: 48,
          child: record.artworkUrl != null
              ? Image.network(
                  record.artworkUrl!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _fallbackIcon(accent),
                )
              : _fallbackIcon(accent),
        ),
      ),
      title: Text(
        record.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
      subtitle: record.artist.isNotEmpty
          ? Text(record.artist, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Text(dateStr),
      trailing: Text(
        dateStr,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: () => _showDetailDialog(context),
    );
  }

  Widget _fallbackIcon(Color accent) {
    return Container(
      color: accent.withValues(alpha: 0.15),
      child: Icon(Icons.music_note, color: accent, size: 22),
    );
  }

  String _formatDate(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  void _showDetailDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(record.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (record.artist.isNotEmpty) _detailRow('Artist', record.artist),
            if (record.album.isNotEmpty) _detailRow('Album', record.album),
            _detailRow('Match', '${(record.score * 100).round()}%'),
            _detailRow(
              'Device',
              record.deviceLabel.isEmpty ? 'Phone' : record.deviceLabel,
            ),
            _detailRow(
              'Clip',
              '${(record.clipMs / 1000).toStringAsFixed(1)} s',
            ),
            _detailRow('When', _formatDate(record.createdAtMs)),
            if (record.matchedTrackId != null)
              _detailRow('In library', 'Track #${record.matchedTrackId}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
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

/// Provider for the recent recognitions list (newest 20).
final _recentRecognitionsProvider = FutureProvider<List<RecognitionRecord>>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  return db.listRecognitions(limit: 20);
});
