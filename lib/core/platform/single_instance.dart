/// A process-level guard against launching Spotilark twice on desktop.
///
/// Two instances would open the same drift SQLite database (`spotilark`), so
/// the second process is turned away before it touches the file. The lock is
/// an exclusive OS lock on a small side file, held for the whole lifetime of
/// the process: the handle is never closed while the app runs.
library;

import 'dart:io';

/// Thrown when another Spotilark process already holds the lock.
///
/// Callers treat this as "bring the existing window forward and quit", never
/// as a crash: losing the race is an expected, ordinary startup outcome.
class AlreadyRunningException implements Exception {
  AlreadyRunningException(this.path);

  /// The lock file owned by the other process.
  final String path;

  @override
  String toString() =>
      'AlreadyRunningException: another Spotilark process '
      'holds $path';
}

/// Holds an exclusive OS file lock for as long as the app is running.
///
/// The OS drops the lock when the process exits, however it exits, so a crash
/// never leaves a stale marker behind — the lock, not a marker, is the source
/// of truth for "is another process running?".
///
/// A small `<lock>.pid` sidecar records which process owns the lock. It is
/// used only to recognise a Flutter hot restart: hot restart re-runs `main()`
/// in the same process while the previous isolate's lock handle may still be
/// open, which would otherwise look like a second launch. The sidecar is never
/// used as a liveness check — the OS lock is.
class SingleInstanceGuard {
  SingleInstanceGuard._(this._handle);

  final RandomAccessFile _handle;
  bool _released = false;

  /// The sidecar that records the owning process id next to [lockFile].
  static File _pidFileFor(File lockFile) => File('${lockFile.path}.pid');

  /// Acquires an exclusive lock on [lockFile].
  ///
  /// Throws [AlreadyRunningException] when another process holds it. The
  /// returned guard keeps the file handle open; that open handle is what holds
  /// the lock, so callers must keep the guard alive for the app's lifetime.
  static Future<SingleInstanceGuard> acquire(File lockFile) async {
    final parent = lockFile.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }

    // Append mode creates the file when missing but never truncates it: the
    // loser of the lock race opens the same file, and must not wipe anything
    // the winner wrote.
    final handle = await lockFile.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive);
    } on FileSystemException {
      // The lock stays held until the handle is closed, so close before
      // reporting: a leaked handle would keep the OS lock alive and make the
      // next attempt fail for the wrong reason.
      await handle.close();
      throw AlreadyRunningException(lockFile.path);
    }

    // Record the owner so a hot restart can tell "same process" from "second
    // process". Best-effort: a failure here must not block startup.
    try {
      await _pidFileFor(lockFile).writeAsString('$pid');
    } catch (_) {}

    return SingleInstanceGuard._(handle);
  }

  /// Whether the already-held lock on [lockFile] belongs to this process.
  ///
  /// Call this only after [acquire] has thrown [AlreadyRunningException]: it
  /// distinguishes a Flutter hot restart (the same OS process re-running
  /// `main()` while the previous isolate's handle still holds the lock) from a
  /// genuine second launch. A hot restart should reuse the running instance,
  /// not exit.
  static Future<bool> isHeldByCurrentProcess(File lockFile) async {
    try {
      final text = await _pidFileFor(lockFile).readAsString();
      return int.tryParse(text.trim()) == pid;
    } catch (_) {
      return false;
    }
  }

  /// Releases the lock. Safe to call more than once.
  ///
  /// The first call unlocks and closes the handle; later calls do nothing, so
  /// shutdown paths may race (for example dispose plus an app-lifecycle hook)
  /// without tripping over a double close.
  Future<void> release() async {
    if (_released) return;
    _released = true;

    try {
      await _handle.unlock();
    } on FileSystemException {
      // The OS may already have dropped the lock; closing is still required.
    }
    await _handle.close();
  }
}
