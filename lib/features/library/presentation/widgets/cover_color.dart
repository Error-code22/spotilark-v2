// Cover color extraction — dominant color from album art bytes.
// Uses dart:ui image decoding (no external dependencies).
//
// The dominant color tints the player background and the mini-player pill so
// the UI picks up the colors of the playing cover art (like Lark Player and
// Namida do). Everything here is local: no network, no package, no telemetry.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/art_cache.dart';

/// In-memory cache of extracted cover colors, keyed by albumId.
/// Oldest entries are dropped past 100 albums.
final _coverColorCache = <int, Color>{};

void _evictColorCache() {
  while (_coverColorCache.length > 100) {
    _coverColorCache.remove(_coverColorCache.keys.first);
  }
}

/// One quantised color bucket: pixel count plus channel sums.
class _Bucket {
  int count = 0;
  double weight = 0;
  int r = 0;
  int g = 0;
  int b = 0;
}

/// Width used to decode a small copy of cover art for colour extraction:
/// dominant colour buckets are 4-bit/channel and sampled on a grid, so a
/// 96px decode is plenty and avoids decoding/toByteData-ing a full 1400px
/// cover (~7.8 MB) just to pick a tint.
const int _colorDecodeWidth = 96;

/// Extracts a dominant color from cover art [bytes] (JPEG or PNG).
///
/// Pixels are sampled on a grid and grouped into 4-bit-per-channel buckets,
/// weighting colorful pixels higher. The heaviest bucket wins and its average
/// becomes the color. Near-black, near-white and transparent pixels are
/// ignored. Returns null when the image cannot be decoded or has no pixels
/// worth using.
Future<Color?> extractDominantColor(Uint8List bytes) async {
  ui.Image? image;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecFromBuffer(
      buffer,
      targetWidth: _colorDecodeWidth,
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    codec.dispose();

    final width = image.width;
    final height = image.height;
    if (width == 0 || height == 0) return null;

    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;

    // Grid step tuned so big covers do not cost more than small ones: about
    // 10k samples at most, never finer than 2px.
    final step = (width > height ? width : height) ~/ 100;
    final gap = step < 2 ? 2 : step;

    final buckets = <int, _Bucket>{};
    int allR = 0, allG = 0, allB = 0, allCount = 0;

    for (var y = 0; y < height; y += gap) {
      for (var x = 0; x < width; x += gap) {
        final o = (y * width + x) * 4;
        if (data.getUint8(o + 3) < 128) continue; // transparent
        final r = data.getUint8(o);
        final g = data.getUint8(o + 1);
        final b = data.getUint8(o + 2);

        allR += r;
        allG += g;
        allB += b;
        allCount++;

        final max = r > g ? (r > b ? r : b) : (g > b ? g : b);
        final min = r < g ? (r < b ? r : b) : (g < b ? g : b);
        final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;

        if (lum < 35 || lum > 240) continue; // near-black / near-white

        final saturation = max == 0 ? 0.0 : (max - min) / max;
        final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
        final bucket = buckets.putIfAbsent(key, _Bucket.new);
        bucket.count++;
        // Colorful pixels weigh more, so a grey-ish background does not win
        // over a smaller but vivid logo/accent.
        bucket.weight += 1 + saturation * 3;
        bucket.r += r;
        bucket.g += g;
        bucket.b += b;
      }
    }

    _Bucket? best;
    for (final bucket in buckets.values) {
      if (best == null ||
          bucket.weight > best.weight ||
          (bucket.weight == best.weight && bucket.count > best.count)) {
        best = bucket;
      }
    }

    if (best != null && best.count > 0) {
      return Color.fromARGB(
        255,
        (best.r / best.count).round(),
        (best.g / best.count).round(),
        (best.b / best.count).round(),
      );
    }

    // A monochrome cover still has a usable average.
    if (allCount > 0) {
      return Color.fromARGB(
        255,
        (allR / allCount).round(),
        (allG / allCount).round(),
        (allB / allCount).round(),
      );
    }
    return null;
  } catch (_) {
    // Bad/partial bytes (truncated downloads, odd codecs) must never break
    // playback: the caller falls back to the plain theme surface.
    return null;
  } finally {
    image?.dispose();
  }
}

/// Drops the memoized color for [albumId] after its cover changed.
void evictCoverColor(int albumId) {
  _coverColorCache.remove(albumId);
}

/// Provider that extracts the dominant color of an album's cover art.
///
/// Keyed by album id. Reads through [artCacheProvider] so the same bytes that
/// the UI already fetched are reused. Returns null when there is no cover art
/// or no usable color.
final coverColorProvider = FutureProvider.family<Color?, int>((
  ref,
  albumId,
) async {
  final cached = _coverColorCache[albumId];
  if (cached != null) return cached;

  final art = await ref.read(artCacheProvider).albumArt(albumId);
  if (art == null) return null;

  final color = await extractDominantColor(art);
  if (color != null) {
    _coverColorCache[albumId] = color;
    _evictColorCache();
  }
  return color;
});
