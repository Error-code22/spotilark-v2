// M8f — the local search filter (pure): token-AND matching over
// title/artist/album, case-insensitive; a blank query matches nothing so the
// screen can show its "type to search" state.
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/search/data/song_search.dart';

Track _track(int id, String title, String artist, String album) => Track(
  id: id,
  title: title,
  artist: artist,
  album: album,
  durationMs: 1000,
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
  isDeleted: false,
);

void main() {
  final library = [
    _track(1, 'Bohemian Rhapsody', 'Queen', 'A Night at the Opera'),
    _track(2, 'Dancing Queen', 'ABBA', 'Gold'),
    _track(3, 'Killer Queen', 'Queen', 'Sheer Heart Attack'),
  ];

  test('blank query matches nothing', () {
    expect(searchSongs(library, ''), isEmpty);
    expect(searchSongs(library, '   '), isEmpty);
  });

  test('matches title, artist and album fields', () {
    expect(searchSongs(library, 'bohemian').map((t) => t.id), [1]);
    expect(searchSongs(library, 'abba').map((t) => t.id), [2]);
    expect(searchSongs(library, 'sheer').map((t) => t.id), [3]);
  });

  test('every whitespace token must match somewhere (order-independent)', () {
    expect(searchSongs(library, 'queen').map((t) => t.id), [1, 2, 3]);
    // 'queen' hits the artist, 'opera' the album — one track only.
    expect(searchSongs(library, 'queen opera').map((t) => t.id), [1]);
    expect(searchSongs(library, 'opera queen').map((t) => t.id), [1]);
    expect(searchSongs(library, 'queen gold').map((t) => t.id), [2]);
  });

  test('is case-insensitive', () {
    expect(searchSongs(library, 'QUeeN').map((t) => t.id), [1, 2, 3]);
    expect(searchSongs(library, 'gOlD').map((t) => t.id), [2]);
  });
}
