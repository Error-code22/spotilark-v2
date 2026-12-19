/// Spotilark's local error logger.
///
/// Writes uncaught Dart errors, Flutter framework errors, and diagnostic
/// messages to an append-only file in the app data directory so users can
/// send them with a bug report instead of digging through Windows crash dumps.
///
/// Keep this file under 400 lines.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Path to the active log file, set by [installErrorLogger].
String? _logPath;

/// Rolling size cap: once the log exceeds this many bytes it is rotated
/// (kept as `.old1`, current file truncated). Keeps logs from growing
/// unboundedly on always-on desktop installs.
const int _logRotateBytes = 4 * 1024 * 1024; // 4 MB

/// Max tail lines attached to a feedback report. Keeps the Supabase payload
/// small while still being useful for debugging.
const int _maxLogTailLines = 200;

/// Installs the global error handlers. Call this once from [main] before
/// [runApp], after the app data directory is known but it works regardless.
///
/// [appDataDir] is the directory returned by
/// [getApplicationSupportDirectory]/[getApplicationDocumentsDirectory].
void installErrorLogger(String appDataDir) {
  final logDir = Directory(appDataDir);
  if (!logDir.existsSync()) {
    logDir.createSync(recursive: true);
  }
  _logPath = p.join(logDir.path, 'spotilark.log');

  _rotateIfNeeded();

  // 1. Uncaught Dart errors outside any zone.
  bool Function(Object, StackTrace)? previousOnError;
  previousOnError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    _writeEntry('UNCAUGHT', error, stack);
    // Chain to the previous handler so nothing is silently dropped.
    return previousOnError != null
        ? previousOnError(error, stack)
        : true;
  };

  // 2. Flutter framework (widget/build) errors.
  FlutterError.onError = (FlutterErrorDetails details) {
    _writeEntry('FLUTTER', details.exception, details.stack ?? StackTrace.empty);
    // Present the error in debug builds as before; release builds just log it.
    if (kDebugMode) {
      FlutterError.dumpErrorToConsole(details);
    }
  };

  // 3. Zoned async errors (catches errors inside Future.microtask, Timer, etc.).
  // Installed lazily by callers wrapping runApp in runZonedGuarded.
}

/// Writes a single entry to the log file. Never throws: logging must never
/// crash the app.
void _writeEntry(String level, Object error, StackTrace stack) {
  final path = _logPath;
  if (path == null) return;

  try {
    final now = DateTime.now().toUtc();
    final buffer = StringBuffer();
    buffer.writeln('--- ${now.toIso8601String()} [$level] ---');
    buffer.writeln(error.toString());
    final frames = stack.toString().split('\n');
    for (final frame in frames) {
      buffer.writeln(frame);
    }
    buffer.writeln();
    File(path).writeAsString(buffer.toString(), mode: FileMode.append);
    _rotateIfNeeded();
  } catch (_) {
    // Logging must not crash the app, ever.
  }
}

/// Truncates old entries and rotates when the file exceeds [_logRotateBytes].
void _rotateIfNeeded() {
  final path = _logPath;
  if (path == null) return;
  try {
    final file = File(path);
    if (!file.existsSync()) return;
    if (file.lengthSync() < _logRotateBytes) return;

    final oldPath = '$path.old1';
    if (File(oldPath).existsSync()) {
      File(oldPath).deleteSync();
    }
    file.renameSync(oldPath);
    // Start a fresh empty log so the newest session is what gets attached.
    file.writeAsStringSync('--- log rotated at ${DateTime.now().toUtc().toIso8601String()} ---\n\n');
  } catch (_) {
    // Best effort only.
  }
}

/// Returns the tail of the log file (up to [_maxLogTailLines] lines), or an
/// empty string when logging is not yet installed or the file is missing.
String readLogTail() {
  final path = _logPath;
  if (path == null) return '';
  try {
    final file = File(path);
    if (!file.existsSync()) return '';
    final lines = file.readAsLinesSync();
    if (lines.length <= _maxLogTailLines) return lines.join('\n');
    return lines.sublist(lines.length - _maxLogTailLines).join('\n');
  } catch (_) {
    return '';
  }
}

/// Clears the active log file. Used by "Clear logs" in settings.
Future<void> clearLogs() async {
  final path = _logPath;
  if (path == null) return;
  try {
    final file = File(path);
    if (await file.exists()) {
      await file.writeAsString('');
    }
  } catch (_) {
    // Best effort only.
  }
}

/// Returns the size of the active log file in bytes, or 0 if missing.
int logSizeBytes() {
  final path = _logPath;
  if (path == null) return 0;
  try {
    final file = File(path);
    if (file.existsSync()) return file.lengthSync();
  } catch (_) {
    // ignore
  }
  return 0;
}

/// A top-level zone handler for [runZonedGuarded]. Callers should wrap
/// [runApp] like this:
///
///   runZonedGuarded(() {
///     installErrorLogger(appData.path);
///     runApp(const SpotilarkApp());
///   }, (error, stack) => logError(error, stack));
void logError(Object error, StackTrace stack) {
  _writeEntry('UNCAUGHT_ZONE', error, stack);
}
