import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/features/library/data/m3u_import.dart';

Track _track(int id, String folder, String fileName, {bool isVideo = false}) {
  return Track(
    id: id,
    title: fileName,
    artist: '',
    album: '',
    durationMs: 200000,
    sizeBytes: 0,
    dateAddedSec: 0,
    dateModifiedSec: 0,
    mimeType: 'audio/mpeg',
    isVideo: isVideo,
    folderPath: folder,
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

void main() {
  group('parseM3u', () {
    test('reads EXTINF titles, durations and comments', () {
      const text =
          '\uFEFF#EXTM3U\r\n'
          '#PLAYLIST:Road trip\r\n'
          '# a comment\r\n'
          '#EXTINF:213,Artist - Song\r\n'
          'first.mp3\r\n'
          '\r\n'
          '#EXTINF:10.5,Short one\r\n'
          'second.flac\r\n';

      final playlist = parseM3u(text);

      expect(playlist.name, 'Road trip');
      expect(playlist.entries, hasLength(2));
      expect(playlist.entries.first.location, 'first.mp3');
      expect(playlist.entries.first.title, 'Artist - Song');
      expect(playlist.entries.first.duration, const Duration(seconds: 213));
      expect(
        playlist.entries.last.duration,
        const Duration(seconds: 10, milliseconds: 500),
      );
    });

    test('accepts a bare list of paths', () {
      final playlist = parseM3u('one.mp3\n/two/three.mp3\n');

      expect(playlist.name, isNull);
      expect(playlist.entries.map((entry) => entry.location), [
        'one.mp3',
        '/two/three.mp3',
      ]);
    });

    test('unquotes paths and decodes file URLs', () {
      final temp = Directory.systemTemp.createTempSync('m3u_uri_test');
      addTearDown(() => temp.deleteSync(recursive: true));
      final target = p.join(temp.path, 'a b.mp3');
      final file = Uri.file(target).toString();
      final playlist = parseM3u('"quoted.mp3"\n$file\n');

      expect(playlist.entries.first.location, 'quoted.mp3');
      expect(playlist.entries.last.location, target);
    });

    test('keeps an EXTINF block that is followed by another comment', () {
      final playlist = parseM3u('#EXTINF:5,Title\n#comment\nsong.mp3\n');

      expect(playlist.entries.single.title, 'Title');
      expect(playlist.entries.single.location, 'song.mp3');
    });

    test('a header-only file lists nothing', () {
      expect(parseM3u('#EXTM3U\n# comment\n').entries, isEmpty);
    });
  });

  group('resolveM3u', () {
    late Directory temp;
    late String dir;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('m3u_import_test');
      dir = temp.path;
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('matches absolute and relative local paths', () {
      final tracks = [
        _track(1, dir, 'absolute.mp3'),
        _track(2, dir, 'relative.flac'),
      ];
      final playlist = parseM3u(
        '${p.join(dir, 'absolute.mp3')}\nrelative.flac\n',
      );

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: tracks,
      );

      expect(result.entries.map((entry) => entry.trackId), [1, 2]);
      expect(result.missing, 0);
      expect(result.total, 2);
      expect(result.name, 'Imported playlist');
    });

    test('falls back to a unique file name when the path moved', () {
      final tracks = [_track(7, p.join(dir, 'library'), 'moved.mp3')];
      final playlist = parseM3u(
        p.join(p.separator, 'elsewhere', 'old', 'moved.mp3'),
      );

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: tracks,
      );

      expect(result.entries.single.trackId, 7);
      expect(result.missing, 0);
    });

    test('an ambiguous file name is not guessed', () {
      final tracks = [
        _track(1, p.join(dir, 'a'), 'same.mp3'),
        _track(2, p.join(dir, 'b'), 'same.mp3'),
      ];
      final playlist = parseM3u(p.join(p.separator, 'elsewhere', 'same.mp3'));

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: tracks,
      );

      expect(result.entries, isEmpty);
      expect(result.missing, 1);
    });

    test('counts missing tracks and keeps the rest', () {
      final tracks = [_track(1, dir, 'here.mp3')];
      final playlist = parseM3u('here.mp3\ngone.mp3\n');

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: tracks,
      );

      expect(result.entries.single.trackId, 1);
      expect(result.missing, 1);
      expect(result.total, 2);
    });

    test('keeps YouTube links as online entries', () {
      final playlist = parseM3u(
        '#EXTINF:213,Rick Astley - Never Gonna Give You Up\n'
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ\n',
        fallbackName: 'Mixed',
      );

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: const [],
      );

      final draft = result.entries.single;
      expect(draft.videoId, 'dQw4w9WgXcQ');
      expect(draft.sourceKey, 'youtube:dQw4w9WgXcQ');
      expect(draft.title, 'Rick Astley - Never Gonna Give You Up');
      expect(draft.durationMs, 213000);
      expect(result.name, 'Mixed');
      expect(result.missing, 0);
    });

    test('deduplicates repeated entries but keeps file order', () {
      final tracks = [_track(1, dir, 'one.mp3'), _track(2, dir, 'two.mp3')];
      final playlist = parseM3u('one.mp3\ntwo.mp3\none.mp3\n');

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: tracks,
      );

      expect(result.entries.map((entry) => entry.trackId), [1, 2]);
      expect(result.total, 3);
    });

    test('ignores video tracks', () {
      final tracks = [_track(1, dir, 'clip.mp4', isVideo: true)];
      final playlist = parseM3u('clip.mp4\n');

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: tracks,
      );

      expect(result.entries, isEmpty);
      expect(result.missing, 1);
    });

    test('non-YouTube URLs are treated as missing paths', () {
      final playlist = parseM3u('https://example.test/stream\n');

      final result = resolveM3u(
        playlist: playlist,
        playlistDirectory: dir,
        tracks: const [],
      );

      expect(result.entries, isEmpty);
      expect(result.missing, 1);
    });
  });

  group('findPlaylistFiles', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('m3u_discovery_test');
    });

    tearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    File create(String relative) {
      final file = File(p.join(temp.path, relative));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('#EXTM3U\n');
      return file;
    }

    test('finds nested playlist files and skips noise', () async {
      final nested = create(p.join('lists', 'deep', 'road.m3u8'));
      create(p.join('lists', 'top.m3u'));
      create(p.join('.cache', 'hidden.m3u'));
      create(p.join('node_modules', 'package.m3u'));
      create('notes.txt');

      final found = await findPlaylistFiles([temp.path]);

      expect(found.map((file) => file.path), containsAll([nested.path]));
      expect(found, hasLength(2));
      expect(
        found.every(
          (file) =>
              p.basename(file.path).endsWith('m3u') ||
              p.basename(file.path).endsWith('m3u8'),
        ),
        isTrue,
      );
    });

    test('respects the limit and ignores missing roots', () async {
      create('a.m3u');
      create('b.m3u');
      create('c.m3u');

      final found = await findPlaylistFiles([
        p.join(temp.path, 'does-not-exist'),
        temp.path,
      ], limit: 2);

      expect(found, hasLength(2));
    });
  });

  test('readPlaylistText falls back to Latin-1', () async {
    final temp = Directory.systemTemp.createTempSync('m3u_text_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    final file = File(p.join(temp.path, 'legacy.m3u'));
    // 0xE9 is 'é' in Latin-1 and invalid on its own in UTF-8.
    file.writeAsBytesSync([0x23, 0x0A, 0xE9, 0x2E, 0x6D, 0x70, 0x33]);

    expect(await readPlaylistText(file), '#\né.mp3');
  });
}
