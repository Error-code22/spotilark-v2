/// The desktop single-instance guard: lock once, fail the second launch.
///
/// The tests use real files in a throwaway temp directory — the guard's whole
/// job is OS behaviour, so faking the filesystem would prove nothing.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/platform/single_instance.dart';

void main() {
  late Directory tmp;
  late File lockFile;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('single_instance_test');
    lockFile = File('${tmp.path}${Platform.pathSeparator}spotilark.lock');
  });

  tearDown(() {
    if (tmp.existsSync()) {
      tmp.deleteSync(recursive: true);
    }
  });

  test('acquire creates the lock file', () async {
    final guard = await SingleInstanceGuard.acquire(lockFile);
    addTearDown(guard.release);

    expect(lockFile.existsSync(), isTrue);
    // Nothing is written and nothing is read while the lock is held: Windows
    // refuses reads of an exclusively locked file even by its owner, so the OS
    // lock — not a marker — is the source of truth.
  });

  test('release allows the next acquire to succeed', () async {
    final first = await SingleInstanceGuard.acquire(lockFile);
    await first.release();

    final second = await SingleInstanceGuard.acquire(lockFile);
    addTearDown(second.release);

    expect(lockFile.existsSync(), isTrue);
  });

  test('release is idempotent', () async {
    final guard = await SingleInstanceGuard.acquire(lockFile);

    await guard.release();
    await guard.release();
  });

  test(
    'a second acquire fails while the first guard is alive',
    () async {
      final guard = await SingleInstanceGuard.acquire(lockFile);
      addTearDown(guard.release);

      await expectLater(
        SingleInstanceGuard.acquire(lockFile),
        throwsA(isA<AlreadyRunningException>()),
      );
    },
    // POSIX advisory locks belong to the process, not to the handle, so a
    // second handle opened by this same test process may legitimately take
    // the lock on Linux/macOS. Only Windows locks per handle, so only there
    // can the exclusion be observed from inside one test process. Real
    // double launches are separate processes and are guarded everywhere.
    skip: Platform.isWindows ? null : 'POSIX advisory locks are per-process',
  );

  test('the owning process is recognised from the pid sidecar', () async {
    final guard = await SingleInstanceGuard.acquire(lockFile);
    addTearDown(guard.release);

    // A hot restart re-runs main() in the same process; the sidecar lets it
    // tell that the held lock belongs to itself rather than another launch.
    expect(
      await SingleInstanceGuard.isHeldByCurrentProcess(lockFile),
      isTrue,
    );
  });

  test('a missing pid sidecar is not treated as our own process', () async {
    final guard = await SingleInstanceGuard.acquire(lockFile);
    addTearDown(guard.release);

    File('${lockFile.path}.pid').deleteSync();

    expect(
      await SingleInstanceGuard.isHeldByCurrentProcess(lockFile),
      isFalse,
    );
  });
}
