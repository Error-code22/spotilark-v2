import 'dart:convert';
import 'dart:io' show Platform;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../../playback/data/playback_providers.dart';
import 'equalizer_channel.dart';

/// Android audio session the effects attach to (null until ExoPlayer reports
/// one). Rebuilt on every id change — the controller re-attaches from this.
final eqSessionIdProvider = StreamProvider<int?>(
  (ref) => ref.watch(audioHandlerProvider).androidAudioSessionIdStream,
);

final equalizerChannelProvider = Provider<EqualizerChannel>(
  (ref) => const EqualizerChannel(),
);

/// Settings row key for the persisted EQ config (schema v4 `app_settings`).
const eqConfigSettingsKey = 'eq_config';

/// The EQ configuration the user expects to survive restarts. Re-applied
/// wholesale on every attach (session ids churn on player restarts and route
/// changes).
///
/// [presetIndex] is display state only: [levels] is the source of truth
/// (restoring levels covers preset curves without `usePreset` racing them).
@immutable
class EqConfig {
  const EqConfig({
    this.enabled = false,
    this.levels = const [],
    this.presetIndex = -1,
    this.bbStrength = 0,
    this.vzStrength = 0,
    this.preampGain = 0,
  });

  final bool enabled;
  final List<int> levels;
  final int presetIndex;
  final int bbStrength;
  final int vzStrength;
  final int preampGain;

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'levels': levels,
        'presetIndex': presetIndex,
        'bbStrength': bbStrength,
        'vzStrength': vzStrength,
        'preampGain': preampGain,
      };

  static EqConfig fromJson(Map<String, Object?> json) => EqConfig(
        enabled: json['enabled'] == true,
        levels: json['levels'] is List
            ? (json['levels'] as List)
                .whereType<num>()
                .map((n) => n.toInt())
                .toList()
            : const [],
        presetIndex: json['presetIndex'] is int
            ? json['presetIndex'] as int
            : -1,
        bbStrength: json['bbStrength'] is int ? json['bbStrength'] as int : 0,
        vzStrength: json['vzStrength'] is int ? json['vzStrength'] as int : 0,
        preampGain: json['preampGain'] is int ? json['preampGain'] as int : 0,
      );

  /// Corrupt rows must never break the player — fall back to defaults.
  static EqConfig decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return fromJson(
          Map<String, Object?>.fromEntries(
            decoded.entries.map((e) => MapEntry(e.key.toString(), e.value)),
          ),
        );
      }
    } catch (_) {
      // fall through to defaults
    }
    return const EqConfig();
  }
}

/// Owns the attach lifecycle: watches [eqSessionIdProvider], attaches the
/// effect stack on session (re)appearance, restores the persisted config, and
/// routes every user edit through the channel then to the settings row.
///
/// State semantics:
///   - `EqHardwareInfo.unsupported` = platform doesn't support EQ (non-Android).
///   - `null` = no audio session yet (player never started on Android) —
///     the panel says "play something first".
///   - `EqHardwareInfo` = last hardware snapshot, whose flags drive which
///     controls are usable.
/// Whether this platform has the Android audiofx equalizer stack.
/// Overridable in tests: the test VM is not Android.
final eqPlatformSupportedProvider = Provider<bool>(
  (ref) => !kIsWeb && Platform.isAndroid,
);

class EqController extends AsyncNotifier<EqHardwareInfo?> {
  int? _attachedSession;

  @override
  Future<EqHardwareInfo?> build() async {
    // The equalizer effect stack is Android-only (audiofx via Kotlin channel).
    // On other platforms, return the unsupported sentinel so the panel shows
    // an honest "not available" message instead of "start playing".
    if (!ref.read(eqPlatformSupportedProvider)) {
      return EqHardwareInfo.unsupported;
    }

    final session = ref.watch(eqSessionIdProvider).value;

    if (session == null) {
      if (_attachedSession != null) {
        _attachedSession = null;
        try {
          await ref.read(equalizerChannelProvider).release();
        } catch (_) {
          // Channel already gone (engine teardown) — nothing to release.
        }
      }
      return null;
    }

    // Same session and already live: keep the current snapshot (this rebuild
    // was triggered by something else, e.g. a Ref lifecycle refresh).
    if (_attachedSession == session && state.value != null) {
      return state.value;
    }

    final channel = ref.read(equalizerChannelProvider);
    var info = await channel.attach(session);
    info = await _restore(info, channel);
    _attachedSession = session;
    return info;
  }

  /// Applies the persisted config to freshly attached hardware. Each setter
  /// returns the authoritative re-read, so [current] tracks reality even when
  /// an OEM refuses a write silently.
  Future<EqHardwareInfo> _restore(
    EqHardwareInfo info,
    EqualizerChannel channel,
  ) async {
    final config = await _loadConfig();
    if (config == null) return info;

    var current = info;
    try {
      if (config.enabled != current.enabled) {
        current = await channel.setEnabled(config.enabled);
      }
      if (config.levels.isNotEmpty &&
          config.levels.length == current.bandCount &&
          !listEquals(config.levels, current.levels)) {
        current = await channel.setLevels(config.levels);
      }
      if (config.bbStrength != current.bbStrength && current.bbSupported) {
        current = await channel.setBassBoost(config.bbStrength);
      }
      if (config.vzStrength != current.vzStrength && current.vzSupported) {
        current = await channel.setVirtualizer(config.vzStrength);
      }
      if (config.preampGain != current.preampGain && current.preampSupported) {
        current = await channel.setPreamp(config.preampGain);
      }
    } on PlatformException catch (e) {
      // Restore is best-effort: a refusing effect leaves the hardware
      // snapshot as-is rather than failing the whole attach.
      debugPrint('EQ config restore failed: ${e.message}');
    }
    return current;
  }

  Future<void> setEnabled(bool enabled) =>
      _mutate((c) => c.setEnabled(enabled));

  /// Edits one band by sending the full level list (the channel applies all
  /// bands atomically from the client's point of view).
  Future<void> setBandLevel(int band, int levelMb) async {
    final current = state.value;
    if (current == null || band < 0 || band >= current.levels.length) return;
    final levels = List<int>.from(current.levels)..[band] = levelMb;
    await _mutate((c) => c.setLevels(levels));
  }

  Future<void> setPreset(int index) => _mutate((c) => c.setPreset(index));

  Future<void> setBassBoost(int strengthMb) =>
      _mutate((c) => c.setBassBoost(strengthMb));

  Future<void> setVirtualizer(int strengthMb) =>
      _mutate((c) => c.setVirtualizer(strengthMb));

  Future<void> setPreamp(int gainMb) =>
      _mutate((c) => c.setPreamp(gainMb));

  /// Channel round-trip → commit snapshot → persist. On a channel error the
  /// previous snapshot stays (no optimistic UI lies); the panel keeps working.
  Future<void> _mutate(
    Future<EqHardwareInfo> Function(EqualizerChannel channel) run,
  ) async {
    final channel = ref.read(equalizerChannelProvider);
    if (state.value == null) return;
    try {
      final info = await run(channel);
      state = AsyncData(info);
      await _persist(info);
    } on PlatformException catch (e) {
      debugPrint('EQ mutation failed: ${e.message}');
    }
  }

  Future<EqConfig?> _loadConfig() async {
    try {
      final db = ref.read(databaseProvider);
      final row = await (db.select(db.appSettings)
            ..where((s) => s.key.equals(eqConfigSettingsKey)))
          .getSingleOrNull();
      if (row == null) return null;
      return EqConfig.decode(row.value);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persist(EqHardwareInfo info) async {
    try {
      final db = ref.read(databaseProvider);
      final config = EqConfig(
        enabled: info.enabled,
        levels: info.levels,
        presetIndex: info.presetIndex,
        bbStrength: info.bbStrength,
        vzStrength: info.vzStrength,
        preampGain: info.preampGain,
      );
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(AppSettingsCompanion(
            key: Value(eqConfigSettingsKey),
            value: Value(jsonEncode(config.toJson())),
          ));
    } catch (_) {
      // Persistence is a convenience; a failed write must never undo audio.
    }
  }
}

final eqControllerProvider = AsyncNotifierProvider<EqController,
    EqHardwareInfo?>(EqController.new);
