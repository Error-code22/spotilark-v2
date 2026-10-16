import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds the runtime [ThemeMode] (System / Light / Dark).
///
/// Uses a Riverpod [Notifier] — NOT a ChangeNotifier + notifyListeners.
/// See PLAN.md §2.4: the old app's 151 notifyListeners calls caused rebuild
/// storms. Here, only widgets watching this provider rebuild when it changes.
class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void set(ThemeMode mode) => state = mode;
  void toggle() =>
      state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
}

final themeModeProvider =
    NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);
