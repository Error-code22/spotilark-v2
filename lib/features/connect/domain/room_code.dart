/// Room codes: 6 characters from an unambiguous alphabet.
///
/// Codes are case-insensitive on entry, displayed grouped as `K7M 2QX`, and
/// generation is driven by an injectable [Random] so tests are deterministic.
///
/// The same instance also tracks join failures per device and enforces the
/// join rate limit: 5 wrong codes per minute per device, then a 30 s lockout.
///
/// Pure Dart: no Flutter, no sockets, no clock except the injectable [now].
library;

import 'dart:math';

/// A 6-character live-room join code.
class RoomCode {
  /// The unambiguous 31-character alphabet (no 0/O/1/I/L).
  static const String alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  /// Exactly 6 characters.
  static const int length = 6;

  /// Max wrong attempts per minute per device before lockout.
  static const int maxWrongAttempts = 5;

  /// Lockout duration after [maxWrongAttempts] wrong codes in a minute.
  static const Duration lockoutDuration = Duration(seconds: 30);

  /// Rate-limit window for counting wrong attempts.
  static const Duration attemptWindow = Duration(minutes: 1);

  /// Validation pattern: exactly 6 alphabet characters, case-insensitive.
  static final RegExp _pattern = RegExp(
    r'^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$',
    caseSensitive: false,
  );

  /// Clock used for rate-limit windows and lockout expiry.
  final DateTime Function() now;

  /// Source of randomness for [generate]. Defaults to `Random.secure()`.
  final Random random;

  RoomCode({DateTime Function()? now, Random? random})
    : now = now ?? DateTime.now,
      random = random ?? Random.secure();

  /// Generates a new 6-character code from the alphabet.
  String generate() {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(alphabet[random.nextInt(alphabet.length)]);
    }
    return buffer.toString();
  }

  /// Normalises [raw] for comparison: uppercase, spaces removed.
  String normalize(String raw) => raw.replaceAll(' ', '').toUpperCase();

  /// Groups [code] for display: `ABCDEF` → `ABC DEF`.
  ///
  /// Returns [code] unchanged (uppercased, spaces stripped) when it is not
  /// exactly [length] characters.
  String display(String code) {
    final normalized = normalize(code);
    if (normalized.length != length) return normalized;
    return '${normalized.substring(0, 3)} ${normalized.substring(3, 6)}';
  }

  /// Whether [raw] is a valid 6-character code (case-insensitive).
  bool isValid(String raw) => _pattern.hasMatch(raw);

  // ── Rate limiting ──

  /// Records a failed join attempt for [deviceId] and returns whether the
  /// device is now locked out.
  ///
  /// A device is locked out once [maxWrongAttempts] wrong codes have been
  /// recorded within [attemptWindow]; the lockout lasts [lockoutDuration]
  /// measured from the oldest attempt still in the window.
  bool recordFailure(String deviceId) {
    _prune(deviceId);
    final time = now();
    final attempts = <DateTime>[...?_attempts[deviceId], time];
    _attempts[deviceId] = attempts;
    return _isLockedOutLocked(attempts, time);
  }

  /// Whether [deviceId] is currently locked out.
  bool isLockedOut(String deviceId) {
    _prune(deviceId);
    final attempts = _attempts[deviceId];
    if (attempts == null || attempts.isEmpty) return false;
    return _isLockedOutLocked(attempts, now());
  }

  /// Seconds remaining in the lockout for [deviceId], or 0 when not locked out.
  int lockoutSecondsLeft(String deviceId) {
    _prune(deviceId);
    final attempts = _attempts[deviceId];
    if (attempts == null || attempts.isEmpty) return 0;
    final time = now();
    if (!_isLockedOutLocked(attempts, time)) return 0;
    final oldest = attempts.first;
    final unlockAt = oldest.add(lockoutDuration);
    return unlockAt
        .difference(time)
        .inSeconds
        .clamp(0, lockoutDuration.inSeconds);
  }

  /// Clears the failure history for [deviceId] (called after a successful join).
  void clearFailures(String deviceId) {
    _attempts.remove(deviceId);
  }

  void _prune(String deviceId) {
    final attempts = _attempts[deviceId];
    if (attempts == null) return;
    final windowStart = now().subtract(attemptWindow);
    attempts.removeWhere((t) => t.isBefore(windowStart));
    if (attempts.isEmpty) {
      _attempts.remove(deviceId);
    }
  }

  static bool _isLockedOutLocked(List<DateTime> attempts, DateTime now) {
    if (attempts.length < maxWrongAttempts) return false;
    // Sorted ascending; the oldest attempt still in the window anchors the lockout.
    final oldest = attempts.first;
    return now.isBefore(oldest.add(lockoutDuration));
  }

  final Map<String, List<DateTime>> _attempts = <String, List<DateTime>>{};
}
