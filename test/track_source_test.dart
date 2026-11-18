/// The playback source URI: the MediaStore content URI on Android, a
/// `file://` URI on desktop.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/core/audio/track_source.dart';

void main() {
  const androidResolver = MediaStoreTrackSourceResolver();
  const desktopResolver = DesktopFileTrackSourceResolver();

  test('Android resolver returns the MediaStore content URI', () {
    final uri = androidResolver.resolve(
      id: 42,
      folderPath: 'ignored',
      fileName: 'ignored',
    );
    expect(uri.toString(), 'content://media/external/audio/media/42');
  });

  test('Desktop resolver builds a file URI for a Windows folder', () {
    final uri = desktopResolver.resolve(
      id: 0,
      folderPath: r'C:\Music',
      fileName: 'song.mp3',
    );
    expect(uri.scheme, 'file');
    expect(uri.toString(), 'file:///C:/Music/song.mp3');
    expect(uri.toFilePath(), p.join(r'C:\Music', 'song.mp3'));
  });

  test('Desktop resolver percent-encodes spaces', () {
    final uri = desktopResolver.resolve(
      id: 0,
      folderPath: '/home/u/Music',
      fileName: 'a b.mp3',
    );
    expect(uri.toString(), 'file:///home/u/Music/a%20b.mp3');
    // The URI is the same everywhere; only the way the host spells the path
    // back differs (Windows uses backslashes), so the file name is what must
    // survive the round-trip.
    expect(uri.toFilePath(), endsWith('a b.mp3'));
  });

  test('Desktop resolver survives empty components', () {
    final folderOnly = desktopResolver.resolve(
      id: 0,
      folderPath: '/only/folder',
      fileName: '',
    );
    expect(folderOnly.toString(), 'file:///only/folder');

    // A file name without a folder is a relative path — it has no scheme.
    // The library always has a folder, so this is a degenerate input that
    // must not throw.
    final fileOnly = desktopResolver.resolve(
      id: 0,
      folderPath: '',
      fileName: 'justfile.mp3',
    );
    expect(fileOnly.path, 'justfile.mp3');

    final neither = desktopResolver.resolve(
      id: 0,
      folderPath: '',
      fileName: '',
    );
    expect(neither.path, isEmpty);
  });

  test('the file URI round-trips back to the joined path', () {
    final folder = Platform.isWindows ? r'C:\Music' : '/home/u/Music';
    final uri = desktopResolver.resolve(
      id: 0,
      folderPath: folder,
      fileName: 'a b.mp3',
    );
    expect(
      Uri.parse(uri.toString()).toFilePath(),
      Uri.file(p.join(folder, 'a b.mp3')).toFilePath(),
    );
  });
}
