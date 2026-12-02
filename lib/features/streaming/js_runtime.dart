/// Finds (and, when needed, installs) the JavaScript runtime yt-dlp needs.
///
/// yt-dlp 2026+ solves YouTube's player challenges in an external JS engine.
/// Only Deno is enabled by default; Spotilark prefers a QuickJS binary, then
/// Node/Deno that a power user already has on `PATH`.
///
/// Lookup is synchronous so it can run while building a command line. The
/// download lives in [ensureJsRuntime] because it is async and only runs when
/// nothing usable was found.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Downloads and verifies the QuickJS runtime. Imported deferred so the
/// desktop-only QuickJS code stays out of the Android compile path (R8 would
/// otherwise see references to jdk.dynalink/java.beans from transitive deps).
import 'quickjs_downloader.dart' deferred as quickjs_downloader;

/// Resolves `--js-runtimes` arguments for yt-dlp.
class JsRuntime {
  JsRuntime({required this.toolsDirectory, Map<String, String>? environment})
    : environment = environment ?? Platform.environment;

  /// `<app support>/tools`, where Spotilark keeps `qjs` and `yt-dlp`.
  final String toolsDirectory;

  final Map<String, String> environment;

  /// Overrides everything, mirroring `SPOTILARK_YTDLP`.
  static const overrideKey = 'SPOTILARK_QJS';

  String get executableName => Platform.isWindows ? 'qjs.exe' : 'qjs';

  /// QuickJS locations, highest priority first.
  Iterable<String> quickJsCandidates({String? ytDlpBinary}) sync* {
    final override = _env(overrideKey)?.trim();
    if (override != null && override.isNotEmpty) yield override;
    if (ytDlpBinary != null && _hasSeparator(ytDlpBinary)) {
      yield p.join(p.dirname(ytDlpBinary), executableName);
    }
    yield p.join(toolsDirectory, executableName);
    yield p.join(
      p.dirname(Platform.resolvedExecutable),
      'tools',
      executableName,
    );
  }

  /// The first QuickJS binary that exists, or null.
  String? quickJsPath({String? ytDlpBinary}) {
    for (final candidate in quickJsCandidates(ytDlpBinary: ytDlpBinary)) {
      if (_isFile(candidate)) return p.normalize(candidate);
    }
    return null;
  }

  /// `--js-runtimes` arguments, or empty when nothing is available.
  List<String> args({String? ytDlpBinary}) {
    final quickJs = quickJsPath(ytDlpBinary: ytDlpBinary);
    if (quickJs != null) return ['--js-runtimes', 'quickjs:$quickJs'];

    final node = _onPath('node');
    if (node != null) return ['--js-runtimes', 'node:$node'];

    final deno = _onPath('deno');
    if (deno != null) return ['--js-runtimes', 'deno:$deno'];

    return const <String>[];
  }

  String? _onPath(String name) {
    final raw = _env('PATH');
    if (raw == null || raw.isEmpty) return null;
    final separator = Platform.isWindows ? ';' : ':';
    final file = Platform.isWindows ? '$name.exe' : name;
    for (final entry in raw.split(separator)) {
      final directory = entry.trim();
      if (directory.isEmpty) continue;
      final candidate = p.join(directory, file);
      if (_isFile(candidate)) return candidate;
    }
    return null;
  }

  String? _env(String key) {
    final wanted = key.toLowerCase();
    for (final entry in environment.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  static bool _hasSeparator(String path) =>
      path.contains('/') || path.contains(r'\');

  static bool _isFile(String path) {
    try {
      return FileSystemEntity.isFileSync(path);
    } catch (_) {
      return false;
    }
  }
}

/// Installs QuickJS into [toolsDirectory] when no runtime is present, then
/// returns the resulting `--js-runtimes` arguments.
///
/// Returns an empty list when the download fails and no Node/Deno exists. The
/// caller then lets yt-dlp report the missing-runtime error instead of hiding
/// it. Pass [client] when the caller already owns one; otherwise a short-lived
/// client is created and closed.
Future<List<String>> ensureJsRuntime({
  required String toolsDirectory,
  String? ytDlpBinary,
  http.Client? client,
  Object? downloader, // Uses Object? to avoid deferred type in signature
  Duration timeout = const Duration(minutes: 3),
}) async {
  final existing = JsRuntime(
    toolsDirectory: toolsDirectory,
  ).args(ytDlpBinary: ytDlpBinary);
  if (existing.isNotEmpty) return existing;

  // Load deferred QuickJS library (desktop-only). On Android this code path
  // is never reached because YtDlpMediaExtractor is only instantiated on desktop.
  await quickjs_downloader.loadLibrary();

  final ownedClient = client == null;
  final httpClient = client ?? http.Client();
  // Use dynamic to avoid deferred type in cast/assignment.
  final resolved = (downloader as dynamic) ??
      quickjs_downloader.QuickJsDownloader(client: httpClient, timeout: timeout);
  try {
    await resolved.downloadTo(toolsDirectory);
  } catch (_) {
    // Fall through: the caller still gets whatever Node/Deno exists, and if
    // nothing does, yt-dlp surfaces the missing-runtime error.
  } finally {
    if (ownedClient) httpClient.close();
  }

  return JsRuntime(
    toolsDirectory: toolsDirectory,
  ).args(ytDlpBinary: ytDlpBinary);
}
