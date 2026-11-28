import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/library/data/m3u_export.dart';

Track _track({
  required int id,
  required String title,
  String artist = '',
  int durationMs = 213000,
  String folderPath = '/Music',
  String fileName = 'song.mp3',
}) {
  return Track(
    id: id,
    title: title,
    artist: artist,
    album: '',
    durationMs: durationMs,
    sizeBytes: 0,
    dateAddedSec: 0,
    dateModifiedSec: 0,
    mimeType: 'audio/mpeg',
    isVideo: false,
    folderPath: folderPath,
    fileName: fileName,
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
}

String pathOf(Track track) => '${track.folderPath}/${track.fileName}';

void main() {
  group('buildM3u8', () {
    test('writes the EXTM3U header', () {
      final text = buildM3u8([], pathOf: (_) => '/Music/a.mp3');
      expect(text.startsWith('#EXTM3U\n'), isTrue);
    });

    test('emits EXTINF seconds and the path per track', () {
      final tracks = [
        _track(
          id: 1,
          title: 'Song One',
          artist: 'Artist A',
          durationMs: 213000,
          fileName: 'a.mp3',
        ),
        _track(
          id: 2,
          title: 'Song Two',
          artist: 'Artist B',
          durationMs: 60500,
          fileName: 'b.mp3',
        ),
      ];
      final text = buildM3u8(tracks, pathOf: pathOf);

      expect(text, contains('#EXTINF:213,Artist A - Song One'));
      expect(text, contains('/Music/a.mp3'));
      expect(text, contains('#EXTINF:60,Artist B - Song Two'));
      expect(text, contains('/Music/b.mp3'));
    });

    test('empty artist falls back to just the title', () {
      final tracks = [_track(id: 1, title: 'Solo', artist: '')];
      final text = buildM3u8(tracks, pathOf: pathOf);
      expect(text, contains('#EXTINF:213,Solo'));
      expect(text, isNot(contains('-')));
    });

    test('collapses newlines in artist and title to single lines', () {
      final tracks = [
        _track(
          id: 1,
          title: 'Title\nwith\r\nline breaks',
          artist: 'Artist\rwith newline',
        ),
      ];
      final text = buildM3u8(tracks, pathOf: (_) => '/Music/a.mp3');
      // Each EXTINF must remain a single line.
      final extInfLine = text
          .split('\n')
          .firstWhere((line) => line.startsWith('#EXTINF:'), orElse: () => '');
      expect(extInfLine, contains('Artist with newline'));
      expect(extInfLine, contains('Title with line breaks'));
      expect(extInfLine, isNot(contains('\n')));
      expect(extInfLine, isNot(contains('\r')));
    });

    test('converts backslashes to forward slashes in paths', () {
      final tracks = [_track(id: 1, title: 'Song', artist: 'Artist')];
      final text = buildM3u8(
        tracks,
        pathOf: (_) => 'C:\\Users\\Music\\song.mp3',
      );
      expect(text, contains('C:/Users/Music/song.mp3'));
      expect(text, isNot(contains('\\')));
    });

    test('omits tracks whose path is empty', () {
      final tracks = [
        _track(id: 1, title: 'Kept', artist: 'A'),
        _track(id: 2, title: 'Dropped', artist: 'B'),
      ];
      final text = buildM3u8(
        tracks,
        pathOf: (track) => track.id == 2 ? '' : '/Music/kept.mp3',
      );
      expect(text, contains('Kept'));
      expect(text, isNot(contains('Dropped')));
      expect(
        text.split('\n').where((line) => line.startsWith('#EXTINF:')),
        hasLength(1),
      );
    });
  });
}
