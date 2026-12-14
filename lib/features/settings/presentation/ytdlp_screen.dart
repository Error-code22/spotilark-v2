// Tools — the desktop YouTube engine (yt-dlp).
//
// The app never bundles yt-dlp on Android (NewPipe serves that platform) and
// it is not shipped inside the Windows build either: the official binary is a
// ~20 MB self-contained executable that ages within weeks. This screen shows
// which copy the app is actually using and can fetch a fresh one.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../streaming/js_runtime.dart';
import '../../streaming/streaming_providers.dart';
import '../../streaming/yt_dlp_binary.dart';
import '../../streaming/yt_dlp_downloader.dart';

class YtDlpScreen extends ConsumerStatefulWidget {
  const YtDlpScreen({super.key});

  @override
  ConsumerState<YtDlpScreen> createState() => _YtDlpScreenState();
}

class _YtDlpScreenState extends ConsumerState<YtDlpScreen> {
  bool _busy = false;
  bool _probing = false;
  bool _qjsBusy = false;
  String? _version;
  String? _lastProbedPath;
  String? _qjsPath;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? theme.colorScheme.primary;
    final location = ref.watch(ytDlpBinaryProvider);

    // Probe only when the resolved path changes (startup, download, override).
    if (location?.path != _lastProbedPath) {
      _lastProbedPath = location?.path;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _probe(location);
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('YouTube engine'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _StatusCard(
            location: location,
            version: _version,
            probing: _probing,
            accent: accent,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Text(
              Platform.isWindows || Platform.isLinux || Platform.isMacOS
                  ? 'yt-dlp reads YouTube metadata and stream URLs on this PC. '
                      'Nothing is converted and no ffmpeg is needed for audio. '
                      'YouTube changes its player every few weeks, so an old '
                      'copy starts failing with "unable to extract" — updating '
                      'here fetches a fresh binary from GitHub, no reinstall '
                      'needed.'
                  : 'This build uses NewPipe on-device for YouTube audio. '
                      'No yt-dlp, no QuickJS, and no ffmpeg are involved on '
                      'your phone — everything runs locally.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
                height: 1.4,
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _download,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined),
                  label: Text(
                    location == null ? 'Download yt-dlp' : 'Update yt-dlp',
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => ref.read(ytDlpBinaryProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Check again'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _busy ? null : _pickBinary,
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('Use a file I already have'),
                ),
                if (location?.source == YtDlpSource.override)
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => ref
                              .read(ytDlpBinaryProvider.notifier)
                              .setOverride(null),
                    icon: const Icon(Icons.clear),
                    label: const Text('Forget the chosen file'),
                  ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            leading: Icon(
              _qjsPath != null
                  ? Icons.check_circle_outline
                  : Icons.error_outline,
              color: _qjsPath != null ? accent : theme.colorScheme.error,
            ),
            title: const Text('JavaScript runtime'),
            subtitle: Text(
              _qjsPath != null
                  ? 'QuickJS is installed.\n$_qjsPath'
                  : 'YouTube needs this to extract audio. Install QuickJS '
                        '(~1.9 MB) to fix "No supported JavaScript runtime".',
            ),
            isThreeLine: true,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: FilledButton.icon(
              onPressed: _qjsBusy ? null : _downloadQjs,
              icon: _qjsBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
              label: Text(
                _qjsPath == null
                    ? 'Download JavaScript runtime'
                    : 'Reinstall JavaScript runtime',
              ),
            ),
          ),
          const Divider(),
          ListTile(
            leading: Icon(
              Icons.video_library,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
            title: const Text('ffmpeg (optional)'),
            subtitle: Text(
              'Needed only for 1080p+ video downloads and embedded cover art. '
                  'Spotilark detects ffmpeg on your PATH or in its tools folder '
                  'automatically — audio and 720p video work without it.\n'
                  'Download ffmpeg yourself (ffmpeg.org) and add ffmpeg.exe to '
                  'PATH, or place it in Spotilark\'s tools folder. Windows may '
                  'show a SmartScreen warning because ffmpeg is not '
                  'code-signed — that is expected and safe to run.',
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            isThreeLine: true,
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Power users: SPOTILARK_YTDLP overrides everything, and a '
              'yt-dlp on PATH is used when nothing else is found.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _probe(YtDlpLocation? location) async {
    await _refreshQjs(location);
    if (location == null) {
      setState(() {
        _version = null;
        _probing = false;
      });
      return;
    }
    setState(() => _probing = true);
    final version = await probeYtDlpVersion(location.path);
    if (!mounted) return;
    setState(() {
      _version = version;
      _probing = false;
    });
  }

  Future<void> _download() async {
    setState(() => _busy = true);
    final client = http.Client();
    try {
      final appData = await getApplicationSupportDirectory();
      final target = Directory(
        p.join(appData.path, YtDlpBinaryLocator.toolsFolderName),
      );
      final download = await YtDlpDownloader(
        client: client,
      ).downloadTo(target.path);
      final controller = ref.read(ytDlpBinaryProvider.notifier);
      await controller.setOverride(null);
      await controller.refresh();
      if (!mounted) return;
      // Say what actually landed, not just "done": the version is the thing
      // that tells a user whether YouTube breakage is fixed.
      final version = await probeYtDlpVersion(download.path);
      if (!mounted) return;
      _showMessage(
        version == null
            ? 'Downloaded ${p.basename(download.path)}.'
            : 'Updated to yt-dlp $version.',
      );
    } on YtDlpDownloadException catch (error) {
      if (mounted) _showMessage(error.message);
    } catch (error) {
      if (mounted) _showMessage('Could not update yt-dlp: $error');
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBinary() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => _YtDlpPathDialog(
        initial: ref.read(ytDlpBinaryProvider)?.path ?? '',
      ),
    );
    if (chosen == null || chosen.isEmpty) return;
    await ref.read(ytDlpBinaryProvider.notifier).setOverride(chosen);
    if (!mounted) return;
    final found = ref.read(ytDlpBinaryProvider);
    _showMessage(
      found == null
          ? 'No executable at that path.'
          : 'Using ${p.basename(found.path)}.',
    );
  }

  Future<void> _refreshQjs(YtDlpLocation? location) async {
    try {
      final appData = await getApplicationSupportDirectory();
      final runtime = JsRuntime(toolsDirectory: p.join(appData.path, 'tools'));
      final path = runtime.quickJsPath(ytDlpBinary: location?.path);
      if (!mounted) return;
      setState(() => _qjsPath = path);
    } catch (_) {
      if (!mounted) return;
      setState(() => _qjsPath = null);
    }
  }

  Future<void> _downloadQjs() async {
    setState(() => _qjsBusy = true);
    final client = http.Client();
    try {
      final appData = await getApplicationSupportDirectory();
      final args = await ensureJsRuntime(
        toolsDirectory: p.join(appData.path, 'tools'),
        ytDlpBinary: ref.read(ytDlpBinaryProvider)?.path,
        client: client,
      );
      if (!mounted) return;
      await _refreshQjs(ref.read(ytDlpBinaryProvider));
      if (!mounted) return;
      _showMessage(
        args.isEmpty
            ? 'Could not install the JavaScript runtime. Check your '
                  'connection and try again.'
            : 'JavaScript runtime installed.',
      );
    } finally {
      client.close();
      if (mounted) setState(() => _qjsBusy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.location,
    required this.version,
    required this.probing,
    required this.accent,
  });

  final YtDlpLocation? location;
  final String? version;
  final bool probing;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final found = location != null;
    return ListTile(
      leading: Icon(
        found ? Icons.check_circle_outline : Icons.error_outline,
        color: found ? accent : theme.colorScheme.error,
      ),
      title: Text(
        found ? p.basename(location!.path) : 'yt-dlp not installed',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (found) ...[
            Text(location!.source.label),
            const SizedBox(height: 2),
            Text(
              location!.path,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              probing
                  ? 'Checking version…'
                  : version == null
                  ? 'Version unknown'
                  : 'Version $version',
              style: theme.textTheme.bodySmall,
            ),
          ] else
            const Text(
              'Search and YouTube playback are unavailable until it is found.',
            ),
        ],
      ),
      isThreeLine: true,
    );
  }
}

/// yt-dlp path dialog: owns its [TextEditingController] and disposes it when
/// the dialog unmounts — never after `showDialog` resolves.
class _YtDlpPathDialog extends StatefulWidget {
  const _YtDlpPathDialog({required this.initial});

  final String initial;

  @override
  State<_YtDlpPathDialog> createState() => _YtDlpPathDialogState();
}

class _YtDlpPathDialogState extends State<_YtDlpPathDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('yt-dlp path'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: r'C:\tools\yt-dlp.exe'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Use'),
        ),
      ],
    );
  }
}
