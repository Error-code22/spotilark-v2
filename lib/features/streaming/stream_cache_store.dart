/// Disk-backed cache for [MediaExtraction] entries.
///
/// A single JSON file in the app support directory stores up to 200 of the
/// newest extractions. Expired entries are dropped on load and on save.
/// All I/O is tolerant: missing/corrupt files produce an empty cache, and
/// write errors are swallowed.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'stream_models.dart';

/// Current on-disk format version. Increment when the JSON shape changes.
const int cacheFormatVersion = 1;

/// Maximum number of entries kept on disk.
const int maxCacheEntries = 200;

/// File name within the application support directory.
const String cacheFileName = 'stream_cache.json';

/// Keys used in the persisted JSON.
class _CacheKeys {
  static const version = 'version';
  static const entries = 'entries';
  static const videoId = 'videoId';
  static const extraction = 'extraction';
}

/// In-memory representation of a cache entry.
class CacheEntry {
  CacheEntry({required this.videoId, required this.extraction});

  final String videoId;
  final MediaExtraction extraction;

  Map<String, dynamic> toJson() => {
        _CacheKeys.videoId: videoId,
        _CacheKeys.extraction: extraction.toJson(),
      };

  static CacheEntry? fromJson(Map<String, dynamic> json) {
    try {
      final videoId = json[_CacheKeys.videoId] as String?;
      final extractionJson = json[_CacheKeys.extraction] as Map<String, dynamic>?;
      if (videoId == null || extractionJson == null) return null;
      final extraction = MediaExtraction.fromJson(extractionJson);
      if (extraction == null) return null;
      return CacheEntry(videoId: videoId, extraction: extraction);
    } catch (_) {
      return null;
    }
  }
}

/// Persistent store for stream extractions.
///
/// The store is created once, [load] is called during startup (fire-and-forget),
/// and [save] is debounced. [StreamUrlCache] hydrates from [entries] after
/// [load] completes and schedules a save on every successful cache miss.
class StreamCacheStore {
  StreamCacheStore({Directory? directory}) : _directory = directory;

  final Directory? _directory;
  String? _resolvedDirectory;

  /// Resolves the cache file path, asking path_provider once when no
  /// directory was injected (the app builds the store synchronously).
  Future<String> _path() async {
    final injected = _directory;
    if (injected != null) return '${injected.path}/$cacheFileName';
    final support = _resolvedDirectory ??=
        (await getApplicationSupportDirectory()).path;
    return '$support/$cacheFileName';
  }

  bool _loaded = false;
  Timer? _saveTimer;

  /// Entries loaded from disk / written during this session.
  final List<CacheEntry> _entries = <CacheEntry>[];

  /// Whether [load] has completed (successfully or not).
  bool get isLoaded => _loaded;

  /// Current in-memory entries, newest first. Only valid after [isLoaded].
  List<CacheEntry> get entries => List.unmodifiable(_entries);

  /// Loads the cache from disk. Tolerant: missing/corrupt file → empty cache.
  /// Call once during app startup. Safe to call multiple times; subsequent
  /// calls are no-ops.
  Future<void> load() async {
    if (_loaded) return;

    final String filePath;
    try {
      filePath = await _path();
    } catch (_) {
      // No platform directory (tests / unsupported platform): memory only.
      _loaded = true;
      return;
    }
    final file = File(filePath);
    if (!await file.exists()) {
      _loaded = true;
      return;
    }

    try {
      final content = await file.readAsString();
      if (content.trim().isEmpty) {
        _loaded = true;
        return;
      }

      final decoded = jsonDecode(content) as Map<String, dynamic>;
      final version = decoded[_CacheKeys.version] as int?;
      if (version != cacheFormatVersion) {
        // Version mismatch: treat as empty.
        _loaded = true;
        return;
      }

      final entriesJson = decoded[_CacheKeys.entries] as List<dynamic>?;
      if (entriesJson == null) {
        _loaded = true;
        return;
      }

      final now = DateTime.now();
      final parsed = <CacheEntry>[];
      for (final entryJson in entriesJson) {
        if (entryJson is! Map<String, dynamic>) continue;
        final entry = CacheEntry.fromJson(entryJson);
        if (entry == null) continue;
        // Drop already-expired entries.
        if (entry.extraction.expiresAt.isBefore(now)) continue;
        parsed.add(entry);
      }

      // Newest first (by fetchedAt descending).
      parsed.sort((a, b) =>
          b.extraction.fetchedAt.compareTo(a.extraction.fetchedAt));

      _entries
        ..clear()
        ..addAll(parsed);
    } catch (_) {
      // Corrupt/malformed JSON: start fresh.
      _entries.clear();
    } finally {
      _loaded = true;
    }
  }

  /// Schedules a debounced save. Errors are swallowed.
  void scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _saveNow);
  }

  /// Immediately persists the current entries to disk atomically.
  /// Called automatically via [scheduleSave]; also exposed for tests.
  Future<void> save() async {
    _saveTimer?.cancel();
    await _saveNow();
  }

  Future<void> _saveNow() async {
    final String filePath;
    try {
      filePath = await _path();
    } catch (_) {
      // Memory-only mode.
      return;
    }

    final now = DateTime.now();
    // Drop expired entries, sort newest first, and enforce cap.
    final toSave = _entries
        .where((e) => e.extraction.expiresAt.isAfter(now))
        .toList()
      ..sort((a, b) => b.extraction.fetchedAt.compareTo(a.extraction.fetchedAt));
    if (toSave.length > maxCacheEntries) {
      toSave.length = maxCacheEntries;
    }

    final json = {
      _CacheKeys.version: cacheFormatVersion,
      _CacheKeys.entries: toSave.map((e) => e.toJson()).toList(),
    };

    final content = jsonEncode(json);
    final tempFile = File('$filePath.tmp');

    try {
      await tempFile.writeAsString(content, flush: true);
      await tempFile.rename(filePath);
    } catch (_) {
      // Write failures are non-fatal; the in-memory cache still works.
    }
  }

  /// Adds or updates an entry and schedules a save.
  void upsert(MediaExtraction extraction) {
    final videoId = extraction.videoId;
    final existingIndex = _entries.indexWhere((e) => e.videoId == videoId);
    final entry = CacheEntry(videoId: videoId, extraction: extraction);
    if (existingIndex >= 0) {
      _entries[existingIndex] = entry;
    } else {
      _entries.insert(0, entry);
    }
    scheduleSave();
  }

  /// Removes an entry and schedules a save.
  void remove(String videoId) {
    _entries.removeWhere((e) => e.videoId == videoId);
    scheduleSave();
  }

  /// Clears all entries and schedules a save.
  void clear() {
    _entries.clear();
    scheduleSave();
  }

  /// Disposes resources. Call on app shutdown.
  void dispose() {
    _saveTimer?.cancel();
    _saveTimer = null;
  }
}
