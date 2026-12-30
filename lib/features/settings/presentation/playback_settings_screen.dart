import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_toast.dart';
import '../../player/presentation/widgets/ambient_mode.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/search_prefetch.dart';
import '../data/settings_providers.dart';

/// Playback settings: speed, sleep timer, and search pre-fetch.
class PlaybackSettingsScreen extends ConsumerWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final speed = ref.watch(playbackSpeedProvider);
    final timer = ref.watch(sleepTimerProvider);
    final prefetchAsync = ref.watch(prefetchSearchResultProvider);
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Playback'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SpeedTile(
            speed: speed,
            onChanged: (s) =>
                ref.read(playbackSpeedProvider.notifier).set(s),
            accent: accent,
          ),
          const Divider(height: 32),
          _SleepTimerTile(
            timer: timer,
            onTap: () => _showSleepTimerDialog(context, ref),
            accent: accent,
          ),
          const Divider(height: 32),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.blur_on_rounded, color: accent),
            title: const Text('Ambient Mode'),
            subtitle: Text(
              'Full-screen clock, cover and lyrics over the cover colors. '
              'Tap or press any key to leave.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              if (ref.read(mediaItemProvider).value == null) {
                showPillToast(context, 'Play a song first');
                return;
              }
              ref.read(ambientModeOpenProvider.notifier).open();
            },
          ),
          const Divider(height: 32),
          prefetchAsync.when(
            loading: () => const ListTile(
              leading: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              title: Text('Preload search results'),
              subtitle: Text('Loading…'),
            ),
            error: (_, _) => const ListTile(
              title: Text('Preload search results'),
              subtitle: Text('Failed to load setting'),
            ),
            data: (enabled) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Preload search results'),
              subtitle: Text(
                enabled
                    ? 'Uses a little data. Makes the first result start faster.'
                    : 'Off. The first result will load when you tap it.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.hintColor,
                ),
              ),
              value: enabled,
              onChanged: (value) async {
                await setPrefetchSearchResultEnabled(ref, value);
                ref.invalidate(prefetchSearchResultProvider);
              },
              secondary: Icon(
                Icons.cloud_download_outlined,
                color: enabled ? accent : theme.colorScheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ),
          const Divider(height: 32),
          ListTile(
            leading: Icon(
              Icons.info_outline,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
            title: const Text('Crossfade'),
            subtitle: Text(
              'Unavailable in the current audio engine (just_audio).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.hintColor,
              ),
            ),
            dense: true,
          ),
          const Divider(height: 32),
        ],
      ),
    );
  }

  static void _showSleepTimerDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (dialogContext) => _SleepTimerDialog(),
    );
  }
}

/// Speed selector row with the seven common presets.
class _SpeedTile extends ConsumerWidget {
  const _SpeedTile({
    required this.speed,
    required this.onChanged,
    required this.accent,
  });

  final double speed;
  final ValueChanged<double> onChanged;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final presets = PlaybackSpeedController.presets;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Playback speed',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.textTheme.bodySmall?.color,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: presets.map((s) {
            final selected = (s - speed).abs() < 0.001;
            return FilterChip(
              label: Text(s == s.truncate() ? '${s.toInt()}x' : '${s}x'),
              selected: selected,
              onSelected: (_) => onChanged(s),
              selectedColor: accent.withValues(alpha: 0.15),
              checkmarkColor: accent,
              side: BorderSide(
                color: selected ? accent : theme.colorScheme.outline,
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

/// Sleep timer row showing current state and opening the dialog.
class _SleepTimerTile extends ConsumerWidget {
  const _SleepTimerTile({
    required this.timer,
    required this.onTap,
    required this.accent,
  });

  final SleepTimerState timer;
  final VoidCallback onTap;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        timer.active ? Icons.timer_outlined : Icons.timer_off_outlined,
        color: timer.active ? accent : weak,
      ),
      title: const Text('Sleep timer'),
      subtitle: Text(
        timer.active ? timer.label : 'Off',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: timer.active ? accent : weak,
        ),
      ),
      trailing: timer.active
          ? TextButton(
              onPressed: () =>
                  ref.read(sleepTimerProvider.notifier).cancel(),
              child: const Text('Cancel'),
            )
          : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// Sleep timer dialog — copied from settings_screen.dart's private
/// `_SleepTimerDialog` so it can be reused without modifying that file.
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
        return;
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

enum _SleepChoice {
  off,
  c15,
  c30,
  c45,
  c60,
  c90,
  endOfTrack,
  custom,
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
