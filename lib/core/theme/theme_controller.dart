import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_settings_store.dart';
import '../db/database_provider.dart';

/// Holds the runtime [ThemeMode] (System / Light / Dark).
///
/// Uses a Riverpod [Notifier] — NOT a ChangeNotifier + notifyListeners.
/// See PLAN.md §2.4: the old app's 151 notifyListeners calls caused rebuild
/// storms. Here, only widgets watching this provider rebuild when it changes.
///
/// Persisted to `app_settings` since M8a (key `settings.theme.mode`); restore
/// is fire-and-forget — a failed read leaves the default (M6 EQ pattern).
class ThemeModeController extends Notifier<ThemeMode> {
  static const _key = 'settings.theme.mode';

  @override
  ThemeMode build() {
    _restore();
    return ThemeMode.system;
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final mode = switch (raw) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => null,
      };
      if (mode != null && mode != state) state = mode;
    } catch (_) {
      // Default stands.
    }
  }

  void set(ThemeMode mode) {
    state = mode;
    _persist(mode);
  }

  void toggle() =>
      set(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);

  void _persist(ThemeMode mode) {
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, mode.name).catchError((_) {});
    } catch (_) {
      // In-memory choice still applies for this session.
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

/// App-wide font scale (90%–120%). Restored once by the app root, not from
/// [build], so render-only widget tests never touch the database.
class FontScaleController extends Notifier<double> {
  static const _key = 'settings.theme.fontScale';

  /// Must stay in sync with the segmented control; an arbitrary value would
  /// leave it with no selected segment (and a framework assertion).
  static const presets = <double>[0.9, 1.0, 1.1, 1.2];

  var _restored = false;

  @override
  double build() => 1.0;

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      final scale = double.tryParse(raw ?? '');
      if (scale != null && scale >= 0.85 && scale <= 1.25) {
        state = _nearestPreset(scale);
      }
    } catch (_) {
      // 100% stands.
    }
  }

  void set(double scale) {
    final next = _nearestPreset(scale);
    state = next;
    try {
      AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, next.toString()).catchError((_) {});
    } catch (_) {
      // Session-only when storage is unavailable.
    }
  }

  static double _nearestPreset(double value) {
    var best = presets.first;
    for (final preset in presets.skip(1)) {
      if ((preset - value).abs() < (best - value).abs()) best = preset;
    }
    return best;
  }
}

final fontScaleProvider = NotifierProvider<FontScaleController, double>(
  FontScaleController.new,
);

/// Optional photo behind the expanded player. Stored as an app-private file
/// path chosen through the existing SAF image copier. Null = plain theme
/// surface.
class PlayerWallpaperController extends Notifier<String?> {
  static const _key = 'settings.theme.wallpaper';
  var _restored = false;

  @override
  String? build() => null;

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      if (raw != null && raw.isNotEmpty && File(raw).existsSync()) {
        state = raw;
      }
    } catch (_) {
      // No wallpaper stands.
    }
  }

  void set(String? path) {
    state = (path == null || path.isEmpty) ? null : path;
    try {
      final store = AppSettingsStore(ref.read(databaseProvider));
      if (state == null) {
        store.delete(_key).catchError((_) {});
      } else {
        store.set(_key, state!).catchError((_) {});
      }
    } catch (_) {
      // Session-only when storage is unavailable.
    }
  }
}

final playerWallpaperProvider =
    NotifierProvider<PlayerWallpaperController, String?>(
      PlayerWallpaperController.new,
    );
