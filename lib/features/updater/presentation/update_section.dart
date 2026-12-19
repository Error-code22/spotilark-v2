// About screen section for checking GitHub Releases and installing an update.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/format.dart';
import '../../settings/data/settings_providers.dart';
import '../data/update_models.dart';
import '../data/update_providers.dart';

class UpdateSection extends ConsumerWidget {
  const UpdateSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final platform = ref.watch(updatePlatformProvider);
    final info = ref.watch(appInfoProvider).value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.system_update_alt, size: 20, color: accent),
            const SizedBox(width: 8),
            Text(
              'App update',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Checks GitHub Releases for a newer Spotilark build.',
          style: theme.textTheme.bodySmall?.copyWith(color: weak),
        ),
        const SizedBox(height: 12),
        _buildBody(
          context: context,
          ref: ref,
          state: state,
          controller: controller,
          platform: platform,
          installedLabel: info?.versionLabel,
          accent: accent,
          weak: weak,
        ),
      ],
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required WidgetRef ref,
    required UpdateState state,
    required UpdateController controller,
    required UpdatePlatform platform,
    required String? installedLabel,
    required Color accent,
    required Color weak,
  }) {
    final theme = Theme.of(context);
    final release = state.release;
    switch (state.phase) {
      case UpdatePhase.idle:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              installedLabel == null
                  ? 'Installed version unavailable'
                  : 'Installed version $installedLabel',
              style: theme.textTheme.bodySmall?.copyWith(color: weak),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: controller.check,
              icon: const Icon(Icons.refresh),
              label: const Text('Check for updates'),
            ),
          ],
        );

      case UpdatePhase.checking:
        return const _StatusLine(
          leading: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          text: 'Checking for updates...',
        );

      case UpdatePhase.upToDate:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "You're on the latest version.",
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: controller.check,
              child: const Text('Check again'),
            ),
          ],
        );

      case UpdatePhase.available:
        final asset = state.asset;
        final notes = release?.notesExcerpt() ?? '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Update available',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              asset != null && asset.size > 0
                  ? 'Spotilark ${release?.displayVersion ?? ''} · '
                        '${formatBytes(asset.size)}'
                  : 'Spotilark ${release?.displayVersion ?? ''} is ready to '
                        'download.',
              style: theme.textTheme.bodySmall?.copyWith(color: weak),
            ),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  notes,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: controller.download,
                  icon: const Icon(Icons.download),
                  label: const Text('Download update'),
                ),
                if (release != null && release.releasePageUrl.isNotEmpty)
                  TextButton(
                    onPressed: () => ref
                        .read(updateInstallerProvider)
                        .openReleasePage(release.releasePageUrl),
                    child: const Text('Release page'),
                  ),
              ],
            ),
          ],
        );

      case UpdatePhase.downloading:
        final progress = state.progress;
        final total = state.totalBytes;
        final detail = total != null && total > 0
            ? '${progress == null ? '' : '${(progress * 100).round()}% · '}'
                  '${formatBytes(state.receivedBytes)} of ${formatBytes(total)}'
            : formatBytes(state.receivedBytes);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Downloading Spotilark ${release?.displayVersion ?? ''}...',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 6),
            Text(detail, style: theme.textTheme.bodySmall?.copyWith(color: weak)),
          ],
        );

      case UpdatePhase.readyToInstall:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Spotilark ${release?.displayVersion ?? ''} is ready to install.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              platform == UpdatePlatform.windows
                  ? 'Spotilark will close and the installer will open.'
                  : 'Android will ask you to confirm the installation.',
              style: theme.textTheme.bodySmall?.copyWith(color: weak),
            ),
            const SizedBox(height: 10),
            _InstallButton(
              platform: platform,
              onPressed: controller.install,
            ),
          ],
        );

      case UpdatePhase.installing:
        return _StatusLine(
          leading: const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          text: platform == UpdatePlatform.windows
              ? 'Restarting to install...'
              : 'Opening the Android installer...',
        );

      case UpdatePhase.failed:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.error ?? 'The update could not be completed.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (state.filePath != null && release != null)
                  _InstallButton(
                    platform: platform,
                    onPressed: controller.install,
                  )
                else if (state.asset != null && release != null)
                  FilledButton.tonalIcon(
                    onPressed: controller.download,
                    icon: const Icon(Icons.download),
                    label: const Text('Try download again'),
                  ),
                TextButton(
                  onPressed: controller.check,
                  child: const Text('Check again'),
                ),
              ],
            ),
          ],
        );
    }
  }
}

class _InstallButton extends StatelessWidget {
  const _InstallButton({required this.platform, required this.onPressed});

  final UpdatePlatform platform;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isWindows = platform == UpdatePlatform.windows;
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(isWindows ? Icons.restart_alt : Icons.install_mobile),
      label: Text(isWindows ? 'Restart & install' : 'Install update'),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.leading, required this.text});

  final Widget leading;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        leading,
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    );
  }
}
