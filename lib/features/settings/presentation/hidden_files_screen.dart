import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../library/data/library_providers.dart';
import '../../library/presentation/widgets/album_art.dart';
import '../../library/presentation/widgets/library_states.dart';
import '../data/settings_providers.dart';

/// Hidden files (Lark's hidden-media vault).
///
/// The scanner flags paths containing a dot-segment. This screen lists those
/// rows and lets the user bring each one back into the normal library without
/// touching the filesystem or MediaStore. A rescan can't undo the choice:
/// `isHiddenSuppressed` is a separate column.
///
/// When a vault PIN is set, the content is locked until the user enters the
/// correct PIN. The unlocked state lasts only for the current screen session.
class HiddenFilesScreen extends ConsumerStatefulWidget {
  const HiddenFilesScreen({super.key});

  @override
  ConsumerState<HiddenFilesScreen> createState() => _HiddenFilesScreenState();
}

class _HiddenFilesScreenState extends ConsumerState<HiddenFilesScreen> {
  bool _unlocked = false;
  String? _errorMessage;

  @override
  Widget build(BuildContext context) {
    final asyncTracks = ref.watch(hiddenTracksProvider);
    final vaultPin = ref.watch(vaultPinProvider);
    final hasPin = vaultPin != null && vaultPin.isNotEmpty;
    final accent =
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    // If no PIN is set, or we've unlocked this session, show the content.
    final showContent = !hasPin || _unlocked;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hidden files'),
        actions: [
          if (showContent && asyncTracks.value?.isNotEmpty == true)
            TextButton(
              onPressed: () => _showAll(ref, asyncTracks.value!),
              child: const Text('Show all'),
            )
          else if (hasPin && !_unlocked)
            TextButton(
              key: const ValueKey('app-bar-unlock'),
              onPressed: _promptForPin,
              child: const Text('Unlock'),
            )
          else
            const SizedBox.shrink(),
        ],
      ),
      body: asyncTracks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load: $e')),
        data: (tracks) {
          if (tracks.isEmpty) {
            return const LibraryMessage(
              icon: Icons.folder_off_outlined,
              title: 'No hidden files',
              message:
                  'Files in dot-folders or folders marked .nomedia appear '
                  'here when Android MediaStore reports them.',
            );
          }

          if (!showContent) {
            return _LockView(
              onUnlock: _promptForPin,
              errorMessage: _errorMessage,
            );
          }

          return ListView.builder(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 16,
            ),
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return ListTile(
                leading: track.isVideo
                    ? Icon(Icons.videocam_outlined, color: accent, size: 32)
                    : AlbumArt(albumId: track.albumId, size: 48),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  track.fileName.isEmpty ? track.folderPath : track.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Show in library',
                  icon: Icon(Icons.add_circle_outline, color: accent),
                  onPressed: () => ref
                      .read(libraryRepositoryProvider)
                      .setHiddenSuppressed(track.id, suppressed: true),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _promptForPin() async {
    final notifier = ref.read(vaultPinProvider.notifier);
    final controller = TextEditingController();
    final result = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unlock vault'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Enter your 4-digit PIN to view hidden files.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: const InputDecoration(
                hintText: 'PIN',
                counterText: '',
              ),
              autofocus: true,
              onSubmitted: (_) => Navigator.of(dialogContext).pop(controller.text),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('dialog-unlock'),
            onPressed: () {
              final pin = controller.text;
              if (pin.length == 4) {
                Navigator.of(dialogContext).pop(pin);
              }
            },
            child: const Text('Unlock'),
          ),
        ],
      ),
    );

    if (result != null && await notifier.verify(result)) {
      if (mounted) {
        setState(() {
          _unlocked = true;
          _errorMessage = null;
        });
      }
    } else if (result != null) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Incorrect PIN';
        });
      }
    }
    // If result is null (cancelled), do nothing - stay locked.
  }

  Future<void> _showAll(WidgetRef ref, List<Track> tracks) async {
    for (final track in tracks) {
      await ref
          .read(libraryRepositoryProvider)
          .setHiddenSuppressed(track.id, suppressed: true);
    }
  }
}

/// Lock screen shown when vault PIN is set but not yet entered.
class _LockView extends StatelessWidget {
  const _LockView({
    required this.onUnlock,
    this.errorMessage,
  });

  final VoidCallback onUnlock;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errorColor = theme.colorScheme.error;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Hidden files are locked',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Enter your vault PIN to view hidden files.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.hintColor,
              ),
              textAlign: TextAlign.center,
            ),
            if (errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                errorMessage!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: errorColor,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const ValueKey('lock-view-unlock'),
              onPressed: onUnlock,
              icon: const Icon(Icons.lock_open),
              label: const Text('Unlock'),
            ),
          ],
        ),
      ),
    );
  }
}