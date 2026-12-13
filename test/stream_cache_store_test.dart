import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/stream_cache_store.dart';
import 'package:spotilark/features/streaming/stream_models.dart';

MediaExtraction _extraction({
  required String videoId,
  required DateTime fetchedAt,
  Duration? ttl,
}) {
  return MediaExtraction(
    videoId: videoId,
    title: 'Test $videoId',
    fetchedAt: fetchedAt,
    ttl: ttl ?? MediaExtraction.defaultTtl,
    audioStreams: [
      MediaStream(
        url: 'https://example.test/audio/$videoId',
        hasAudio: true,
        hasVideo: false,
        bitrateKbps: 128,
        formatId: 'audio',
      ),
    ],
  );
}

void main() {
  group('StreamCacheStore', () {
    late Directory tempDir;
    late StreamCacheStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('stream_cache_test_');
      store = StreamCacheStore(directory: tempDir);
    });

    tearDown(() async {
      store.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('load on missing file produces empty cache', () async {
      await store.load();
      expect(store.isLoaded, isTrue);
      expect(store.entries, isEmpty);
    });

    test('save and load round-trips entries', () async {
      final now = DateTime.now();
      final e1 = _extraction(videoId: 'a', fetchedAt: now.subtract(const Duration(hours: 1)));
      final e2 = _extraction(videoId: 'b', fetchedAt: now.subtract(const Duration(hours: 2)));

      store.upsert(e1);
      store.upsert(e2);
      await store.save();

      // New store instance loads from disk.
      final store2 = StreamCacheStore(directory: tempDir);
      await store2.load();

      expect(store2.entries.length, 2);
      // Newest first (by fetchedAt descending).
      expect(store2.entries[0].videoId, 'a');
      expect(store2.entries[1].videoId, 'b');
      expect(store2.entries[0].extraction.title, 'Test a');
      expect(store2.entries[0].extraction.audioStreams.length, 1);
      expect(store2.entries[0].extraction.audioStreams.first.url, 'https://example.test/audio/a');

      store2.dispose();
    });

    test('expired entries are dropped on load', () async {
      final now = DateTime.now();
      final fresh = _extraction(videoId: 'fresh', fetchedAt: now.subtract(const Duration(hours: 1)));
      final expired = _extraction(
        videoId: 'expired',
        fetchedAt: now.subtract(const Duration(hours: 10)),
        ttl: const Duration(hours: 6),
      );

      store.upsert(fresh);
      store.upsert(expired);
      await store.save();

      final store2 = StreamCacheStore(directory: tempDir);
      await store2.load();

      expect(store2.entries.length, 1);
      expect(store2.entries[0].videoId, 'fresh');

      store2.dispose();
    });

    test('corrupt JSON is tolerated', () async {
      final file = File('${tempDir.path}/${cacheFileName}');
      await file.writeAsString('{ not valid json }');

      await store.load();
      expect(store.isLoaded, isTrue);
      expect(store.entries, isEmpty);
    });

    test('version mismatch is tolerated', () async {
      final file = File('${tempDir.path}/${cacheFileName}');
      await file.writeAsString('{"version": 999, "entries": []}');

      await store.load();
      expect(store.isLoaded, isTrue);
      expect(store.entries, isEmpty);
    });

    test('cap of 200 entries is enforced on save', () async {
      final now = DateTime.now();
      // Insert 250 entries.
      for (var i = 0; i < 250; i++) {
        store.upsert(_extraction(
          videoId: 'vid$i',
          fetchedAt: now.subtract(Duration(minutes: i)),
        ));
      }
      await store.save();

      final store2 = StreamCacheStore(directory: tempDir);
      await store2.load();

      expect(store2.entries.length, maxCacheEntries);
      // Should keep the 200 newest (vid0..vid199).
      expect(store2.entries[0].videoId, 'vid0');
      expect(store2.entries.last.videoId, 'vid199');

      store2.dispose();
    });

    test('remove and clear work', () async {
      final now = DateTime.now();
      store.upsert(_extraction(videoId: 'a', fetchedAt: now));
      store.upsert(_extraction(videoId: 'b', fetchedAt: now));
      await store.save();

      store.remove('a');
      await store.save();

      var store2 = StreamCacheStore(directory: tempDir);
      await store2.load();
      expect(store2.entries.length, 1);
      expect(store2.entries[0].videoId, 'b');
      store2.dispose();

      store.clear();
      await store.save();

      store2 = StreamCacheStore(directory: tempDir);
      await store2.load();
      expect(store2.entries, isEmpty);
      store2.dispose();
    });

    test('malformed entry in JSON is skipped', () async {
      final file = File('${tempDir.path}/${cacheFileName}');
      // Use a fetchedAt in the far future so the entry isn't expired.
      final futureDate = DateTime.now().add(const Duration(days: 365)).toIso8601String();
      await file.writeAsString('''
        {
          "version": 1,
          "entries": [
            {"videoId": "good", "extraction": {"videoId": "good", "title": "Good", "fetchedAt": "$futureDate", "ttlMs": 21600000, "audioStreams": [], "videoStreams": []}},
            {"videoId": "bad", "extraction": {"videoId": "bad", "title": "Bad", "fetchedAt": "not-a-date", "ttlMs": 21600000, "audioStreams": [], "videoStreams": []}}
          ]
        }
      ''');

      await store.load();
      expect(store.entries.length, 1);
      expect(store.entries[0].videoId, 'good');
    });

    test('headers are preserved in round-trip', () async {
      final now = DateTime.now();
      final extraction = _extraction(videoId: 'hdr', fetchedAt: now);
      // Replace with one that has headers.
      final withHeaders = MediaExtraction(
        videoId: extraction.videoId,
        title: extraction.title,
        fetchedAt: extraction.fetchedAt,
        ttl: extraction.ttl,
        audioStreams: [
          MediaStream(
            url: extraction.audioStreams.first.url,
            hasAudio: true,
            hasVideo: false,
            bitrateKbps: 128,
            formatId: 'audio',
            headers: {'Authorization': 'Bearer token', 'Custom-Header': 'value'},
          ),
        ],
      );

      store.upsert(withHeaders);
      await store.save();

      final store2 = StreamCacheStore(directory: tempDir);
      await store2.load();

      expect(store2.entries.length, 1);
      final headers = store2.entries[0].extraction.audioStreams.first.headers;
      expect(headers['Authorization'], 'Bearer token');
      expect(headers['Custom-Header'], 'value');

      store2.dispose();
    });
  });
}
