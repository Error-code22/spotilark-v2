/// Debug-only M1 probe: paste a YouTube id/URL and inspect what the
/// on-device extractor returns. It intentionally resolves only; playback
/// wiring is M2.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../stream_models.dart';
import '../streaming_providers.dart';

class StreamTestScreen extends ConsumerStatefulWidget {
  const StreamTestScreen({super.key});

  @override
  ConsumerState<StreamTestScreen> createState() => _StreamTestScreenState();
}

class _StreamTestScreenState extends ConsumerState<StreamTestScreen> {
  final _controller = TextEditingController(text: 'dQw4w9WgXcQ');

  AudioQuality _audioQuality = AudioQuality.balanced128;
  VideoQuality _videoQuality = VideoQuality.p720;
  bool _busy = false;
  ResolvedMedia? _result;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _resolve({required bool video}) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });

    try {
      final resolver = ref.read(streamResolverProvider);
      final media = video
          ? await resolver.resolveVideo(
              _controller.text,
              quality: _videoQuality,
              audioQuality: _audioQuality,
            )
          : await resolver.resolveAudio(
              _controller.text,
              quality: _audioQuality,
            );
      if (!mounted) return;
      setState(() => _result = media);
    } on StreamResolutionException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Stream resolver')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        children: [
          Text(
            'DEBUG BUILD ONLY',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Resolves a YouTube stream locally. Android uses NewPipe through '
            'yt_extractor; desktop uses yt-dlp. Nothing is uploaded.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _controller,
            decoration: const InputDecoration(
              labelText: 'YouTube video ID or URL',
              hintText: 'dQw4w9WgXcQ',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.link),
            ),
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _resolve(video: false),
          ),
          const SizedBox(height: 22),
          Text(
            'Audio quality',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final quality in AudioQuality.values)
                ChoiceChip(
                  label: Text('${quality.kbps} kbps · ${quality.label}'),
                  selected: _audioQuality == quality,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _audioQuality = quality),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Video quality',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final quality in VideoQuality.values)
                ChoiceChip(
                  label: Text(quality.label),
                  selected: _videoQuality == quality,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _videoQuality = quality),
                ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : () => _resolve(video: false),
            icon: const Icon(Icons.music_note),
            label: const Text('Resolve audio'),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : () => _resolve(video: true),
            icon: const Icon(Icons.movie_outlined),
            label: const Text('Resolve video'),
          ),
          if (_busy) ...[
            const SizedBox(height: 20),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(
              'Extracting… first call can take a few seconds.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 20),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 20),
            _ResultCard(result: _result!),
          ],
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});

  final ResolvedMedia result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = result.extraction;
    final localizations = MaterialLocalizations.of(context);
    final expiry =
        '${localizations.formatShortDate(result.expiresAt)} '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(result.expiresAt))}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              info.title.isEmpty ? info.videoId : info.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (info.uploader.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                info.uploader,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              '${_duration(info.duration)} · id ${info.videoId}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
            const Divider(height: 24),
            _StreamBlock(
              label: 'Audio',
              stream: result.audio,
              details: result.audio == null
                  ? 'none — the video URL already carries sound'
                  : '${result.audio!.bitrateKbps} kbps · '
                        '${result.audio!.mimeType ?? 'unknown mime'} · '
                        '${result.audio!.codec ?? 'unknown codec'}',
              wasCapped: result.audioWasCapped,
            ),
            if (result.video != null) ...[
              const SizedBox(height: 16),
              _StreamBlock(
                label: 'Video',
                stream: result.video,
                details:
                    '${result.video!.height}p · '
                    '${result.video!.mimeType ?? 'unknown mime'} · '
                    '${result.video!.codec ?? 'unknown codec'} · '
                    '${result.video!.isMuxed ? 'muxed' : 'video-only'}',
                wasCapped: result.videoWasCapped,
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'URL valid until $expiry',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _duration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (duration.inHours > 0) {
      return '${duration.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }
}

class _StreamBlock extends StatelessWidget {
  const _StreamBlock({
    required this.label,
    required this.stream,
    required this.details,
    required this.wasCapped,
  });

  final String label;
  final MediaStream? stream;
  final String details;
  final bool wasCapped;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label · $details',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (wasCapped) ...[
          const SizedBox(height: 2),
          Text(
            'Above the selected data-saver target.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (stream != null) ...[
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SelectableText(
                  stream!.url,
                  maxLines: 2,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy $label URL',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy, size: 18),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: stream!.url));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('$label URL copied')));
                },
              ),
            ],
          ),
        ],
      ],
    );
  }
}
