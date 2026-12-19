/// Persistent negative cache for cover-art lookups.
///
/// A definitive "catalogs answered and nobody has this cover" is remembered
/// for [CoverArtMissStore.defaultTtl] so running backfill after every scan
/// does not repeatedly ask MusicBrainz/iTunes about the same obscure albums.
/// The file lives in the app-support root, NOT inside `album_art/`, because
/// `AlbumArtCache.prune` treats every file in that folder as cover bytes.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// One album remembered as having no catalog cover.
class CoverArtMiss {
  const CoverArtMiss({
    required this.album,
    required this.artist,
    this.title = '',
    required this.checkedAtMs,
  });

  final String album;
  final String artist;
  final String title;
  final int checkedAtMs;

  /// True when the entry still describes the same album metadata and is
  /// younger than [ttl]. Changed album/artist/title invalidates the miss.
  bool isFresh({
    required String album,
    String? artist,
    String? title,
    required int nowMs,
    Duration ttl = CoverArtMissStore.defaultTtl,
  }) {
    if (this.album != album ||
        this.artist != (artist ?? '') ||
        this.title != (title ?? '')) {
      return false;
    }
    final age = nowMs - checkedAtMs;
    return age >= 0 && age < ttl.inMilliseconds;
  }

  Map<String, Object?> toJson() => {
    'album': album,
    'artist': artist,
    'title': title,
    'checkedAtMs': checkedAtMs,
  };

  static CoverArtMiss? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final album = raw['album'];
    final artist = raw['artist'];
    final title = raw['title'];
    final checkedAtMs = raw['checkedAtMs'];
    if (album is! String || artist is! String || title is! String) return null;
    if (checkedAtMs is! int) return null;
    return CoverArtMiss(
      album: album,
      artist: artist,
      title: title,
      checkedAtMs: checkedAtMs,
    );
  }
}

/// JSON file of remembered misses, keyed by album id.
class CoverArtMissStore {
  CoverArtMissStore(this.directory) : _resolve = null;

  /// Resolves the app-support folder on first use (`path_provider` is async
  /// and the provider is built synchronously).
  CoverArtMissStore.lazy(Future<Directory> Function() resolve)
    : directory = null,
      _resolve = resolve;

  /// File name inside the app-support root.
  static const fileName = 'cover_art_misses.json';

  /// How long a definitive no-match is trusted before asking again.
  static const defaultTtl = Duration(days: 14);

  static const _maxEntries = 5000;

  final Directory? directory;
  final Future<Directory> Function()? _resolve;

  Future<Directory> _dir() async {
    final known = directory;
    if (known != null) return known;
    return _resolve!();
  }

  /// Reads every remembered miss. Corrupt/missing files read as empty —
  /// this is only a convenience cache.
  Future<Map<int, CoverArtMiss>> read() async {
    try {
      final file = File(p.join((await _dir()).path, fileName));
      if (!await file.exists()) return {};
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return {};
      final result = <int, CoverArtMiss>{};
      raw.forEach((key, value) {
        final id = int.tryParse('$key');
        final miss = CoverArtMiss.fromJson(value);
        if (id != null && miss != null) result[id] = miss;
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  /// Persists [misses], dropping expired entries and capping the file size.
  /// Never throws — a failed write must not fail a backfill run.
  Future<void> write(
    Map<int, CoverArtMiss> misses, {
    required int nowMs,
    Duration ttl = defaultTtl,
  }) async {
    try {
      final entries =
          misses.entries.where((entry) {
            final age = nowMs - entry.value.checkedAtMs;
            return age >= 0 && age < ttl.inMilliseconds;
          }).toList()..sort(
            (a, b) => b.value.checkedAtMs.compareTo(a.value.checkedAtMs),
          );
      final json = <String, Object?>{};
      for (final entry in entries.take(_maxEntries)) {
        json['${entry.key}'] = entry.value.toJson();
      }
      final dir = await _dir();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, fileName));
      await file.writeAsString(jsonEncode(json), flush: true);
    } catch (_) {
      // Best effort.
    }
  }
}
