// M8a — Settings hub, rebuilt to Lark §11.1 (`SettingsFragment`) structure:
// sectioned rows, only ones backed by real features (project rule: honest
// absence over fake rows — cloud/language/notification-guide rows are v2+).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/utils/format.dart';
import '../../downloads/data/download_models.dart';
import '../../downloads/data/download_providers.dart';
import '../../library/data/library_providers.dart';
import '../../library/data/library_scanner.dart';
import '../../library/data/scan_roots.dart';
import '../../lyrics/lyrics_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/streaming_providers.dart';
import '../data/backup_providers.dart';
import '../data/backup_service.dart';
import '../data/settings_providers.dart';
import 'scan_folders_sheet.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _backupBusy = false;

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeModeProvider);
    final accent = ref.watch(accentProvider);
    final density = ref.watch(densityProvider);
    final timer = ref.watch(sleepTimerProvider);
    final removed = ref.watch(hiddenCountProvider).value ?? 0;
    final hiddenFiles = ref.watch(hiddenFileCountProvider).value ?? 0;
    final minScan = ref.watch(scanMinDurationProvider);
    final onlineLyrics = ref.watch(lyricsOnlineProvider);
    final downloads = ref.watch(activeDownloadStateProvider);
    final ytDlp = ref.watch(ytDlpBinaryProvider);
    final palette = Theme.of(context).extension<SpotilarkPalette>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          // `go('/library')` rebuilt the stack and made back ambiguous; pop
          // keeps the pushed-settings stack honest, with a deep-link fallback.
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/library'),
        ),
      ),
      body: ListView(
        children: [
          const _SectionHeader('Personalize'),
          ListTile(
            leading: Icon(Icons.palette_outlined, color: accent.color),
            title: const Text('Theme'),
            subtitle: Text(
              '${_modeLabel(mode)} · ${accent.name} · ${density.label}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/theme'),
          ),
          ListTile(
            leading: Icon(
              timer.active ? Icons.bedtime : Icons.bedtime_outlined,
              color: accent.color,
            ),
            title: const Text('Sleep timer'),
            subtitle: Text(timer.active ? timer.label : 'Off'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const _SleepTimerDialog(),
            ),
          ),
          const Divider(),
          const _SectionHeader('Library'),
          ListTile(
            leading: Icon(
              Icons.restore_from_trash,
              color: removed > 0 ? accent.color : palette?.contentWeak,
            ),
            title: const Text('Removed songs'),
            subtitle: Text(
              removed == 0
                  ? 'Trash is empty'
                  : '$removed ${removed == 1 ? 'item' : 'items'} — tap to restore',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/removed'),
          ),
          ListTile(
            leading: Icon(
              Icons.folder_off_outlined,
              color: hiddenFiles > 0 ? accent.color : palette?.contentWeak,
            ),
            title: const Text('Hidden files'),
            subtitle: Text(
              hiddenFiles == 0
                  ? 'No scanner-hidden files'
                  : '$hiddenFiles ${hiddenFiles == 1 ? 'file' : 'files'} found',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/hidden-files'),
          ),
          ListTile(
            leading: Icon(Icons.filter_alt_outlined, color: accent.color),
            title: const Text('Scan filters'),
            subtitle: Text(
              minScan == 0
                  ? 'All audio files'
                  : 'Hide audio shorter than ${_durationLabel(minScan)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              isScrollControlled: true,
              builder: (_) => const _ScanFilterSheet(),
            ),
          ),
          // Desktop only: Android reads MediaStore, so there is no folder
          // to choose there.
          if (ScanFoldersSheet.isSupported)
            ListTile(
              leading: Icon(Icons.library_music_outlined, color: accent.color),
              title: const Text('Music folders'),
              subtitle: Text(_foldersLabel(ref.watch(scanRootsProvider))),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => const ScanFoldersSheet(),
              ),
            ),
          ListTile(
            leading: Icon(Icons.bar_chart_outlined, color: accent.color),
            title: const Text('Listening stats'),
            subtitle: const Text('Playtime, plays and most-played songs'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/stats'),
          ),
          ListTile(
            leading: Icon(Icons.content_copy_outlined, color: accent.color),
            title: const Text('Duplicate files'),
            subtitle: const Text('Group copies by title, artist and length'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/duplicates'),
          ),
          const Divider(),
          const _SectionHeader('Offline'),
          ListTile(
            leading: Icon(Icons.download_done_outlined, color: accent.color),
            title: const Text('Downloads'),
            subtitle: Text(_downloadsLabel(downloads)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/downloads'),
          ),
          const Divider(),
          const _SectionHeader('Backup & restore'),
          ListTile(
            leading: _backupBusy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_outlined),
            title: const Text('Export backup'),
            subtitle: const Text(
              'Playlists, favorites, play history and settings as JSON',
            ),
            enabled: !_backupBusy,
            onTap: _exportBackup,
          ),
          ListTile(
            leading: const Icon(Icons.restore_page_outlined),
            title: const Text('Import backup'),
            subtitle: const Text('Merge a Spotilark backup from this device'),
            enabled: !_backupBusy,
            onTap: _importBackup,
          ),
          const Divider(),
          const _SectionHeader('Lyrics'),
          SwitchListTile(
            secondary: Icon(Icons.lyrics_outlined, color: accent.color),
            title: const Text('Search lyrics online'),
            subtitle: const Text(
              'LRCLIB and Lyrics.ovh — Genius too when a token is compiled in '
              '(M8d). A .lrc next to the song always wins.',
            ),
            value: onlineLyrics,
            onChanged: (value) =>
                ref.read(lyricsOnlineProvider.notifier).set(value),
          ),
          const Divider(),
          const _SectionHeader('Playback'),
          const _PreventStopTile(),
          const _NotificationTile(),
          SwitchListTile(
            secondary: const Icon(Icons.skip_next_outlined),
            title: const Text('Gapless playback'),
            subtitle: const Text('Skip silence between tracks'),
            value: ref.watch(gaplessProvider),
            onChanged: (v) => ref.read(gaplessProvider.notifier).set(v),
          ),
          // M12 — Vault PIN for hidden files. Empty = no PIN (unlocked).
          SwitchListTile(
            secondary: const Icon(Icons.lock_outlined),
            title: const Text('Vault PIN'),
            subtitle: Text(
              (ref.watch(vaultPinProvider) ?? '').isEmpty
                  ? 'Not set'
                  : 'Set — required to view hidden files',
            ),
            value: (ref.watch(vaultPinProvider) ?? '').isNotEmpty,
            onChanged: (v) {
              if (v) _setVaultPin(context, ref);
              else ref.read(vaultPinProvider.notifier).setPin(null);
            },
          ),
          // Desktop only: Android reads YouTube through NewPipe, in-process.
          if (Platform.isWindows || Platform.isLinux) ...[
            const Divider(),
            const _SectionHeader('Tools'),
            ListTile(
              leading: Icon(Icons.terminal_outlined, color: palette?.accent),
              title: const Text('YouTube engine'),
              subtitle: Text(
                ytDlp == null
                    ? 'yt-dlp not found — search and YouTube are off'
                    : 'yt-dlp · ${ytDlp.source.label}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/settings/ytdlp'),
            ),
          ],
          const Divider(),
          const _SectionHeader('Connect'),
          ListTile(
            leading: Icon(Icons.devices_outlined, color: palette?.accent),
            title: Text(Platform.isAndroid ? 'Connect to PC' : 'Phone remote'),
            subtitle: Text(
              Platform.isAndroid
                  ? 'Control playback on your computer over Wi-Fi'
                  : 'Control this PC from Spotilark on your phone',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/connect'),
          ),
          const Divider(),
          const _SectionHeader('About'),
          ListTile(
            leading: Icon(Icons.info_outline, color: palette?.accent),
            title: const Text('About Spotilark'),
            subtitle: const Text('Version, build and open-source licenses'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/about'),
          ),
          ListTile(
            leading: Icon(Icons.feedback_outlined, color: palette?.accent),
            title: const Text('Send feedback'),
            subtitle: const Text('Share diagnostics with any app'),
            onTap: _sendFeedback,
          ),
          ListTile(
            leading: Icon(Icons.copy_all_outlined, color: palette?.accent),
            title: const Text('Copy diagnostics'),
            subtitle: const Text('Version, Android build and library size'),
            onTap: _copyDiagnostics,
          ),
        ],
      ),
    );
  }

  static String _modeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'System',
    ThemeMode.light => 'Light',
    ThemeMode.dark => 'Dark',
  };

  Future<void> _exportBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final text = await ref.read(backupServiceProvider).exportJson();
      final now = DateTime.now();
      final stamp =
          '${now.year}${_two(now.month)}${_two(now.day)}-'
          '${_two(now.hour)}${_two(now.minute)}';
      final saved = await ref
          .read(fileChannelProvider)
          .exportText(fileName: 'spotilark-backup-$stamp.json', text: text);
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            saved
                ? 'Backup exported'
                : 'Backup not saved (the picker was cancelled)',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Could not export the backup: $e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    if (_backupBusy) return;
    final text = await ref.read(fileChannelProvider).importText();
    if (text == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Import this backup?'),
        content: const Text(
          'Playlists, likes, play counts and settings will be merged. '
          'Songs already in your library keep their current files and paths. '
          'Nothing is deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _backupBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final summary = await ref.read(backupServiceProvider).restoreJson(text);
      // Preference notifiers cache their initial state; re-read them so the
      // theme and playback choices from the backup apply immediately. A full
      // restart is never required for library data.
      ref.invalidate(themeModeProvider);
      ref.invalidate(accentProvider);
      ref.invalidate(densityProvider);
      ref.invalidate(coverShapeProvider);
      ref.invalidate(tabSortProvider);
      ref.invalidate(lyricsOnlineProvider);
      ref.invalidate(playbackSpeedProvider);
      ref.invalidate(fontScaleProvider);
      ref.invalidate(playerWallpaperProvider);
      ref.invalidate(scanMinDurationProvider);
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Restored ${summary.tracks} tracks, '
            '${summary.playlists} new playlists and '
            '${summary.settings} settings.',
          ),
        ),
      );
    } on BackupFormatException catch (e) {
      messenger.showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, content: Text(e.message)),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Could not import the backup: $e'),
        ),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _sendFeedback() async {
    final info = ref.read(appInfoProvider).value;
    final songs = ref.read(tracksProvider).value?.length ?? 0;
    final diagnostics =
        'Spotilark ${info?.versionLabel ?? '1.0.0 (1)'}\n'
        'Android: ${Platform.operatingSystemVersion}\n'
        'Library: $songs songs\n'
        '\nWhat happened:\n';
    await ref
        .read(fileChannelProvider)
        .shareText(subject: 'Spotilark feedback', text: diagnostics);
  }

  Future<void> _copyDiagnostics() async {
    final info = ref.read(appInfoProvider).value;
    final songs = ref.read(tracksProvider).value?.length ?? 0;
    final text =
        'Spotilark ${info?.versionLabel ?? '1.0.0 (1)'}\n'
        'Android: ${Platform.operatingSystemVersion}\n'
        'Library: $songs songs\n'
        'Package: ${info?.packageName ?? 'com.spotilark.app'}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Diagnostics copied'),
      ),
    );
  }

  /// Sets or clears the vault PIN via a 4-digit entry dialog.
  Future<void> _setVaultPin(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(vaultPinProvider.notifier);
    final current = notifier.state ?? '';
    final controller = TextEditingController(text: current);
    final result = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(current.isEmpty ? 'Set vault PIN' : 'Change vault PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current.isEmpty
                  ? 'Create a 4-digit PIN to lock hidden files.'
                  : 'Enter your current PIN:',
            ),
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
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(null),
            child: const Text('Cancel'),
          ),
          if (current.isNotEmpty)
            TextButton(
              onPressed: () {
                notifier.setPin(null);
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Remove PIN'),
            ),
          FilledButton(
            onPressed: () {
              final pin = controller.text;
              if (pin.length == 4) {
                notifier.setPin(pin);
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('PIN unchanged'),
        ),
      );
    }
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// One-line summary of the scanned folders.
  static String _foldersLabel(List<ScanRoot> roots) {
    if (roots.isEmpty) return 'No folder selected';
    if (roots.length == 1) return roots.first.path;
    return '${roots.length} folders';
  }

  static String _durationLabel(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    if (seconds < 60) return '$seconds seconds';
    final minutes = seconds ~/ 60;
    return minutes == 1 ? '1 minute' : '$minutes minutes';
  }

  /// One-line summary of the offline copies.
  static String _downloadsLabel(DownloadState state) {
    final active = state.activeJobs.length;
    final saved = state.tracks.length;
    if (active > 0) {
      return active == 1
          ? 'Downloading 1 track…'
          : 'Downloading $active tracks…';
    }
    if (saved == 0) return 'Nothing saved for offline';
    return '$saved ${saved == 1 ? 'track' : 'tracks'} · '
        '${formatBytes(state.totalBytes)}';
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).textTheme.bodySmall?.color,
        ),
      ),
    );
  }
}

class _ScanFilterSheet extends ConsumerWidget {
  const _ScanFilterSheet();

  static const _options = [
    (0, 'Off', 'Include every audio file'),
    (15000, '15 seconds', 'Skip voice notes and short effects'),
    (30000, '30 seconds', 'Skip short clips and jingles'),
    (60000, '1 minute', 'Music-only libraries'),
    (120000, '2 minutes', 'Long-form libraries'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(scanMinDurationProvider);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Scan filters',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Short audio is omitted from the library. The files stay on '
              'your device and come back when you lower the filter.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            const SizedBox(height: 10),
            for (final option in _options)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(
                  current == option.$1
                      ? Icons.check_circle
                      : Icons.circle_outlined,
                  color: current == option.$1
                      ? theme.colorScheme.primary
                      : theme.hintColor,
                ),
                title: Text(option.$2),
                subtitle: Text(option.$3),
                onTap: () {
                  ref.read(scanMinDurationProvider.notifier).set(option.$1);
                  Navigator.of(context).pop();
                },
              ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(libraryControllerProvider.notifier).rescan();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Rescan now'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SleepChoice { off, c15, c30, c45, c60, c90, endOfTrack, custom }

class _SleepTimerDialog extends ConsumerStatefulWidget {
  const _SleepTimerDialog();

  @override
  ConsumerState<_SleepTimerDialog> createState() => _SleepTimerDialogState();
}

class _SleepTimerDialogState extends ConsumerState<_SleepTimerDialog> {
  _SleepChoice _selection = _SleepChoice.off;
  int _customHour = 1;
  int _customMinute = 0;

  @override
  void initState() {
    super.initState();
    // Preselect what's running so the current state shows as checked (Lark
    // rows carry check state).
    final timer = ref.read(sleepTimerProvider);
    if (timer.endOfTrack) {
      _selection = _SleepChoice.endOfTrack;
    } else if (timer.deadlineUtcMs != null) {
      final seconds = (timer.remainingMs ~/ 1000).clamp(0, 359999);
      const presets = {
        900: _SleepChoice.c15,
        1800: _SleepChoice.c30,
        2700: _SleepChoice.c45,
        3600: _SleepChoice.c60,
        5400: _SleepChoice.c90,
      };
      var matched = _SleepChoice.custom;
      for (final entry in presets.entries) {
        if ((seconds - entry.key).abs() < 60) matched = entry.value;
      }
      _selection = matched;
      if (matched == _SleepChoice.custom) {
        _customHour = seconds ~/ 3600;
        _customMinute = (seconds % 3600) ~/ 60;
      }
    }
  }

  void _apply(_SleepChoice choice) {
    final notifier = ref.read(sleepTimerProvider.notifier);
    switch (choice) {
      case _SleepChoice.off:
        notifier.cancel();
      case _SleepChoice.c15:
        notifier.setDuration(const Duration(minutes: 15));
      case _SleepChoice.c30:
        notifier.setDuration(const Duration(minutes: 30));
      case _SleepChoice.c45:
        notifier.setDuration(const Duration(minutes: 45));
      case _SleepChoice.c60:
        notifier.setDuration(const Duration(minutes: 60));
      case _SleepChoice.c90:
        notifier.setDuration(const Duration(minutes: 90));
      case _SleepChoice.endOfTrack:
        notifier.setEndOfTrack();
      case _SleepChoice.custom:
        return; // waits for the Start button
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sleep timer'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioGroup<_SleepChoice>(
                groupValue: _selection,
                onChanged: (v) {
                  if (v == null) return;
                  if (v == _SleepChoice.custom) {
                    setState(() => _selection = _SleepChoice.custom);
                  } else {
                    _apply(v);
                  }
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.off,
                      title: const Text('Off'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.c15,
                      title: const Text('15 min'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.c30,
                      title: const Text('30 min'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.c45,
                      title: const Text('45 min'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.c60,
                      title: const Text('60 min'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.c90,
                      title: const Text('90 min'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.endOfTrack,
                      title: const Text('End of track'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<_SleepChoice>(
                      value: _SleepChoice.custom,
                      title: const Text('Custom'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              if (_selection == _SleepChoice.custom) ...[
                const SizedBox(height: 8),
                // Wrap, not Row: two steppers side by side exceed the dialog
                // width on narrow phones (400-wide test + 360-wide devices) —
                // a Row would overflow-paint and break hit-testing.
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _Stepper(
                      label: '$_customHour h',
                      onRemove: () => setState(
                        () => _customHour = (_customHour - 1).clamp(0, 12),
                      ),
                      onAdd: () => setState(
                        () => _customHour = (_customHour + 1).clamp(0, 12),
                      ),
                    ),
                    _Stepper(
                      label: '${_customMinute.toString().padLeft(2, '0')} m',
                      onRemove: () => setState(
                        () => _customMinute = (_customMinute - 1).clamp(0, 59),
                      ),
                      onAdd: () => setState(
                        () => _customMinute = (_customMinute + 1).clamp(0, 59),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Cancel'),
        ),
        if (_selection == _SleepChoice.custom)
          FilledButton(
            onPressed: () {
              ref
                  .read(sleepTimerProvider.notifier)
                  .setDuration(
                    Duration(hours: _customHour, minutes: _customMinute),
                  );
              Navigator.of(context).maybePop();
            },
            child: const Text('Set timer'),
          ),
      ],
    );
  }
}

/// One small stepper button pair (sleep-timer custom row).
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.onRemove,
    required this.onAdd,
  });

  final String label;
  final VoidCallback onRemove;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    // 108px per stepper (32+44+32): two fit the 272px dialog content side by
    // side on the narrowest phone; the parent Wrap keeps them on one line.
    final buttonStyle = IconButton.styleFrom(minimumSize: const Size(32, 32));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.outlined(
          onPressed: onRemove,
          icon: const Icon(Icons.remove, size: 18),
          style: buttonStyle,
        ),
        SizedBox(
          width: 44,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton.outlined(
          onPressed: onAdd,
          icon: const Icon(Icons.add, size: 18),
          style: buttonStyle,
        ),
      ],
    );
  }
}

// ── M8f: Playback section ────────────────────────────────────────────────

/// PLAN.md §4 risk 1 — Android's Doze/Battery Saver kills background audio.
/// The row mirrors the system state and opens the exemption dialog; the state
/// is re-read on resume because that dialog is a separate activity.
class _PreventStopTile extends ConsumerStatefulWidget {
  const _PreventStopTile();

  @override
  ConsumerState<_PreventStopTile> createState() => _PreventStopTileState();
}

class _PreventStopTileState extends ConsumerState<_PreventStopTile>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    ref.invalidate(batteryOptimizationIgnoredProvider);
    ref.invalidate(notificationsGrantedProvider);
  }

  Future<void> _request() async {
    await ref.read(systemChannelProvider).requestIgnoreBatteryOptimizations();
    // Also re-read now: OEMs without the dialog report synchronously.
    ref.invalidate(batteryOptimizationIgnoredProvider);
  }

  @override
  Widget build(BuildContext context) {
    final ignored = ref.watch(batteryOptimizationIgnoredProvider).value;
    final accent = ref.watch(accentProvider).color;

    return ListTile(
      leading: Icon(
        ignored == true ? Icons.battery_saver : Icons.battery_alert,
        color: ignored == true ? accent : null,
      ),
      title: const Text('Prevent music stop'),
      subtitle: Text(
        ignored == null
            ? 'Checking…'
            : ignored
            ? 'Allowed — Android can keep playback alive in the background'
            : 'Android may stop music in the background. Tap to allow.',
      ),
      trailing: ignored == true
          ? const Icon(Icons.check)
          : const Icon(Icons.chevron_right),
      onTap: ignored == true ? null : _request,
    );
  }
}

/// Android 13+ runtime permission recovery (the first-play prompt lives in
/// playback_providers.dart; this row is where a "don't ask again" is undone).
class _NotificationTile extends ConsumerWidget {
  const _NotificationTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final granted = ref.watch(notificationsGrantedProvider).value;

    if (granted == true) {
      return const ListTile(
        leading: Icon(Icons.notifications_active_outlined),
        title: Text('Playback notifications'),
        subtitle: Text('Allowed — lock-screen and notification controls work'),
        trailing: Icon(Icons.check),
      );
    }

    return ListTile(
      leading: const Icon(Icons.notifications_off_outlined),
      title: const Text('Playback notifications'),
      subtitle: const Text(
        'Off — Android 13+ needs this for the lock-screen player.',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        // Capture before the await: the row can unmount mid-dialog (S20).
        final messenger = ScaffoldMessenger.of(context);
        final channel = ref.read(systemChannelProvider);
        final ok = await channel.requestNotifications();
        ref.invalidate(notificationsGrantedProvider);
        if (ok || !context.mounted) return;
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: const Text(
              'Android blocked the prompt. Enable notifications in system '
              'settings.',
            ),
            action: SnackBarAction(
              label: 'Open',
              onPressed: channel.openNotificationSettings,
            ),
          ),
        );
      },
    );
  }
}
