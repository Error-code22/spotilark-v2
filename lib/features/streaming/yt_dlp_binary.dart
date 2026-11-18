/// Where the desktop build finds the `yt-dlp` executable.
///
/// Resolution is deliberately synchronous and filesystem-only. It runs during
/// startup, and the app's promise is "open → music is there", so spawning
/// `yt-dlp --version` here would put a process launch on the cold-start path.
/// The version is probed separately, by the Tools screen, on demand.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// How a [YtDlpLocation] was found, in precedence order.
enum YtDlpSource {
  override('Chosen in Settings'),
  environment('Set by SPOTILARK_YTDLP'),
  managed('Downloaded by Spotilark'),
  application('Bundled with the app'),
  systemPath('Found on PATH');

  const YtDlpSource(this.label);

  /// Human-readable explanation, shown in the Tools screen.
  final String label;
}

/// A resolved `yt-dlp` executable.
class YtDlpLocation {
  const YtDlpLocation({required this.path, required this.source});

  /// Absolute path to the executable.
  final String path;

  /// Why this path won.
  final YtDlpSource source;

  @override
  String toString() => '$path (${source.label})';
}

/// Finds `yt-dlp` without starting a process.
///
/// Precedence: explicit override, `SPOTILARK_YTDLP`, the app-managed download,
/// a copy bundled next to the executable, then `PATH`. The managed copy beats
/// `PATH` because a user who pressed "Update" expects that binary to be used.
class YtDlpBinaryLocator {
  YtDlpBinaryLocator({
    required this.appDataDirectory,
    this.applicationDirectory,
    Map<String, String>? environment,
    String? operatingSystem,
  }) : environment = environment ?? Platform.environment,
       operatingSystem = operatingSystem ?? Platform.operatingSystem;

  /// App-data root (`<app support>`); the managed binary lives in `tools/`.
  final String appDataDirectory;

  /// Folder holding the app executable, when it is known.
  final String? applicationDirectory;

  final Map<String, String> environment;

  final String operatingSystem;

  static const _executable = 'yt-dlp';

  /// The folder name, inside app data, that holds the downloaded binary.
  static const toolsFolderName = 'tools';

  String get _fileName =>
      operatingSystem == 'windows' ? '$_executable.exe' : _executable;

  /// The app-managed binary path, whether or not it exists.
  String get managedPath =>
      p.join(appDataDirectory, toolsFolderName, _fileName);

  /// Returns the first usable binary, or null when none exists.
  YtDlpLocation? locate({String? overridePath}) {
    final override = overridePath?.trim();
    if (override != null && override.isNotEmpty) {
      final path = _normalise(override);
      if (_isFile(path)) {
        return YtDlpLocation(path: path, source: YtDlpSource.override);
      }
    }

    final fromEnvironment = _environmentValue('SPOTILARK_YTDLP')?.trim();
    if (fromEnvironment != null && fromEnvironment.isNotEmpty) {
      final path = _normalise(fromEnvironment);
      if (_isFile(path)) {
        return YtDlpLocation(path: path, source: YtDlpSource.environment);
      }
    }

    if (_isFile(managedPath)) {
      return YtDlpLocation(path: managedPath, source: YtDlpSource.managed);
    }

    final appDirectory = applicationDirectory;
    if (appDirectory != null && appDirectory.isNotEmpty) {
      final bundled = p.join(appDirectory, toolsFolderName, _fileName);
      if (_isFile(bundled)) {
        return YtDlpLocation(path: bundled, source: YtDlpSource.application);
      }
    }

    final onPath = _searchPath();
    if (onPath != null) {
      return YtDlpLocation(path: onPath, source: YtDlpSource.systemPath);
    }
    return null;
  }

  String? _searchPath() {
    final raw = _environmentValue('PATH');
    if (raw == null || raw.isEmpty) return null;
    final separator = operatingSystem == 'windows' ? ';' : ':';
    for (final entry in raw.split(separator)) {
      final directory = entry.trim();
      if (directory.isEmpty) continue;
      final candidate = p.join(directory, _fileName);
      if (_isFile(candidate)) return candidate;
    }
    return null;
  }

  String? _environmentValue(String key) {
    final wanted = key.toLowerCase();
    for (final entry in environment.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  String _normalise(String value) {
    var path = value.trim();
    if (path.length >= 2 && path.startsWith('"') && path.endsWith('"')) {
      path = path.substring(1, path.length - 1);
    }
    if (path == '~' || path.startsWith('~/') || path.startsWith('~\\')) {
      final home =
          _environmentValue('HOME') ?? _environmentValue('USERPROFILE');
      if (home != null && home.isNotEmpty) {
        path = p.join(home, path.substring(1));
      }
    }
    return p.normalize(path);
  }

  bool _isFile(String path) {
    try {
      return FileSystemEntity.isFileSync(path);
    } catch (_) {
      return false;
    }
  }
}

/// Runs `<binary> --version` and returns the first output line.
///
/// Kept out of startup: this spawns a process, and only the Tools screen and
/// a post-download check need the answer. Any failure is a null version —
/// "unknown" must never look like "broken".
Future<String?> probeYtDlpVersion(
  String binary, {
  Duration timeout = const Duration(seconds: 5),
  Future<ProcessResult> Function(String executable, List<String> arguments)?
  runner,
}) async {
  final run = runner ?? Process.run;
  try {
    final result = await run(binary, const ['--version']).timeout(timeout);
    if (result.exitCode != 0) return null;
    final text = '${result.stdout}'.trim();
    if (text.isEmpty) return null;
    return text.split(RegExp(r'\r?\n')).first.trim();
  } catch (_) {
    return null;
  }
}
