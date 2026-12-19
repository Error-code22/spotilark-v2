// Deterministic per-track waveform shapes for the player UI.
//
// Every song gets its own stable bar pattern derived from a 32-bit FNV-1a
// hash of its track id and an xorshift32 PRNG. No `String.hashCode` or
// `dart:math` `Random` is used, so the same id yields the same waveform on
// every device, platform and run.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Minimum amplitude emitted by [waveformForTrack].
const double _kMinAmplitude = 0.08;

/// Maximum amplitude emitted by [waveformForTrack].
const double _kMaxAmplitude = 1.0;

/// Upper bound on cached waveforms (oldest entries are evicted first).
const int _kMaxCacheEntries = 64;

final Map<(String, int), List<double>> _waveformCache = {};

/// Returns a deterministic waveform for [trackId] with [count] bars.
///
/// The shape reads like an audio waveform rather than a flat line: spiky
/// fine-grained transients over a locally smoothed body, plus two slow
/// per-track swells so the song rises and falls across its length. The mix is
/// min/max normalized and contrast-shaped onto roughly `0.08..1.0` so every
/// track gets clear peaks and valleys. The same `(trackId, count)` always
/// returns the same values (and the same cached list instance).
///
/// Returns `const []` when [count] is zero or negative.
List<double> waveformForTrack(Object trackId, {int count = 96}) {
  if (count <= 0) return const [];
  final id = trackId.toString();
  final key = (id, count);
  final cached = _waveformCache[key];
  if (cached != null) return cached;

  final waveform = _computeWaveform(id, count);
  if (_waveformCache.length >= _kMaxCacheEntries) {
    _waveformCache.remove(_waveformCache.keys.first);
  }
  _waveformCache[key] = waveform;
  return waveform;
}

/// Riverpod view of [waveformForTrack] for shells that watch by track id.
final trackWaveformProvider = Provider.family<List<double>, String>(
  (ref, trackId) => waveformForTrack(trackId),
);

List<double> _computeWaveform(String id, int count) {
  var state = _fnv1a32(id);
  double nextUnit() {
    state = _xorshift32(state);
    // Top 24 bits as a double in [0, 1).
    return (state >>> 8) / 16777216.0;
  }

  // Fine spiky transients — the tall narrow peaks of a real waveform.
  final raw = List<double>.filled(count, 0.0);
  for (var i = 0; i < count; i++) {
    raw[i] = nextUnit();
  }

  // One light 3-tap [1, 2, 1] pass gives neighboring bars a local body
  // without flattening the transients the way repeated passes did.
  final smooth = List<double>.filled(count, 0.0);
  if (count > 1) {
    for (var i = 0; i < count; i++) {
      final prev = raw[i == 0 ? 0 : i - 1];
      final curr = raw[i];
      final following = raw[i == count - 1 ? count - 1 : i + 1];
      smooth[i] = 0.25 * prev + 0.5 * curr + 0.25 * following;
    }
  } else {
    smooth[0] = raw[0];
  }

  // Two slow swells seeded per track (verse/chorus-like rises and drops).
  final f1 = 0.75 + nextUnit() * 1.5;
  final f2 = 2.5 + nextUnit() * 2.5;
  final p1 = nextUnit() * math.pi * 2;
  final p2 = nextUnit() * math.pi * 2;

  final mix = List<double>.filled(count, 0.0);
  var lo = double.infinity;
  var hi = double.negativeInfinity;
  for (var i = 0; i < count; i++) {
    final t = count <= 1 ? 0.5 : i / (count - 1);
    final swell1 = (1 + math.sin(2 * math.pi * f1 * t + p1)) / 2;
    final swell2 = (1 + math.sin(2 * math.pi * f2 * t + p2)) / 2;
    final swell = 0.65 * swell1 + 0.35 * swell2;
    // Ends a little lower, fuller through the middle — but kept gentle so it
    // colours the shape instead of squashing the peaks.
    final envelope = 0.55 + 0.45 * math.sin(math.pi * t);
    final mixed =
        (0.55 * raw[i] + 0.27 * smooth[i] + 0.18 * swell) *
        (0.72 + 0.28 * envelope);
    mix[i] = mixed;
    if (mixed < lo) lo = mixed;
    if (mixed > hi) hi = mixed;
  }

  // Min/max normalize so each track uses the full height, then curve the
  // contrast: deep valleys, prominent peaks.
  final span = hi - lo;
  final result = List<double>.filled(count, _kMinAmplitude);
  for (var i = 0; i < count; i++) {
    final unit = span > 1e-9 ? (mix[i] - lo) / span : 0.5;
    final shaped = math.pow(unit, 1.15).toDouble();
    result[i] =
        (_kMinAmplitude + (_kMaxAmplitude - _kMinAmplitude) * shaped).clamp(
          _kMinAmplitude,
          _kMaxAmplitude,
        );
  }
  return List<double>.unmodifiable(result);
}

/// 32-bit FNV-1a over the UTF-16 code units of [value].
int _fnv1a32(String value) {
  var hash = 0x811c9dc5;
  for (var i = 0; i < value.length; i++) {
    hash ^= value.codeUnitAt(i) & 0xffff;
    hash = _mul32(hash, 0x01000193);
  }
  return hash;
}

/// `(a * b) mod 2^32`, splitting into 16-bit halves so intermediates stay
/// below 2^53 and produce identical results on VM and web runtimes.
int _mul32(int a, int b) {
  final aLo = a & 0xffff;
  final aHi = (a >>> 16) & 0xffff;
  final bLo = b & 0xffff;
  final bHi = (b >>> 16) & 0xffff;
  final lo = aLo * bLo;
  final mid = ((aLo * bHi + aHi * bLo) & 0xffff) << 16;
  return (lo + mid) & 0xffffffff;
}

/// One xorshift32 step, normalized to an unsigned 32-bit value.
int _xorshift32(int state) {
  var x = state & 0xffffffff;
  if (x == 0) x = 0x9e3779b9; // xorshift is stuck at zero.
  x ^= (x << 13) & 0xffffffff;
  x ^= x >>> 17;
  x ^= (x << 5) & 0xffffffff;
  return (x & 0xffffffff) >>> 0;
}
