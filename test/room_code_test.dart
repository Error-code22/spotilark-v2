/// Unit tests for RoomCode: alphabet, validation, grouping, rate limiting.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/room_code.dart';

void main() {
  group('RoomCode alphabet', () {
    test('contains no ambiguous characters (0/O/1/I/L)', () {
      for (final c in ['0', 'O', '1', 'I', 'L']) {
        expect(RoomCode.alphabet, isNot(contains(c)));
      }
    });

    test('is exactly 31 characters', () {
      expect(RoomCode.alphabet.length, 31);
    });

    test('all characters are unique', () {
      expect(RoomCode.alphabet.split('').toSet().length, 31);
    });
  });

  group('RoomCode generation', () {
    test('generate produces exactly 6 alphabet characters', () {
      final code = RoomCode(random: Random(42)).generate();
      expect(code.length, RoomCode.length);
      for (final c in code.split('')) {
        expect(RoomCode.alphabet, contains(c));
      }
    });

    test('generate is deterministic with a seeded Random', () {
      final a = RoomCode(random: Random(42)).generate();
      final b = RoomCode(random: Random(42)).generate();
      expect(a, b);
    });

    test('generate differs with different seeds', () {
      final a = RoomCode(random: Random(1)).generate();
      final b = RoomCode(random: Random(2)).generate();
      expect(a, isNot(b));
    });
  });

  group('RoomCode normalize', () {
    test('uppercases and strips spaces', () {
      final room = RoomCode();
      expect(room.normalize('k7m 2qx'), 'K7M2QX');
      expect(room.normalize('  k7m2qx  '), 'K7M2QX');
      expect(room.normalize('K7M2QX'), 'K7M2QX');
    });
  });

  group('RoomCode display grouping', () {
    test('groups 6 chars as ABC DEF', () {
      final room = RoomCode();
      expect(room.display('K7M2QX'), 'K7M 2QX');
      expect(room.display('k7m 2qx'), 'K7M 2QX');
      expect(room.display('k7m2qx'), 'K7M 2QX');
    });

    test('returns non-6-char input uppercased and ungrouped', () {
      final room = RoomCode();
      expect(room.display('K7M'), 'K7M');
      expect(room.display(''), '');
    });
  });

  group('RoomCode validation', () {
    test('accepts valid 6-char codes case-insensitively', () {
      final room = RoomCode();
      expect(room.isValid('K7M2QX'), isTrue);
      expect(room.isValid('k7m2qx'), isTrue);
      expect(room.isValid('ABCDEF'), isTrue);
      expect(room.isValid('234567'), isTrue);
    });

    test('rejects wrong length', () {
      final room = RoomCode();
      expect(room.isValid('K7M2Q'), isFalse);
      expect(room.isValid('K7M2QXY'), isFalse);
      expect(room.isValid(''), isFalse);
    });

    test('rejects ambiguous and out-of-alphabet characters', () {
      final room = RoomCode();
      expect(room.isValid('K7M2Q0'), isFalse); // 0 not in alphabet
      expect(room.isValid('K7M2QO'), isFalse); // O not in alphabet
      expect(room.isValid('K7M2Q1'), isFalse); // 1 not in alphabet
      expect(room.isValid('K7M2QI'), isFalse); // I not in alphabet
      expect(room.isValid('K7M2QL'), isFalse); // L not in alphabet
      expect(room.isValid('K7M 2QX'), isFalse); // space not in alphabet
    });
  });

  group('RoomCode rate limiting', () {
    late List<int> clockMs;
    late RoomCode code;

    setUp(() {
      clockMs = [1_700_000_000_000];
      code = RoomCode(
        now: () => DateTime.fromMillisecondsSinceEpoch(clockMs.first),
      );
    });

    test('not locked out after fewer than 5 wrong attempts', () {
      for (var i = 0; i < 4; i++) {
        expect(code.recordFailure('device-1'), isFalse);
      }
      expect(code.isLockedOut('device-1'), isFalse);
      expect(code.lockoutSecondsLeft('device-1'), 0);
    });

    test('locked out on the 5th wrong attempt within a minute', () {
      for (var i = 0; i < 5; i++) {
        final locked = code.recordFailure('device-1');
        if (i < 4) expect(locked, isFalse);
      }
      expect(code.isLockedOut('device-1'), isTrue);
      expect(code.lockoutSecondsLeft('device-1'), 30);
    });

    test('lockout expires after 30 seconds', () {
      for (var i = 0; i < 5; i++) {
        code.recordFailure('device-1');
      }
      expect(code.isLockedOut('device-1'), isTrue);

      // Advance clock 30 seconds: lockout just expired.
      clockMs[0] += 30 * 1000;
      expect(code.isLockedOut('device-1'), isFalse);
      expect(code.lockoutSecondsLeft('device-1'), 0);
    });

    test('lockout still active 29 seconds after the 5th attempt', () {
      for (var i = 0; i < 5; i++) {
        code.recordFailure('device-1');
      }
      clockMs[0] += 29 * 1000;
      expect(code.isLockedOut('device-1'), isTrue);
      expect(code.lockoutSecondsLeft('device-1'), 1);
    });

    test('old attempts fall out of the 1-minute window', () {
      // 5 attempts at t=0
      for (var i = 0; i < 5; i++) {
        code.recordFailure('device-1');
      }
      expect(code.isLockedOut('device-1'), isTrue);

      // Advance 61 seconds: the window expires, attempts pruned.
      clockMs[0] += 61 * 1000;
      expect(code.isLockedOut('device-1'), isFalse);
      expect(code.lockoutSecondsLeft('device-1'), 0);

      // Can attempt again.
      expect(code.recordFailure('device-1'), isFalse);
      expect(code.isLockedOut('device-1'), isFalse);
    });

    test('clearFailures after a successful join removes lockout', () {
      for (var i = 0; i < 5; i++) {
        code.recordFailure('device-1');
      }
      expect(code.isLockedOut('device-1'), isTrue);
      code.clearFailures('device-1');
      expect(code.isLockedOut('device-1'), isFalse);
    });

    test('rate limit is per device', () {
      for (var i = 0; i < 5; i++) {
        code.recordFailure('device-1');
      }
      expect(code.isLockedOut('device-1'), isTrue);
      expect(code.isLockedOut('device-2'), isFalse);
    });
  });
}
