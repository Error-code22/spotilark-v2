import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../downloads/data/download_providers.dart';
import '../../streaming/js_runtime.dart';
import '../../streaming/streaming_providers.dart';

/// Provider for ffmpeg detection result (desktop only).
final ffmpegDetectedProvider = FutureProvider<bool>((ref) async {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
    return false;
  }
  try {
    final result = await Process.run(
      Platform.isWindows ? 'where' : 'which',
      ['ffmpeg'],
      runInShell: true,
    );
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
});

/// Provider for QuickJS runtime detection (desktop only).
final jsRuntimeProvider = FutureProvider<String?>((ref) async {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
    return null;
  }
  try {
    final appData = await getApplicationSupportDirectory();
    final runtime = JsRuntime(toolsDirectory: p.join(appData.path, 'tools'));
    return runtime.quickJsPath(ytDlpBinary: null);
  } catch (_) {
    return null;
  }
});

/// Audio quality settings — read-only information about current behaviour.
/// No user-adjustable quality toggles exist; streaming and downloads use
/// platform defaults (NewPipe on Android, yt-dlp on desktop) with ffmpeg
/// enabling higher-quality video merges when available.
class AudioQualityScreen extends ConsumerWidget {
  const AudioQualityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ytDlp = ref.watch(ytDlpBinaryProvider);
    final hasFfmpeg = ref.watch(ffmpegDetectedProvider);
    final jsRuntime = ref.watch(jsRuntimeProvider);
    final downloadsSupported = ref.watch(downloadsSupportedProvider);
    final videoDownloadsSupported = ref.watch(videoDownloadsSupportedProvider);
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Audio Quality'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _InfoSection(
            title: 'Streaming',
            children: [
              _InfoTile(
                icon: Icons.music_note_outlined,
                title: 'Audio format',
                subtitle: 'Platform default — AAC/m4a preferred, Opus/webm fallback. '
                    'No bitrate selector: the extractor picks the best available audio-only stream.',
                accent: accent,
              ),
              if (videoDownloadsSupported) ...[
                _InfoTile(
                  icon: Icons.video_library_outlined,
                  title: 'Video quality',
                  subtitle: 'Desktop: up to 1080p+ with ffmpeg (merged streams). '
                      'Without ffmpeg: progressive stream only (max 720p). '
                      'Android: NewPipe provides audio-only; video downloads not offered.',
                  accent: accent,
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          _InfoSection(
            title: 'Downloads',
            children: [
              _InfoTile(
                icon: Icons.download_outlined,
                title: 'Audio downloads',
                subtitle: downloadsSupported
                    ? 'Format: bestaudio[ext=m4a]/bestaudio/best — m4a (AAC) preferred for '
                        'compatibility. Bitrate is whatever the source provides (typically 128–256 kbps).'
                    : 'Unavailable on this platform.',
                accent: accent,
              ),
              if (videoDownloadsSupported) ...[
                _InfoTile(
                  icon: Icons.high_quality_outlined,
                  title: 'Video downloads',
                  subtitle: hasFfmpeg.when(
                    data: (v) => v
                        ? 'ffmpeg detected — bestvideo[ext=mp4]+bestaudio[ext=m4a] merged to MP4. '
                            'Up to 1080p/4K depending on source. Thumbnails embedded.'
                        : 'ffmpeg not found — progressive stream only (best[ext=mp4]/best). '
                            'Max 720p. Thumbnails saved as sidecar images.',
                    loading: () => 'Checking ffmpeg…',
                    error: (_, _) => 'ffmpeg check failed — progressive stream only (max 720p).',
                  ),
                  accent: accent,
                ),
              ],
              _InfoTile(
                icon: Icons.folder_outlined,
                title: 'Storage location',
                subtitle: 'App data directory / Spotilark/downloads. '
                    'Files are never written to the user\'s music folders.',
                accent: accent,
              ),
            ],
          ),
          const SizedBox(height: 16),
          _InfoSection(
            title: 'Platform engines',
            children: [
              _InfoTile(
                icon: Icons.android_outlined,
                title: 'Android',
                subtitle: 'NewPipe extractor (on-device). No yt-dlp, no ffmpeg, no QuickJS. '
                    'Audio-only; video downloads not supported.',
                accent: accent,
              ),
              _InfoTile(
                icon: Icons.desktop_windows_outlined,
                title: 'Desktop (Windows/Linux/macOS)',
                subtitle: ytDlp != null
                    ? 'yt-dlp ${ytDlp.source.label} — ${ytDlp.path}. '
                        'QuickJS: ${jsRuntime.when(data: (p) => p != null ? 'installed' : 'missing', loading: () => 'checking…', error: (_, _) => 'error')}. '
                        'ffmpeg: ${hasFfmpeg.when(data: (v) => v ? 'detected' : 'not found', loading: () => 'checking…', error: (_, _) => 'error')}.'
                    : 'yt-dlp not installed. Open Settings → YouTube engine to download.',
                accent: accent,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A section with a title and a list of info tiles.
class _InfoSection extends StatelessWidget {
  const _InfoSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ],
    );
  }
}

/// An informational tile with an icon, title, and multi-line subtitle.
class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Icon(icon, color: accent, size: 24),
      title: Text(title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: weak, height: 1.4),
        ),
      ),
      dense: true,
      minVerticalPadding: 8,
    );
  }
}