// M8a — Settings hub, rebuilt to Lark §11.1 (`SettingsFragment`) structure:
// sectioned rows, only ones backed by real features (project rule: honest
// absence over fake rows — cloud/language/notification-guide rows are v2+).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../library/data/library_providers.dart';
import '../../lyrics/lyrics_providers.dart';
import '../data/settings_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final accent = ref.watch(accentProvider);
    final timer = ref.watch(sleepTimerProvider);
    final hidden = ref.watch(hiddenCountProvider).value ?? 0;
    final onlineLyrics = ref.watch(lyricsOnlineProvider);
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
            subtitle: Text('${_modeLabel(mode)} · ${accent.name}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => const _ThemeSheet(),
            ),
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
              color: hidden > 0 ? accent.color : palette?.contentWeak,
            ),
            title: const Text('Removed songs'),
            subtitle: Text(
              hidden == 0
                  ? 'None'
                  : '$hidden ${hidden == 1 ? 'song' : 'songs'} hidden — tap to restore',
            ),
            trailing: hidden > 0 ? const Icon(Icons.restore) : null,
            enabled: hidden > 0,
            onTap: () => _confirmRestore(context, ref, hidden),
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
          const Divider(),
          const _SectionHeader('About'),
          ListTile(
            leading: Icon(Icons.info_outline, color: palette?.accent),
            title: const Text('About Spotilark'),
            subtitle: const Text('Version, build and open-source licenses'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/about'),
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
}

/// M8c — "Delete" in multi-select hides; this is the way back. Restoring is
/// all-or-nothing on purpose: the list itself is a v1.1 "Recently deleted"
/// screen (schema already carries the flag, so nothing is lost).
Future<void> _confirmRestore(
  BuildContext context,
  WidgetRef ref,
  int count,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final restore = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Restore songs?'),
      content: Text(
        '$count ${count == 1 ? 'song' : 'songs'} will return to your library. '
        'Nothing on your device is changed.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Restore'),
        ),
      ],
    ),
  );
  if (restore != true) return;
  try {
    await ref.read(libraryRepositoryProvider).restoreHiddenTracks();
  } catch (_) {
    return; // stream stays truth
  }
  messenger.showSnackBar(
    const SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text('Songs restored'),
    ),
  );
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

// ── Theme sheet (Lark §11.1 theme row → trimmed theme picker) ──────────────

class _ThemeSheet extends ConsumerWidget {
  const _ThemeSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final accent = ref.watch(accentProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Theme',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('System'),
                  icon: Icon(Icons.brightness_auto),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('Light'),
                  icon: Icon(Icons.light_mode),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('Dark'),
                  icon: Icon(Icons.dark_mode),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) =>
                  ref.read(themeModeProvider.notifier).set(s.first),
            ),
            const SizedBox(height: 20),
            Text(
              'Accent',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).hintColor,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final option in Accents.all)
                  _AccentSwatch(
                    option: option,
                    selected: option.name == accent.name,
                    onTap: () => ref.read(accentProvider.notifier).set(option),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AccentOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final selectedBorder = Border.all(
      color: selected
          ? Theme.of(context).colorScheme.onSurface
          : Colors.transparent,
      width: 2,
    );
    return SizedBox(
      width: 64,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: option.color,
                  shape: BoxShape.circle,
                  border: selectedBorder,
                ),
                child: selected
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.surface,
                      )
                    : null,
              ),
              const SizedBox(height: 4),
              Text(
                option.name,
                style: Theme.of(context).textTheme.labelSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sleep timer dialog (Lark §10 fragment_sleep_timer as a dialog) ──────────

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
