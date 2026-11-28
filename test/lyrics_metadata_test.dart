import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/lyrics/lyrics_metadata.dart';
import 'package:spotilark/features/lyrics/lyrics_sources.dart';

Track _track({
  String title = 'Bohemian Rhapsody',
  String artist = 'Queen',
  String album = 'A Night at the Opera',
  int durationMs = 354000,
}) => Track(
  id: 1,
  title: title,
  artist: artist,
  album: album,
  durationMs: durationMs,
  sizeBytes: 1024,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: 'audio/mpeg',
  isVideo: false,
  folderPath: '/music',
  fileName: 'track.mp3',
  isHidden: false,
  isUserHidden: false,
  playCount: 0,
  isFavorite: false,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  isHiddenSuppressed: false,
  isDeleted: false,
);

void main() {
  group('cleanLyricsQuery', () {
    test('parentheses and brackets noise are stripped', () {
      expect(
        cleanLyricsQuery('Bohemian Rhapsody (Official Video)', 'Queen').title,
        'Bohemian Rhapsody',
      );
      expect(cleanLyricsQuery('Song [HD]', 'Artist').title, 'Song');
      expect(
        cleanLyricsQuery('Track (Remastered 2011)', 'Artist').title,
        'Track',
      );
      expect(cleanLyricsQuery('Song [Live]', 'Artist').title, 'Song');
    });

    test('feat variants are removed', () {
      expect(cleanLyricsQuery('Song feat. X', 'Artist').title, 'Song');
      expect(cleanLyricsQuery('Song ft. X', 'Artist').title, 'Song');
      expect(cleanLyricsQuery('Song featuring X', 'Artist').title, 'Song');
    });

    test('pipe suffix removed', () {
      expect(cleanLyricsQuery('Song | Lyric Video', 'Artist').title, 'Song');
      expect(
        cleanLyricsQuery('Track | Official Audio', 'Artist').title,
        'Track',
      );
    });

    test('remaster / live / radio-edit suffix removed', () {
      expect(
        cleanLyricsQuery('Song - Remastered 2011', 'Artist').title,
        'Song',
      );
      expect(cleanLyricsQuery('Song - Live', 'Artist').title, 'Song');
      expect(cleanLyricsQuery('Song - Radio Edit', 'Artist').title, 'Song');
      expect(cleanLyricsQuery('Song - radio-edit', 'Artist').title, 'Song');
    });

    test('untouched clean title', () {
      final q = cleanLyricsQuery('Bohemian Rhapsody', 'Queen');
      expect(q.title, 'Bohemian Rhapsody');
      expect(q.artist, 'Queen');
    });

    test('whitespace collapse', () {
      final q = cleanLyricsQuery('  Song   Title  ', '  Artist  ');
      expect(q.title, 'Song Title');
      expect(q.artist, 'Artist');
    });

    test('empty input safety', () {
      final q = cleanLyricsQuery('', '');
      expect(q.title, '');
      expect(q.artist, '');
    });

    test('title that is only noise must not become empty', () {
      final q = cleanLyricsQuery('(Official Video)', 'Artist');
      expect(q.title, isNotEmpty);
      expect(q.artist, 'Artist');
    });

    test('cleaned query matches raw when input already clean', () {
      final q = cleanLyricsQuery('Bohemian Rhapsody', 'Queen');
      expect(q.title, 'Bohemian Rhapsody');
      expect(q.artist, 'Queen');
    });
  });

  group('LyricsQuery', () {
    test('is a plain immutable value holder', () {
      final q = const LyricsQuery(title: 'T', artist: 'A');
      expect(q.title, 'T');
      expect(q.artist, 'A');
    });
  });

  test('LRCLIB tries raw exact before cleaned exact', () async {
    final order = <String>[];
    final client = MockClient((request) async {
      order.add('${request.url.path}?${request.url.query}');
      return http.Response('{}', 404);
    });

    await LrclibSource(client).fetch(
      _track(title: 'Bohemian Rhapsody (Official Video)', artist: 'Queen'),
    );

    final gets = order.where((u) => u.startsWith('/api/get')).toList();
    expect(gets, hasLength(2), reason: 'raw exact then cleaned exact');
    expect(
      gets.first,
      contains(
        'track_name=${Uri.encodeQueryComponent('Bohemian Rhapsody (Official Video)')}',
      ),
      reason: 'raw title is tried first',
    );
    expect(
      gets.last,
      contains('track_name=${Uri.encodeQueryComponent('Bohemian Rhapsody')}'),
      reason: 'cleaned title is tried second',
    );
  });
}
