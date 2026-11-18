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
/// never leaves a stale marker behind — there is deliberately no PID-file
/// "is that process still alive?" check. The file itself stays empty on
/// purpose: Windows refuses reads of an exclusively locked file even from the
/// owning process, so any owner marker written here would be unreadable
/// exactly when someone wanted to read it.
class SingleInstanceGuard {
  SingleInstanceGuard._(this._handle);

  final RandomAccessFile _handle;
  bool _released = false;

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

    return SingleInstanceGuard._(handle);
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
