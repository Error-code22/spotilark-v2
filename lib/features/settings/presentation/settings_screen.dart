// M8a — Settings hub, rebuilt to Lark §11.1 (`SettingsFragment`) structure:
// sectioned rows, only ones backed by real features (project rule: honest
// absence over fake rows — cloud/language/notification-guide rows are v2+).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_providers.dart';
import '../data/settings_providers.dart';
import 'widgets/settings_section_grid.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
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
      body: SettingsSectionGrid(),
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
