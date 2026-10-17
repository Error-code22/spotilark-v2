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
