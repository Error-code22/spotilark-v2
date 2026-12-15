import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../equalizer/data/eq_controller.dart';
import '../../../equalizer/data/equalizer_channel.dart';
import 'dismiss_on_escape.dart';

/// The equalizer page — Lark's `MotionEqFragment` / `eq_root_container`
/// (Screen-Spec §6.3, dump `11_player_eq`). Slides in like the other two
/// sub-pages (shell-owned geometry); this widget owns the content:
///
///   drag handle → "Equalizer" + master `equalizer_button` → band row
///   (per band: dB readout, vertical slider, freq label — count/Hz/range all
///   device-dumped, never hardcoded) → 2-column preset grid (names from
///   `Equalizer.getPresetNames()`, LIVE from the OEM) → BassBoost /
///   Virtualizer / preamp strength rows (PLAN work-package 7).
///
/// Edits apply on slider release (onChangeEnd) — the readout tracks the
/// finger locally, the provider is the source of truth once released.
class EqPanel extends ConsumerStatefulWidget {
  const EqPanel({super.key, required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  ConsumerState<EqPanel> createState() => _EqPanelState();
}

class _EqPanelState extends ConsumerState<EqPanel> {
  /// Per-band values while the finger is down (band → mB).
  final Map<int, int> _dragLevels = {};

  /// Client-side preamp range: LoudnessEnhancer exposes NO range getter
  /// (verified against android.jar), and setTargetGain is mB. ±1000 covers
  /// every OEM; a refusal surfaces as a channel error and keeps the last
  /// good snapshot (M6 design doc §3/§4).
  static const int _preampMin = -1000;
  static const int _preampMax = 1000;

  /// mB → dB display: Android band levels are milliBel (1000 mB = 10 dB),
  /// so one decimal of dB is `mb / 100`.
  static String _fmtBand(int mb) {
    final dB = mb / 100.0;
    final sign = dB > 0 ? '+' : '';
    return '$sign${dB.toStringAsFixed(1)}';
  }

  /// Hz → dump-style label: 60 → "60", 3600 → "3.6K", 14000 → "14K".
  static String _fmtHz(int hz) => hz < 1000
      ? '$hz'
      : '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}K';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final eqAsync = ref.watch(eqControllerProvider);
    final info = eqAsync.value;

    // The panel surface IS the rows' Material (same pattern as QueuePanel /
    // LyricsPage): clips the rounded corners and accepts ink on controls.
    return Material(
      color: theme.colorScheme.surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: DismissOnEscape(
        onDismiss: widget.onDismiss,
        child: Column(
          children: [
            // ── drag handle (tap or drag down to close) ─────────────────────
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDismiss,
              onVerticalDragEnd: (d) {
                if (d.velocity.pixelsPerSecond.dy >= 0) widget.onDismiss();
              },
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),

            // ── header: #eq_title + #equalizer_button (master switch) ───────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Text('Equalizer', style: theme.textTheme.titleMedium),
                  const Spacer(),
                  if (info != null)
                    Switch(
                      key: const ValueKey('eq-master'),
                      value: info.enabled,
                      onChanged: info.supported
                          ? (v) =>
                              ref.read(eqControllerProvider.notifier).setEnabled(v)
                          : null,
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: widget.onDismiss,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            Expanded(child: _buildBody(theme, eqAsync, info)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    ThemeData theme,
    AsyncValue<EqHardwareInfo?> eqAsync,
    EqHardwareInfo? info,
  ) {
    if (eqAsync.hasError && info == null) {
      return const Center(child: Text('Equalizer failed to start'));
    }
    if (info == null) {
      // Session not reported yet — the player has never started.
      return Center(
        child: Text(
          'Start playing to use the equalizer',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
      );
    }
    return _EqBody(
      info: info,
      dragLevels: _dragLevels,
      onDragBand: (band, mb) => setState(() => _dragLevels[band] = mb),
      onCommitBand: (band, mb) {
        setState(() => _dragLevels.remove(band));
        ref.read(eqControllerProvider.notifier).setBandLevel(band, mb);
      },
      onPreset: (index) {
        _dragLevels.clear();
        setState(() {});
        ref.read(eqControllerProvider.notifier).setPreset(index);
      },
      onBassBoost: (mb) =>
          ref.read(eqControllerProvider.notifier).setBassBoost(mb),
      onVirtualizer: (mb) =>
          ref.read(eqControllerProvider.notifier).setVirtualizer(mb),
      onPreamp: (mb) =>
          ref.read(eqControllerProvider.notifier).setPreamp(mb),
      preampRange: const [_preampMin, _preampMax],
    );
  }
}

/// The scrollable content below the header — split out so the panel state
/// (drag levels) stays in the State while everything renders from one info.
class _EqBody extends StatelessWidget {
  const _EqBody({
    required this.info,
    required this.dragLevels,
    required this.onDragBand,
    required this.onCommitBand,
    required this.onPreset,
    required this.onBassBoost,
    required this.onVirtualizer,
    required this.onPreamp,
    required this.preampRange,
  });

  final EqHardwareInfo info;
  final Map<int, int> dragLevels;
  final void Function(int band, int mb) onDragBand;
  final void Function(int band, int mb) onCommitBand;
  final void Function(int index) onPreset;
  final void Function(int mb) onBassBoost;
  final void Function(int mb) onVirtualizer;
  final void Function(int mb) onPreamp;
  final List<int> preampRange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (!info.supported || info.bandCount == 0) {
      return Center(
        child: Text(
          "Equalizer isn't available on this device",
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
      );
    }

    final minLevel = info.minLevel;
    final maxLevel = info.maxLevel;
    final bandsValid = maxLevel > minLevel;

    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: 16 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),

          // ── band row: [dB readout / vertical seek / freq] × bandCount ───
          // Dump `rv_seek_bar`: value on top, vertical SeekBar, Hz label
          // under it. Everything device-determined.
          SizedBox(
            height: 210,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < info.bandCount; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(
                    child: _BandColumn(
                      band: i,
                      mb: dragLevels[i] ?? info.levels[i],
                      min: minLevel,
                      max: maxLevel,
                      valid: bandsValid,
                      freqLabel: i < info.centerFreqs.length
                          ? _EqPanelState._fmtHz(info.centerFreqs[i])
                          : '',
                      enabled: info.enabled,
                      onChanged: onDragBand,
                      onEnd: onCommitBand,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 8),

          // ── preset grid (dump `rv_eq`, 2 columns) ───────────────────────
          if (info.presets.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Presets', style: theme.textTheme.titleSmall),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < info.presets.length; i++)
                    _PresetTile(
                      label: info.presets[i],
                      selected: info.presetIndex == i,
                      width:
                          ((MediaQuery.sizeOf(context).width - 40) / 2).floorToDouble(),
                      onTap: () => onPreset(i),
                    ),
                ],
              ),
            ),
          ],

          // ── strength rows (PLAN work-package 7) ─────────────────────────
          if (info.bbSupported)
            _StrengthRow(
              label: 'Bass boost',
              value: info.bbStrength,
              min: 0,
              max: 1000,
              onChanged: onBassBoost,
            ),
          if (info.vzSupported)
            _StrengthRow(
              label: 'Virtualizer',
              value: info.vzStrength,
              min: 0,
              max: 1000,
              onChanged: onVirtualizer,
            ),
          if (info.preampSupported)
            _StrengthRow(
              label: 'Preamp',
              value: info.preampGain,
              min: preampRange[0],
              max: preampRange[1],
              onChanged: onPreamp,
            ),
        ],
      ),
    );
  }
}

class _BandColumn extends StatelessWidget {
  const _BandColumn({
    required this.band,
    required this.mb,
    required this.min,
    required this.max,
    required this.valid,
    required this.freqLabel,
    required this.enabled,
    required this.onChanged,
    required this.onEnd,
  });

  final int band;
  final int mb;
  final int min;
  final int max;
  final bool valid;
  final String freqLabel;
  final bool enabled;
  final void Function(int band, int mb) onChanged;
  final void Function(int band, int mb) onEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Column(
      children: [
        Text(
          _EqPanelState._fmtBand(mb),
          style: theme.textTheme.labelSmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: enabled ? accent : theme.colorScheme.onSurface,
          ),
        ),
        Expanded(
          child: valid
              ? Center(
                  // Material Slider is horizontal-only — rotate it so min
                  // sits at the bottom (dump `rv_seek_bar` is vertical).
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: SizedBox(
                      width: 160, // vertical extent after rotation
                      height: 36,
                      child: Slider(
                        value: mb.clamp(min, max).toDouble(),
                        min: min.toDouble(),
                        max: max.toDouble(),
                        onChanged: enabled
                            ? (v) => onChanged(band, v.round())
                            : null,
                        onChangeEnd:
                            enabled ? (v) => onEnd(band, v.round()) : null,
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Text(
          freqLabel,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.label,
    required this.selected,
    required this.width,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.12)
              : theme.colorScheme.surfaceContainerHighest
                  .withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.tune,
              size: 18,
              color: selected
                  ? accent
                  : theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StrengthRow extends StatelessWidget {
  const _StrengthRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valid = max > min;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: theme.textTheme.bodyMedium),
          ),
          Expanded(
            child: valid
                ? Slider(
                    value: value.clamp(min, max).toDouble(),
                    min: min.toDouble(),
                    max: max.toDouble(),
                    onChanged: (v) => onChanged(v.round()),
                  )
                : const SizedBox.shrink(),
          ),
          SizedBox(
            width: 48,
            child: Text(
              _EqPanelState._fmtBand(value),
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
