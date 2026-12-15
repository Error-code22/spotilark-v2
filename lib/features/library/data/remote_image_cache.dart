/// Disk-backed cache for remote artwork (playlist thumbnails, online track
/// covers, etc.). Images are downloaded once and stored in app support so they
/// survive restarts. No network is needed on subsequent reads.
///
/// Keyed by URL hash so the same image is never downloaded twice. Bounded to
/// ~50 entries (~50 MB cap); oldest entries are evicted first.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Max entries and total bytes before eviction kicks in.
const int _maxCacheEntries = 50;
const int _maxCacheBytes = 50 * 1024 * 1024;

/// Provider family: resolves [url] to a local cached file path (or null if the
/// image could not be fetched or stored). Results are memoized per URL so
/// repeated reads return the cached path without re-downloading.
final remoteImageCacheProvider =
    FutureProvider.family<String?, String>((ref, url) async {
  final dir = await _cacheDir();
  final fileName = '${_hashUrl(url)}.jpg';
  final file = File(p.join(dir.path, fileName));

  // Already cached on disk — return instantly.
  if (await file.exists()) {
    return file.path;
  }

  // Download and store.
  try {
    final uri = Uri.parse(url);
    final response = await http.get(uri).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
      return null;
    }
    await file.writeAsBytes(response.bodyBytes, flush: true);
    await _evictIfNeeded(dir);
    return file.path;
  } catch (_) {
    return null;
  }
});

Future<Directory> _cacheDir() async {
  final root = await getApplicationSupportDirectory();
  final dir = Directory(p.join(root.path, 'remote_images'));
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

Future<void> _evictIfNeeded(Directory dir) async {
  final files = dir.listSync();
  if (files.length <= _maxCacheEntries) return;

  // Sort by last modified, oldest first.
  files.sort((a, b) {
    final ma = a.statSync().modified;
    final mb = b.statSync().modified;
    return ma.compareTo(mb);
  });

  var total = 0;
  var i = 0;
  while (files.length > _maxCacheEntries || total > _maxCacheBytes) {
    if (i >= files.length) break;
    try {
      total += files[i].statSync().size;
      await files[i].delete();
    } catch (_) {}
    files.removeAt(i);
  }
}

/// Hashes [url] into a short, filesystem-safe cache key.
String _hashUrl(String url) {
  var hash = 0;
  for (int i = 0; i < url.length; i++) {
    hash = (hash * 31 + url.codeUnitAt(i)) & 0x7fffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
