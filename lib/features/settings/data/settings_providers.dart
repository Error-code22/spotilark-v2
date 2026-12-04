// M8a — Settings-cluster providers: runtime accent + sleep timer.
//
// Both persist to the v4 `app_settings` kv table through [AppSettingsStore].
// Restore is fire-and-forget after build (M6 EQ pattern): a slow or failed
// read means defaults for a moment, never a crash.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../playback/data/playback_providers.dart';

// ── Accent (Lark §11.1 theme row; PLAN §1.1b accent is a runtime value) ─────

/// One selectable accent: a NAME plus its colour. Names persist, not hexes —
/// Lark's lesson: the palette may be re-branded later without breaking saved
/// preferences.
class AccentOption {
  const AccentOption(this.name, this.color);

  final String name;
  final Color color;
}

class Accents {
  /// Factory default (PLAN §1.1b): Lark's brand yellow.
  static const AccentOption factory = AccentOption(
    'Lark Yellow',
    Color(0xFFFFCD22),
  );

  static const AccentOption sky = AccentOption('Sky', Color(0xFF2196F3));
  static const AccentOption mint = AccentOption('Mint', Color(0xFF26A69A));
  static const AccentOption coral = AccentOption('Coral', Color(0xFFFF7043));
  static const AccentOption rose = AccentOption('Rose', Color(0xFFEC407A));
  static const AccentOption violet = AccentOption('Violet', Color(0xFF7E57C2));
  static const AccentOption crimson = AccentOption(
    'Crimson',
    Color(0xFFEF5350),
  );

  static const List<AccentOption> all = [
    factory,
    sky,
    mint,
    coral,
    rose,
    violet,
    crimson,
  ];

  static AccentOption byName(String? name) =>
      all.firstWhere((a) => a.name == name, orElse: () => factory);
}

/// The live accent, watched by `SpotilarkApp` and fed into `AppTheme`.
final accentProvider = NotifierProvider<AccentController, AccentOption>(
  AccentController.new,
);

class AccentController extends Notifier<AccentOption> {
  static const _key = 'settings.theme.accent';

  @override
  AccentOption build() {
    _restore();
    return Accents.factory;
  }

  Future<void> _restore() async {
    try {
      final name = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final accent = Accents.byName(name);
      if (accent.name != state.name) state = accent;
    } catch (_) {
      // Default stands.
    }
  }

  void set(AccentOption accent) {
    if (accent.name == state.name) return;
    state = accent;
    _persist(accent);
  }

  void _persist(AccentOption accent) {
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, accent.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

// ── Sleep timer (Lark §10; scheme key `sleep.timer`) ────────────────────────

/// Sleep-timer state. Persisted shape is `{deadlineUtcMs, endOfTrack}`;
/// `remainingMs` is derived each tick for the countdown row (`tv_time`).
class SleepTimerState {
  const SleepTimerState({
    this.deadlineUtcMs,
    this.endOfTrack = false,
    this.remainingMs = 0,
  });

  /// Deadline of a minute/hour countdown, epoch ms — null when off or
  /// end-of-track mode.
  final int? deadlineUtcMs;

  /// Lark-adjacent extra (predecessor parity): stop after the CURRENT track
  /// ends, detected as the next MediaItem starting.
  final bool endOfTrack;

  /// Milliseconds left on the countdown (0 when off).
  final int remainingMs;

  bool get active => endOfTrack || deadlineUtcMs != null;
  Duration get remaining => Duration(milliseconds: remainingMs);

  String get label {
    if (endOfTrack) return 'End of track';
    final total = (remainingMs ~/ 1000).clamp(0, 86399);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = h > 0 ? m.toString().padLeft(2, '0') : m.toString();
    return h > 0
        ? '$h:$mm:${s.toString().padLeft(2, '0')}'
        : '$m:${s.toString().padLeft(2, '0')}';
  }
}

final sleepTimerProvider =
    NotifierProvider<SleepTimerController, SleepTimerState>(
      SleepTimerController.new,
    );

class SleepTimerController extends Notifier<SleepTimerState> {
  static const _key = 'sleep.timer';

  Timer? _ticker;
  StreamSubscription<MediaItem?>? _mediaSub;
  String? _lastItemId;

  @override
  SleepTimerState build() {
    // Defensive: a rebuilt controller must not inherit a live ticker or
    // subscription from a previous incarnation (session-16 teardown lesson).
    _ticker?.cancel();
    _mediaSub?.cancel();
    _mediaSub = null;
    ref.onDispose(() {
      _ticker?.cancel();
      _mediaSub?.cancel();
    });
    _restore();
    return const SleepTimerState();
  }

  /// Arm a countdown (Lark §10 presets + custom).
  void setDuration(Duration duration) {
    if (duration <= Duration.zero) return cancel();
    _cancelTrackWatch();
    final deadline = DateTime.now().add(duration).millisecondsSinceEpoch;
    state = SleepTimerState(
      deadlineUtcMs: deadline,
      remainingMs: duration.inMilliseconds,
    );
    _startTicker();
    _persist();
  }

  /// Arm "pause when the current track ends" (no countdown).
  void setEndOfTrack() {
    _ticker?.cancel();
    _ticker = null;
    state = const SleepTimerState(endOfTrack: true);
    _watchForTrackEnd();
    _persist();
  }

  /// Turn the timer off (Lark §10 "Off" row).
  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    _cancelTrackWatch();
    state = const SleepTimerState();
    _persist();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final deadline = state.deadlineUtcMs;
    if (deadline == null) return cancel();
    // Wall clock is the authority (survives device sleep/doze), but never
    // tick UPWARD: the per-tick -1000ms bound keeps the countdown monotonic
    // and exact — and makes it deterministic under flutter_test's fake pump,
    // which fires timers without moving DateTime.now().
    var remaining = deadline - DateTime.now().millisecondsSinceEpoch;
    final byTick = state.remainingMs - 1000;
    if (byTick < remaining) remaining = byTick;
    if (remaining <= 0) return _fire();
    state = SleepTimerState(deadlineUtcMs: deadline, remainingMs: remaining);
  }

  /// Expiry (Lark: pause + AudioStopEvent): pause playback and clear.
  void _fire() {
    _ticker?.cancel();
    _ticker = null;
    _cancelTrackWatch();
    state = const SleepTimerState();
    _persist();
    try {
      ref.read(audioHandlerProvider).pause().catchError((_) {});
    } catch (_) {
      // No handler (tests / early boot) — state still cleared.
    }
  }

  /// Watches for the CURRENT track ending while [SleepTimerState.endOfTrack]
  /// is armed: the SUCCESSOR MediaItem starting = the watched track ended
  /// (auto-advance already began the next one — we pause it, Lark §10's
  /// pause-at-expiry semantics).
  ///
  /// Subscribes RAW to `PlaybackHandler.mediaItemStream`, deliberately NOT
  /// via `ref.listen(mediaItemProvider)`: Riverpod 3 pauses elements without
  /// active listeners, and this provider is keep-alive-but-unwatched outside
  /// the Settings screen — a provider-routed subscription would silently
  /// stop delivering exactly when nobody is looking (probe-verified M8a).
  /// Known approximation: a backward skip also counts as "ended" (no
  /// completion event without owning the handler's index stream).
  void _watchForTrackEnd() {
    _cancelTrackWatch();
    try {
      _mediaSub = ref
          .read(audioHandlerProvider)
          .mediaItemStream
          .listen(_onMediaItem);
    } catch (_) {
      // No handler yet (bare tests / pre-init) — the armed state stands.
    }
  }

  void _cancelTrackWatch() {
    _mediaSub?.cancel();
    _mediaSub = null;
    _lastItemId = null;
  }

  void _onMediaItem(MediaItem? item) {
    if (!state.endOfTrack) return;
    if (item == null) {
      // A stop clears the seed: whatever plays next only re-seeds.
      _lastItemId = null;
      return;
    }
    if (_lastItemId == null) {
      // First emission (the handler's subject replays the live id, a test
      // controller may not) = the track we armed on; only the NEXT fires.
      _lastItemId = item.id;
      return;
    }
    if (item.id != _lastItemId) _fire();
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['endOfTrack'] == true) {
        state = const SleepTimerState(endOfTrack: true);
        _watchForTrackEnd();
        return;
      }
      final deadline = map['deadlineUtcMs'];
      if (deadline is! int) return;
      final remaining = deadline - DateTime.now().millisecondsSinceEpoch;
      if (remaining <= 0) {
        // Passed while we were away — silently clear (Lark shows nothing).
        await AppSettingsStore(ref.read(databaseProvider)).delete(_key);
        return;
      }
      state = SleepTimerState(deadlineUtcMs: deadline, remainingMs: remaining);
      _startTicker();
    } catch (_) {
      // Off is the safe default.
    }
  }

  void _persist() {
    try {
      final store = AppSettingsStore(ref.read(databaseProvider));
      final s = state;
      if (!s.active) {
        store.delete(_key).catchError((_) {});
        return;
      }
      store
          .set(
            _key,
            jsonEncode({
              'deadlineUtcMs': s.deadlineUtcMs,
              'endOfTrack': s.endOfTrack,
            }),
          )
          .catchError((_) {});
    } catch (_) {
      // In-memory timer still applies for this session.
    }
  }
}

// ── About (session 26) ──────────────────────────────────────────────────────

/// Installed app identity for the About screen — a plain value so the UI never
/// touches PackageInfo directly and tests can override the provider.
class AppInfo {
  const AppInfo({
    required this.appName,
    required this.version,
    required this.buildNumber,
    required this.packageName,
  });

  final String appName;
  final String version;
  final String buildNumber;
  final String packageName;

  /// `1.0.0 (1)` — the installed manifest's versionName + versionCode.
  String get versionLabel =>
      buildNumber.isEmpty ? version : '$version ($buildNumber)';
}

/// Real APK manifest identity (package_info_plus), not a Dart copy of the
/// pubspec version. A missing plugin (widget tests / non-Android) returns
/// null and the About screen renders placeholders instead of crashing.
final appInfoProvider = FutureProvider<AppInfo?>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return AppInfo(
      appName: info.appName,
      version: info.version,
      buildNumber: info.buildNumber,
      packageName: info.packageName,
    );
  } catch (_) {
    return null;
  }
});

// ── Gapless / skip silence (v12) ───────────────────────────────────────────

/// Persisted gapless on/off. Wired to just_audio's setSkipSilence.
final gaplessProvider = NotifierProvider<GaplessController, bool>(
  GaplessController.new,
);

class GaplessController extends Notifier<bool> {
  static const _key = 'playback.gapless';

  @override
  bool build() {
    _restore();
    return false;
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      if (raw != null) state = raw == 'true';
    } catch (_) {
      // Default false.
    }
  }

  void set(bool enabled) {
    state = enabled;
    _persist(enabled);
    ref.read(audioHandlerProvider).setGaplessEnabled(enabled).catchError((_) {});
  }

  void _persist(bool enabled) {
    try {
      AppSettingsStore(ref.read(databaseProvider))
          .set(_key, enabled ? 'true' : 'false')
          .catchError((_) {});
    } catch (_) {}
  }
}

// ── Hidden files vault PIN (v12) ──────────────────────────────────────────

/// Persisted 4-digit PIN for unlocking hidden files. Empty = no PIN set.
final vaultPinProvider = NotifierProvider<VaultPinController, String?>(
  VaultPinController.new,
);

/// Encodes a plaintext PIN into a salted SHA-256 hash for storage.
///
/// Format: `v1$<saltHex>$<hashHex>` where:
/// - `salt` = 16 random bytes from [Random.secure()]
/// - `hash` = SHA-256(utf8(saltHex + pin))
/// Returns empty string if [pin] is null or empty.
String encodeVaultPin(String? pin) {
  if (pin == null || pin.isEmpty) return '';
  final random = Random.secure();
  final salt = List<int>.generate(16, (_) => random.nextInt(256));
  final saltHex = salt.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final hash = sha256.convert(utf8.encode(saltHex + pin));
  final hashHex = hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'v1\$$saltHex\$$hashHex';
}

/// Verifies a candidate PIN against a stored representation.
///
/// Returns true if:
/// - [stored] is null or empty (no PIN set)
/// - [stored] starts with `v1$` and the recomputed hash matches
/// - [stored] is a legacy plaintext value and equals [candidate] (best-effort
///   migration hint: caller should re-encode on success)
bool vaultPinMatches(String? stored, String candidate) {
  if (stored == null || stored.isEmpty) return true;
  if (stored.startsWith('v1\$')) {
    final parts = stored.split('\$');
    if (parts.length != 3) return false;
    final saltHex = parts[1];
    final expectedHash = parts[2];
    final hash = sha256.convert(utf8.encode(saltHex + candidate));
    final hashHex = hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return hashHex == expectedHash;
  }
  // Legacy plaintext: direct comparison.
  return stored == candidate;
}

class VaultPinController extends Notifier<String?> {
  static const _key = 'playback.vault_pin';

  @override
  String? build() {
    _restore();
    return null;
  }

  Future<void> _restore() async {
    try {
      final pin = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      state = pin;
    } catch (_) {
      state = null;
    }
  }

  /// Current stored PIN representation (opaque).
  ///
  /// Returns the persisted value which may be:
  /// - `null` or empty: no PIN set
  /// - `v1$<salt>$<hash>`: salted SHA-256 hash (current format)
  /// - legacy plaintext: the raw PIN (pre-migration)
  ///
  /// Do NOT treat this as the raw PIN. Use [verify] for PIN checks.
  String? get currentPin => state;

  /// Sets or clears the vault PIN. Empty string or null clears it.
  Future<void> setPin(String? pin) async {
    final encoded = encodeVaultPin(pin);
    state = encoded;
    await _persist(encoded);
  }

  /// Verifies [candidate] against the stored PIN. Returns true if no PIN is
  /// set (unlocked by default) or the candidate matches.
  ///
  /// If a legacy plaintext PIN is stored and matches, it is migrated to the
  /// hashed format (best-effort, fire-and-forget).
  Future<bool> verify(String candidate) async {
    final stored = state;
    if (stored == null || stored.isEmpty) return true;

    // Current hashed format.
    if (stored.startsWith('v1\$')) {
      return vaultPinMatches(stored, candidate);
    }

    // Legacy plaintext: direct compare, then migrate on success.
    if (stored == candidate) {
      // Best-effort migration to hashed format.
      final encoded = encodeVaultPin(candidate);
      state = encoded;
      await _persist(encoded);
      return true;
    }
    return false;
  }

  Future<void> _persist(String pin) async {
    try {
      await AppSettingsStore(ref.read(databaseProvider))
          .set(_key, pin)
          .catchError((_) {});
    } catch (_) {}
  }
}
