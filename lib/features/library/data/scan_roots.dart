/// The folders the desktop scanner walks.
///
/// Android needs none of this — MediaStore already knows where the music
/// lives. On Windows/Linux/macOS the scanner walks plain folders, so the
/// app has to know which ones: the platform's default music folder plus
/// whatever the user adds in Settings.
///
/// The list is persisted in `app_settings` (key `settings.library.scanRoots`)
/// as a JSON array of paths, so the user's choice survives restarts.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import 'library_scanner.dart';

/// The platform's default music folder(s).
///
/// Empty on Android/iOS (MediaStore owns that) and on any platform whose
/// home directory cannot be determined.
List<ScanRoot> defaultScanRoots() {
  if (Platform.isAndroid || Platform.isIOS) return const [];

  final roots = <ScanRoot>[];

  if (Platform.isWindows) {
    final home = Platform.environment['USERPROFILE'];
    if (home != null && home.trim().isNotEmpty) {
      roots.add(ScanRoot(path: p.join(home.trim(), 'Music'), label: 'Music'));
    }
    // OneDrive redirects "Music" for many accounts; scan it too when it is
    // a different folder.
    final oneDrive = Platform.environment['OneDrive'];
    if (oneDrive != null && oneDrive.trim().isNotEmpty) {
      final path = p.join(oneDrive.trim(), 'Music');
      if (!roots.any((root) => samePath(root.path, path))) {
        roots.add(ScanRoot(path: path, label: 'Music (OneDrive)'));
      }
    }
  } else if (Platform.isLinux) {
    roots.add(ScanRoot(path: xdgMusicDirectory(), label: 'Music'));
  } else if (Platform.isMacOS) {
    final home = Platform.environment['HOME'];
    if (home != null && home.trim().isNotEmpty) {
      roots.add(ScanRoot(path: p.join(home.trim(), 'Music'), label: 'Music'));
    }
  }

  return roots;
}

/// The XDG music directory on Linux.
///
/// `XDG_MUSIC_DIR` is normally not exported, so the `user-dirs.dirs` file is
/// read as well. Falls back to `~/Music`.
String xdgMusicDirectory() {
  final home = Platform.environment['HOME'] ?? '';
  final fromEnv = Platform.environment['XDG_MUSIC_DIR'];
  if (fromEnv != null && fromEnv.trim().isNotEmpty) {
    return _expandHome(fromEnv.trim(), home);
  }

  if (home.isNotEmpty) {
    try {
      final file = File(p.join(home, '.config', 'user-dirs.dirs'));
      if (file.existsSync()) {
        for (final line in file.readAsLinesSync()) {
          final match = RegExp(
            r'^XDG_MUSIC_DIR\s*=\s*"(.*)"\s*$',
          ).firstMatch(line.trim());
          if (match != null) {
            final value = match.group(1)!.trim();
            if (value.isNotEmpty) return _expandHome(value, home);
          }
        }
      }
    } catch (_) {
      // A broken user-dirs.dirs is not fatal — fall through to ~/Music.
    }
  }

  return home.isEmpty ? p.join('Music') : p.join(home, 'Music');
}

String _expandHome(String value, String home) {
  var result = value;
  if (result == r'$HOME' || result == '~') {
    result = home;
  } else if (result.startsWith(r'$HOME/')) {
    result = p.join(home, result.substring(6));
  } else if (result.startsWith('~/')) {
    result = p.join(home, result.substring(2));
  }
  return result;
}

/// True when two paths point at the same folder.
///
/// Windows paths are compared case-insensitively.
bool samePath(String a, String b) {
  final left = p.normalize(a);
  final right = p.normalize(b);
  if (Platform.isWindows) {
    return left.toLowerCase() == right.toLowerCase();
  }
  return left == right;
}

/// Normalises a user-typed folder path.
///
/// Returns null when the input cannot be a folder (empty, or a path that
/// does not exist). `~` is expanded to the home directory.
String? normalizeFolderPath(String input) {
  var value = input.trim();
  if (value.isEmpty) return null;
  // Strip the quotes a Windows user may paste from Explorer.
  if (value.length >= 2 &&
      ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.isEmpty) return null;

  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  if (value == '~') value = home;
  if (value.startsWith('~/') || value.startsWith(r'~\')) {
    value = p.join(home, value.substring(2));
  }

  if (!p.isAbsolute(value)) {
    value = p.join(Directory.current.path, value);
  }
  final normalized = p.normalize(value);
  try {
    if (!Directory(normalized).existsSync()) return null;
  } catch (_) {
    return null;
  }
  return normalized;
}

/// The folders the scanner walks, plus the user's edits to that list.
class ScanRootsController extends Notifier<List<ScanRoot>> {
  static const _key = 'settings.library.scanRoots';

  /// True once the user changed the list by hand.
  ///
  /// The restore from the database is asynchronous; without this flag a slow
  /// read could land AFTER the user added a folder and wipe their choice.
  bool _edited = false;

  @override
  List<ScanRoot> build() {
    _restore();
    return defaultScanRoots();
  }

  Future<void> _restore() async {
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      if (_edited) {
        // The user changed the list while the read was in flight — their
        // choice wins, and the merged list is what gets persisted.
        await _persist(state);
        return;
      }
      if (raw == null || raw.trim().isEmpty) {
        // First run: remember the platform defaults so the list stays
        // editable from then on.
        await _persist(state);
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final roots = <ScanRoot>[];
      for (final item in decoded) {
        if (item is String && item.trim().isNotEmpty) {
          roots.add(ScanRoot(path: item.trim()));
        }
      }
      if (roots.isNotEmpty) state = roots;
    } catch (_) {
      // Defaults stand.
    }
  }

  /// Adds a folder. Returns false when the path is not an existing folder
  /// or it is already in the list.
  Future<bool> add(String path) async {
    final normalized = normalizeFolderPath(path);
    if (normalized == null) return false;
    if (state.any((root) => samePath(root.path, normalized))) return false;
    _edited = true;
    state = [...state, ScanRoot(path: normalized)];
    await _persist(state);
    return true;
  }

  /// Removes a folder from the list.
  Future<void> remove(String path) async {
    final next = state
        .where((root) => !samePath(root.path, path))
        .toList(growable: false);
    if (next.length == state.length) return;
    _edited = true;
    state = next;
    await _persist(state);
  }

  /// Puts the platform defaults back.
  Future<void> resetToDefaults() async {
    _edited = true;
    state = defaultScanRoots();
    await _persist(state);
  }

  Future<void> _persist(List<ScanRoot> roots) async {
    try {
      await AppSettingsStore(
        ref.read(databaseProvider),
      ).set(_key, jsonEncode([for (final root in roots) root.path]));
    } catch (_) {
      // The in-memory list still applies for this session.
    }
  }
}

final scanRootsProvider = NotifierProvider<ScanRootsController, List<ScanRoot>>(
  ScanRootsController.new,
);
