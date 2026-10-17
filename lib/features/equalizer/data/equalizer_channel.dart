import 'package:flutter/services.dart';

/// Hardware snapshot of the audiofx stack — the reply shape of EVERY
/// `spotilark/equalizer` call (Kotlin returns a full re-read after each
/// mutation, so the client never replays optimistic state).
class EqHardwareInfo {
  const EqHardwareInfo({
    required this.supported,
    required this.enabled,
    required this.bandCount,
    required this.levelRange,
    required this.centerFreqs,
    required this.levels,
    required this.presetIndex,
    required this.presets,
    required this.bbSupported,
    required this.bbStrength,
    required this.vzSupported,
    required this.vzStrength,
    required this.preampSupported,
    required this.preampGain,
  });

  /// No session / channel unavailable: the panel's "not usable" state.
  static const unsupported = EqHardwareInfo(
    supported: false,
    enabled: false,
    bandCount: 0,
    levelRange: [0, 0],
    centerFreqs: [],
    levels: [],
    presetIndex: -1,
    presets: [],
    bbSupported: false,
    bbStrength: 0,
    vzSupported: false,
    vzStrength: 0,
    preampSupported: false,
    preampGain: 0,
  );

  /// The system Equalizer effect is attached and controllable.
  final bool supported;

  /// Master switch (`equalizer_button`).
  final bool enabled;

  final int bandCount;

  /// `[min, max]` achievable band level in millibels.
  final List<int> levelRange;

  /// Band centre frequencies in Hz (device-determined: 10 on the reference
  /// Samsung — 31 Hz … 16 kHz).
  final List<int> centerFreqs;

  /// Current per-band levels in mB (length == [bandCount]).
  final List<int> levels;

  /// Index into [presets], or -1 for custom/no preset.
  final int presetIndex;

  /// `Equalizer.getPresetNames()` — LIVE from the OEM (never a hardcoded
  /// resource list; see M6 design doc §1).
  final List<String> presets;

  final bool bbSupported;
  final int bbStrength;

  final bool vzSupported;
  final int vzStrength;

  final bool preampSupported;
  final int preampGain;

  int get minLevel => levelRange.isNotEmpty ? levelRange.first : -1500;
  int get maxLevel => levelRange.length > 1 ? levelRange.last : 1500;

  factory EqHardwareInfo.fromMap(Map<Object?, Object?> map) => EqHardwareInfo(
        supported: _b(map, 'supported'),
        enabled: _b(map, 'enabled'),
        bandCount: _i(map, 'bandCount'),
        levelRange: _ints(map, 'levelRange'),
        centerFreqs: _ints(map, 'centerFreqs'),
        levels: _ints(map, 'levels'),
        presetIndex: _i(map, 'presetIndex', -1),
        presets: _strings(map, 'presets'),
        bbSupported: _b(map, 'bbSupported'),
        bbStrength: _i(map, 'bbStrength'),
        vzSupported: _b(map, 'vzSupported'),
        vzStrength: _i(map, 'vzStrength'),
        preampSupported: _b(map, 'preampSupported'),
        preampGain: _i(map, 'preampGain'),
      );

  @override
  String toString() =>
      'EqHardwareInfo(supported: $supported, bands: $bandCount, '
      'levels: $levels, preset: $presetIndex)';
}

bool _b(Map<Object?, Object?> m, String k, [bool d = false]) =>
    m[k] is bool ? m[k] as bool : d;

int _i(Map<Object?, Object?> m, String k, [int d = 0]) =>
    m[k] is int ? m[k] as int : d;

List<int> _ints(Map<Object?, Object?> m, String k) =>
    m[k] is List ? (m[k] as List).whereType<num>().map((n) => n.toInt()).toList() : const [];

List<String> _strings(Map<Object?, Object?> m, String k) =>
    m[k] is List ? (m[k] as List).whereType<String>().toList() : const [];

/// Thin typed wrapper over the `spotilark/equalizer` MethodChannel
/// (MainActivity, M6). All mutators return the refreshed [EqHardwareInfo].
class EqualizerChannel {
  const EqualizerChannel();

  static const MethodChannel channel = MethodChannel('spotilark/equalizer');

  static EqHardwareInfo _read(Object? raw) =>
      EqHardwareInfo.fromMap(Map<Object?, Object?>.from(raw as Map));

  /// Creates (or re-targets) the effect stack on [sessionId] and reads state.
  Future<EqHardwareInfo> attach(int sessionId) async =>
      _read(await channel.invokeMethod('attach', sessionId));

  Future<EqHardwareInfo> setEnabled(bool enabled) async =>
      _read(await channel.invokeMethod('setEnabled', enabled));

  /// Applies ALL band levels at once (mB, index-aligned with centerFreqs).
  Future<EqHardwareInfo> setLevels(List<int> levelsMb) async =>
      _read(await channel.invokeMethod('setLevels', levelsMb));

  /// `usePreset(index)` — after this, levels reflect the OEM preset curve.
  Future<EqHardwareInfo> setPreset(int index) async =>
      _read(await channel.invokeMethod('setPreset', index));

  Future<EqHardwareInfo> setBassBoost(int strengthMb) async =>
      _read(await channel.invokeMethod('setBassBoost', strengthMb));

  Future<EqHardwareInfo> setVirtualizer(int strengthMb) async =>
      _read(await channel.invokeMethod('setVirtualizer', strengthMb));

  Future<EqHardwareInfo> setPreamp(int gainMb) async =>
      _read(await channel.invokeMethod('setPreamp', gainMb));

  Future<void> release() => channel.invokeMethod('release');
}
