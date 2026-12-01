/// Microphone capture for the Identify feature (M11 R2, phone side).
///
/// Returns raw PCM16 mono 16 kHz samples — **no WAV header**. The host adds
/// the WAV header, so audio is never written to disk on the phone.
library;

import 'package:flutter/services.dart';

abstract class MicRecorder {
  /// Captures audio for up to [max] (hard-capped to 10 s on the platform
  /// whatever Dart asks for) and returns the PCM bytes, or [null] when
  /// permission is denied or nothing was captured.
  ///
  /// Unexpected platform failures surface as a typed [PlatformException];
  /// permission denial is reported as [null] so callers can gate on
  /// [isAvailable] first.
  Future<Uint8List?> record({Duration max = const Duration(seconds: 10)});

  /// Whether a capture can be started right now (mic present / permission
  /// granted). Platform-side mirror of MainActivity's `isAvailable`.
  Future<bool> isAvailable();
}

/// `MicRecorder` over `spotilark/identify_mic` (MainActivity, Android).
///
/// `start` returns the captured PCM bytes, `result.error("permission", …)`
/// when RECORD_AUDIO is denied, `result.error("busy", …)` while a capture is
/// in flight, and `result.error("capture_failed", …)` on unexpected platform
/// failures. Permission denial and empty audio map to [null]; everything else
/// propagates as a typed [PlatformException].
class MethodChannelMicRecorder implements MicRecorder {
  /// Creates a recorder on [channel]. The name must match MainActivity's
  /// `identifyMicChannelName`.
  MethodChannelMicRecorder([
    this._channel = const MethodChannel('spotilark/identify_mic'),
  ]);

  final MethodChannel _channel;

  /// Hard platform cap: never capture more than this, whatever Dart asks for.
  static const int _maxSeconds = 10;

  @override
  Future<Uint8List?> record({
    Duration max = const Duration(seconds: 10),
  }) async {
    final maxSeconds = max.inSeconds.clamp(1, _maxSeconds);
    try {
      final bytes = await _channel.invokeMethod<Uint8List>(
        'start',
        <String, Object?>{'maxSeconds': maxSeconds},
      );
      if (bytes == null || bytes.isEmpty) return null;
      return bytes;
    } on PlatformException catch (e) {
      if (e.code == 'permission') return null;
      rethrow; // unexpected platform failure — typed error propagates
    }
  }

  @override
  Future<bool> isAvailable() async =>
      await _channel.invokeMethod<bool>('isAvailable') ?? false;
}

/// Scripted [MicRecorder] for tests.
///
/// Configurable [bytes] (null simulates permission denial / empty capture),
/// optional [shouldThrow], and records every [max] argument passed to [record]
/// along with a call count.
class FakeMicRecorder extends MicRecorder {
  FakeMicRecorder({this.bytes, this.shouldThrow, this.delay = Duration.zero});

  /// Configured result. Null simulates permission denial / empty capture.
  Uint8List? bytes;

  /// When set, [record] fails with this instead of returning [bytes].
  Object? shouldThrow;

  /// How long a capture takes. Zero returns immediately (most tests); a real
  /// capture takes up to ten seconds, which the elapsed ticker test needs.
  Duration delay;

  /// The [max] argument of every [record] call, in order.
  final List<Duration> maxes = <Duration>[];

  /// Number of [record] calls so far.
  int get callCount => maxes.length;

  @override
  Future<Uint8List?> record({
    Duration max = const Duration(seconds: 10),
  }) async {
    maxes.add(max);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    if (shouldThrow != null) {
      throw shouldThrow!;
    }
    return bytes;
  }

  @override
  Future<bool> isAvailable() async => bytes != null;
}
