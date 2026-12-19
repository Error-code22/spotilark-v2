/// Cover-art guards for untagged audio: eligibility rules, catalog match
/// checking, invalid album-id rejection, and the default scan filter.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/features/library/data/album_art_source.dart';
import 'package:spotilark/features/library/data/art_cache.dart';
import 'package:spotilark/features/library/data/cover_art_eligibility.dart';
import 'package:spotilark/features/library/data/cover_art_match.dart';
import 'package:spotilark/features/library/data/cover_art_service.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/data/media_store_channel.dart';
import 'package:spotilark/features/library/presentation/widgets/album_art.dart';

final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _CountingSource implements AlbumArtSource {
  int calls = 0;

  @override
  Future<Uint8List?> albumArt(int albumId) async {
    calls++;
    return _pngBytes;
  }

  @override
  Future<Uint8List?> videoThumb(int videoId) async => null;
}

class _CountingChannel extends MediaStoreChannel {
  final List<int> requested = [];

  @override
  Future<Uint8List?> getAlbumArt(int albumId) async {
    requested.add(albumId);
    return _pngBytes;
  }
}

void main() {
  group('isEligibleCoverArtJob / isUsableCoverArtMetadata', () {
    test('accepts albums with real metadata', () {
      expect(
        isEligibleCoverArtJob(
          albumId: 42,
          album: 'A Night at the Opera',
          artist: 'Queen',
          title: 'Bohemian Rhapsody',
        ),
        isTrue,
      );
    });

    test('rejects invalid album ids shared by untagged recordings', () {
      expect(
        isEligibleCoverArtJob(
          albumId: 0,
          album: 'Unknown Album',
          artist: '<unknown>',
          title: 'Recording 3',
        ),
        isFalse,
      );
      expect(
        isEligibleCoverArtJob(
          albumId: -1,
          album: 'Real Album',
          artist: 'Artist',
          title: 'Real Song',
        ),
        isFalse,
      );
    });

    test('rejects placeholder album tags with generated recording titles', () {
      for (final title in [
        'Recording 3',
        'New recording 5',
        'Voice 001',
        'Voice Memo 2',
        'recording_20261219_123456',
        'Audio 1',
        '12345',
      ]) {
        expect(
          isEligibleCoverArtJob(
            albumId: 7,
            album: '',
            artist: 'Unknown Artist',
            title: title,
          ),
          isFalse,
          reason: 'generated recorder title "$title" must not be looked up',
        );
      }
    });

    test('allows real song titles even when album/artist tags are missing', () {
      expect(
        isEligibleCoverArtJob(
          albumId: 7,
          album: '',
          artist: null,
          title: 'Bohemian Rhapsody',
        ),
        isTrue,
      );
      expect(
        isEligibleCoverArtJob(
          albumId: 7,
          album: 'Unknown Album',
          artist: 'Unknown Artist',
          title: 'Some Real Song',
        ),
        isTrue,
      );
    });

    test('rejects placeholder-only tags', () {
      expect(
        isUsableCoverArtMetadata(
          album: 'Unknown Album',
          artist: 'Unknown Artist',
          title: 'audio',
        ),
        isFalse,
      );
    });
  });

  group('iTunesResultMatches', () {
    test('rejects clearly unrelated catalog guesses', () {
      expect(
        iTunesResultMatches(
          {
            'collectionName': 'Unrelated Album',
            'trackName': 'Some Other Song',
            'artistName': 'Different Artist',
          },
          query: 'My Song',
          artist: 'My Artist',
        ),
        isFalse,
      );
    });

    test('accepts minimal payloads without metadata fields', () {
      expect(
        iTunesResultMatches(
          {'artworkUrl100': 'https://example.test/art.jpg'},
          query: 'My Song',
          artist: 'My Artist',
        ),
        isTrue,
      );
    });

    test('accepts loose deluxe/edition matches', () {
      expect(
        iTunesResultMatches(
          {
            'collectionName': 'Jazz (Deluxe Edition)',
            'artistName': 'Queen',
          },
          query: 'Jazz',
          artist: 'Queen',
        ),
        isTrue,
      );
    });
  });

  group('CoverArtService rejects placeholder metadata before network', () {
    test('returns notFound with zero HTTP requests', () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      });
      final service = CoverArtService(client: client);

      final result = await service.lookup(
        album: 'Unknown Album',
        artist: 'Unknown Artist',
        title: 'Voice 001',
      );

      expect(result.status, CoverArtLookupStatus.notFound);
      expect(requests, 0);
      service.dispose();
    });
  });

  group('invalid album ids never resolve art', () {
    test('ArtCache returns null without calling the source', () async {
      final source = _CountingSource();
      final cache = ArtCache(source);

      expect(await cache.albumArt(0), isNull);
      expect(await cache.albumArt(-5), isNull);
      expect(source.calls, 0);

      expect(await cache.albumArt(10), isNotNull);
      expect(source.calls, 1);
    });

    test('MediaStoreAlbumArtSource skips the channel for invalid ids', () async {
      final channel = _CountingChannel();
      final source = MediaStoreAlbumArtSource(channel);

      expect(await source.albumArt(0), isNull);
      expect(await source.albumArt(-2), isNull);
      expect(channel.requested, isEmpty);

      expect(await source.albumArt(3), isNotNull);
      expect(channel.requested, [3]);
    });

    testWidgets('AlbumArt with albumId <= 0 does not request art', (
      tester,
    ) async {
      var providerCalls = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            albumArtProvider.overrideWith((ref, albumId) {
              providerCalls++;
              return Future.value(_pngBytes);
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: Center(
                child: AlbumArt(
                  albumId: 0,
                  size: 40,
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(providerCalls, 0);
      expect(tester.takeException(), isNull);
    });
  });

  test('default scan filter skips clips shorter than 15 seconds', () {
    expect(ScanFilterController.defaultMinDurationMs, 15000);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(scanMinDurationProvider), 15000);
  });
}
