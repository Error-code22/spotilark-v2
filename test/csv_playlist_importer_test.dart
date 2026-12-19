import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/csv_playlist_importer.dart';

Future<File> _tempFile(String name, String content) async {
  final dir = Directory.systemTemp.createTempSync('spotilark_csv_');
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {
      // Temp cleanup is best-effort.
    }
  });
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsStringSync(content);
  return file;
}

void main() {
  group('CSV playlist import', () {
    test('parses Exportify headers, quotes, CRLF and skips local/episodes', () async {
      const csv =
          '\uFEFFTrack URI,Track Name,Artist Name(s),Album Name,Duration (ms)\r\n'
          'spotify:track:1,"Song, One","Artist ""A""",Album,210000\r\n'
          'spotify:local:x,Local File,Someone,Album,1000\r\n'
          'spotify:episode:2,Episode,Host,Show,3000\r\n'
          'spotify:track:3,"Line\nBreak","Two, Artists",Album,185000\r\n'
          'spotify:track:1,"Song, One","Artist ""A""",Album,210000\r\n'
          'spotify:track:4,"Song, One","Artist ""A""",Album,210000\r\n';
      final file = await _tempFile('Daily Mix Funk.csv', csv);
      final imported = await importCsvPlaylist(file);

      expect(imported.title, 'Daily Mix Funk');
      expect(imported.tracks, hasLength(2));
      expect(imported.tracks[0].title, 'Song, One');
      expect(imported.tracks[0].artist, 'Artist "A"');
      expect(imported.tracks[0].durationMs, 210000);
      expect(imported.tracks[1].title, 'Line\nBreak');
      expect(imported.tracks[1].artist, 'Two, Artists');
      expect(imported.tracks[1].durationMs, 185000);
    });

    test('headerless track,artist rows parse from the first line', () async {
      final imported = await importCsvFromString(
        '"First Song","First Artist"\nSecond Song,Second Artist\n',
        'No Header',
      );
      expect(imported.tracks, hasLength(2));
      expect(imported.tracks[0].title, 'First Song');
      expect(imported.tracks[0].artist, 'First Artist');
      expect(imported.tracks[1].title, 'Second Song');
      expect(imported.tracks[1].artist, 'Second Artist');
    });

    test('repeated header rows and blank lines are ignored', () async {
      const csv =
          'Track Name,Artist Name(s),Duration (ms)\n'
          'One,Artist,1000\n'
          ',,\n'
          'Track Name,Artist Name(s),Duration (ms)\n'
          'Two,Artist,2000\n';
      final imported = await importCsvFromString(csv, 'Export');
      expect(imported.tracks.map((t) => t.title), ['One', 'Two']);
    });

    test('missing track names and invalid durations are tolerated', () async {
      const csv =
          'Track Name,Artist Name(s),Duration (ms)\n'
          ',Nobody,1000\n'
          'Valid,Someone,not-a-number\n';
      final imported = await importCsvFromString(csv, 'Export');
      expect(imported.tracks, hasLength(1));
      expect(imported.tracks.single.title, 'Valid');
      expect(imported.tracks.single.durationMs, isNull);
    });
  });

  group('JSON playlist import', () {
    test('parses Exportify-style list entries and skips local/episodes', () async {
      const json =
          '[\n'
          '  {"track_name":"One","artist_name":"Artist A","duration_ms":123000,'
          '"track_uri":"spotify:track:1"},\n'
          '  {"track_name":"Local","artist_name":"Artist B","duration_ms":1000,'
          '"track_uri":"spotify:local:x"},\n'
          '  {"track_name":"Episode","artist_name":"Host","duration_ms":2000,'
          '"track_uri":"spotify:episode:2"},\n'
          '  {"track_name":"Two","artist_name":"Artist C","duration_ms":45000}\n'
          ']\n';
      final imported = importJsonFromString(json, 'Liked Songs');
      expect(imported.title, 'Liked Songs');
      expect(imported.tracks.map((t) => t.title), ['One', 'Two']);
      expect(imported.tracks[0].artist, 'Artist A');
      expect(imported.tracks[0].durationMs, 123000);
    });

    test('parses object maps and nested Spotify artists', () async {
      const json =
          '{"tracks":['
          '{"name":"Nested","artists":[{"name":"A"},{"name":"B"}],'
          '"duration_ms":90000},'
          '{"name":"Flat","artist":"C","duration_ms":"30000"}'
          ']}';
      final imported = importJsonFromString(json, 'Export');
      expect(imported.tracks, hasLength(2));
      expect(imported.tracks[0].title, 'Nested');
      expect(imported.tracks[0].artist, 'A, B');
      expect(imported.tracks[0].durationMs, 90000);
      expect(imported.tracks[1].title, 'Flat');
      expect(imported.tracks[1].artist, 'C');
      expect(imported.tracks[1].durationMs, 30000);
    });

    test('supports items and songs containers and dedupes', () async {
      final items = importJsonFromString(
        '{"items":[{"track_name":"One","artist_name":"A"},'
        '{"track_name":"One","artist_name":"A"}]}',
        'Items',
      );
      expect(items.tracks, hasLength(1));
      final songs = importJsonFromString(
        '{"songs":[{"track_name":"Two","artist_name":"B"}]}',
        'Songs',
      );
      expect(songs.tracks.single.title, 'Two');
    });

    test('invalid JSON yields an empty track list', () {
      final imported = importJsonFromString('{not json', 'Broken');
      expect(imported.title, 'Broken');
      expect(imported.tracks, isEmpty);
    });
  });

  group('helpers', () {
    test('recognizes playlist files and derives titles from paths', () {
      expect(isCsvFile(r'C:\Exports\Liked Songs.CSV'), isTrue);
      expect(isJsonFile('/tmp/My Mix.json'), isTrue);
      expect(isPlaylistFile('/tmp/notes.txt'), isFalse);
      expect(titleFromPath(r'C:\Exports\Daily Mix Funk.csv'), 'Daily Mix Funk');
      expect(titleFromPath('/tmp/Liked Songs.json'), 'Liked Songs');
      expect(titleFromPath('.csv'), 'Imported playlist');
    });

    test('file-based JSON import reads title from filename', () async {
      final file = await _tempFile(
        'Road Trip.json',
        '[{"track_name":"One","artist_name":"A","duration_ms":1000}]',
      );
      final imported = await importJsonPlaylist(file);
      expect(imported.title, 'Road Trip');
      expect(imported.tracks.single.title, 'One');
    });
  });
}
