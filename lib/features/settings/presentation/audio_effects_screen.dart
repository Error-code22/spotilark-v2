import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../equalizer/data/eq_controller.dart';
import '../../equalizer/data/equalizer_channel.dart';

/// Audio effects (Equalizer) settings.
class AudioEffectsScreen extends ConsumerWidget {
  const AudioEffectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eqState = ref.watch(eqControllerProvider);
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Audio Effects'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: eqState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(message: 'Failed to load: $e', accent: accent),
        data: (info) {
          if (info == null || !info.supported) {
            return _UnsupportedView(accent: accent);
          }
          return _EqualizerView(
            info: info,
            accent: accent,
          );
        },
      ),
    );
  }
}

/// Shown when the equalizer hardware is not available (no session, desktop, etc.).
class _UnsupportedView extends StatelessWidget {
  const _UnsupportedView({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.equalizer_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Equalizer needs Android audio',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'The equalizer attaches to the Android audio session. '
              'On desktop or when no audio is playing, the hardware is not available.',
              style: theme.textTheme.bodyMedium?.copyWith(color: weak),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.info_outline),
              label: const Text('Play a track first'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the equalizer channel reports an error.
class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.accent});

  final String message;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text('Equalizer error', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(message, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// The main equalizer UI with all controls.
class _EqualizerView extends ConsumerWidget {
  const _EqualizerView({required this.info, required this.accent});

  final EqHardwareInfo info;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // Master switch
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Equalizer'),
          subtitle: Text(
            info.enabled ? 'On' : 'Off',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: info.enabled ? accent : weak,
            ),
          ),
          value: info.enabled,
          onChanged: (v) => ref.read(eqControllerProvider.notifier).setEnabled(v),
          secondary: Icon(
            Icons.equalizer_outlined,
            color: info.enabled ? accent : weak,
          ),
        ),
        const Divider(height: 24),

        // Preset selector
        if (info.presets.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Preset',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('Custom'),
                selected: info.presetIndex == -1,
                onSelected: (_) =>
                    ref.read(eqControllerProvider.notifier).setPreset(-1),
                selectedColor: accent.withValues(alpha: 0.15),
                checkmarkColor: accent,
              ),
              ...info.presets.asMap().entries.map((e) {
                final index = e.key;
                final name = e.value;
                return FilterChip(
                  label: Text(name),
                  selected: info.presetIndex == index,
                  onSelected: (_) =>
                      ref.read(eqControllerProvider.notifier).setPreset(index),
                  selectedColor: accent.withValues(alpha: 0.15),
                  checkmarkColor: accent,
                );
              }),
            ],
          ),
          const Divider(height: 24),
        ],

        // Band sliders
        if (info.bandCount > 0 && info.levels.length == info.bandCount) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              'Bands',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.textTheme.bodySmall?.color,
              ),
            ),
          ),
          for (var i = 0; i < info.bandCount; i++)
            _BandSlider(
              index: i,
              freqHz: info.centerFreqs[i],
              level: info.levels[i],
              minLevel: info.minLevel,
              maxLevel: info.maxLevel,
              onChanged: (level) =>
                  ref.read(eqControllerProvider.notifier).setBandLevel(i, level),
              accent: accent,
            ),
          const Divider(height: 24),
        ],

        // Bass boost
        if (info.bbSupported) ...[
          _StrengthSlider(
            label: 'Bass boost',
            strength: info.bbStrength,
            maxStrength: 1000, // mB, typical max
            onChanged: (v) =>
                ref.read(eqControllerProvider.notifier).setBassBoost(v),
            accent: accent,
          ),
          const Divider(height: 24),
        ],

        // Virtualizer
        if (info.vzSupported) ...[
          _StrengthSlider(
            label: 'Virtualizer',
            strength: info.vzStrength,
            maxStrength: 1000,
            onChanged: (v) =>
                ref.read(eqControllerProvider.notifier).setVirtualizer(v),
            accent: accent,
          ),
          const Divider(height: 24),
        ],

        // Preamp
        if (info.preampSupported) ...[
          _StrengthSlider(
            label: 'Preamp gain',
            strength: info.preampGain,
            maxStrength: 2000, // ±20 dB typical
            minStrength: -2000,
            onChanged: (v) =>
                ref.read(eqControllerProvider.notifier).setPreamp(v),
            accent: accent,
            showSign: true,
          ),
        ],
      ],
    );
  }
}

/// A single band slider row.
class _BandSlider extends StatelessWidget {
  const _BandSlider({
    required this.index,
    required this.freqHz,
    required this.level,
    required this.minLevel,
    required this.maxLevel,
    required this.onChanged,
    required this.accent,
  });

  final int index;
  final int freqHz;
  final int level;
  final int minLevel;
  final int maxLevel;
  final ValueChanged<int> onChanged;
  final Color accent;

  String _formatFreq(int hz) {
    if (hz >= 1000) return '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz';
    return '$hz Hz';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final levelDb = level / 100.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              _formatFreq(freqHz),
              style: theme.textTheme.bodySmall?.copyWith(color: weak),
              textAlign: TextAlign.right,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Slider(
              value: level.toDouble(),
              min: minLevel.toDouble(),
              max: maxLevel.toDouble(),
              divisions: ((maxLevel - minLevel) / 100).round().clamp(1, 30),
              label: '${levelDb >= 0 ? '+' : ''}${levelDb.toStringAsFixed(1)} dB',
              onChanged: (v) => onChanged(v.round()),
              activeColor: accent,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            child: Text(
              '${levelDb >= 0 ? '+' : ''}${levelDb.toStringAsFixed(1)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: weak,
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}

/// Strength slider for bass boost / virtualizer / preamp.
class _StrengthSlider extends StatelessWidget {
  const _StrengthSlider({
    required this.label,
    required this.strength,
    required this.maxStrength,
    required this.onChanged,
    required this.accent,
    this.minStrength = 0,
    this.showSign = false,
  });

  final String label;
  final int strength;
  final int maxStrength;
  final int minStrength;
  final ValueChanged<int> onChanged;
  final Color accent;
  final bool showSign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final db = strength / 100.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Slider(
              value: strength.toDouble(),
              min: minStrength.toDouble(),
              max: maxStrength.toDouble(),
              divisions: ((maxStrength - minStrength) / 100).round().clamp(1, 40),
              label: '${showSign && db >= 0 ? '+' : ''}${db.toStringAsFixed(1)} dB',
              onChanged: (v) => onChanged(v.round()),
              activeColor: accent,
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            child: Text(
              '${showSign && db >= 0 ? '+' : ''}${db.toStringAsFixed(1)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: weak,
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}