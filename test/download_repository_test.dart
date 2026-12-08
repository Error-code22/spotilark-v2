import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:spotilark/features/downloads/data/download_models.dart';
import 'package:spotilark/features/downloads/data/download_repository.dart';

void main() {
  late Directory temp;
  late DownloadRepository repository;

  DownloadedTrack track({
    required String videoId,
    required String path,
    int bytes = 1000,
  }) {
    return DownloadedTrack(
      videoId: videoId,
      title: 'Title $videoId',
      uploader: 'Uploader',
      duration: const Duration(minutes: 3),
      thumbnailUrl: 'https://example.test/$videoId.jpg',
      path: path,
      bytes: bytes,
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(1763000000000),
    );
  }

  File writeAudio(String videoId, {String extension = 'm4a', int size = 64}) {
    final file = File(p.join(temp.path, '$videoId.$extension'));
    file.writeAsBytesSync(List<int>.filled(size, 1));
    return file;
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('download_repository_test');
    repository = DownloadRepository(temp);
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('round-trips the index', () async {
    final file = writeAudio('aaaaaaaaaaa', size: 1234);
    final saved = track(videoId: 'aaaaaaaaaaa', path: file.path, bytes: 1234);

    await repository.writeIndex({'aaaaaaaaaaa': saved});
    final loaded = await repository.readIndex();

    expect(loaded.keys, ['aaaaaaaaaaa']);
    expect(loaded['aaaaaaaaaaa']!.title, 'Title aaaaaaaaaaa');
    expect(loaded['aaaaaaaaaaa']!.bytes, 1234);
    expect(loaded['aaaaaaaaaaa']!.extension, 'm4a');
    expect(loaded['aaaaaaaaaaa']!.duration, const Duration(minutes: 3));
    expect(
      loaded['aaaaaaaaaaa']!.downloadedAt.millisecondsSinceEpoch,
      1763000000000,
    );
  });

  test('writing twice replaces the previous index', () async {
    final first = writeAudio('aaaaaaaaaaa');
    final second = writeAudio('bbbbbbbbbbb');
    await repository.writeIndex({
      'aaaaaaaaaaa': track(videoId: 'aaaaaaaaaaa', path: first.path),
    });
    await repository.writeIndex({
      'bbbbbbbbbbb': track(videoId: 'bbbbbbbbbbb', path: second.path),
    });

    final loaded = await repository.readIndex();
    expect(loaded.keys, ['bbbbbbbbbbb']);
    // The staged temp file must not survive a successful write.
    expect(File('${repository.indexFile.path}.temp').existsSync(), isFalse);
  });

  test('drops entries whose file disappeared', () async {
    final present = writeAudio('aaaaaaaaaaa');
    final missing = p.join(temp.path, 'bbbbbbbbbbb.m4a');
    await repository.writeIndex({
      'aaaaaaaaaaa': track(videoId: 'aaaaaaaaaaa', path: present.path),
      'bbbbbbbbbbb': track(videoId: 'bbbbbbbbbbb', path: missing),
    });

    final loaded = await repository.readIndex();
    expect(loaded.keys, ['aaaaaaaaaaa']);
  });

  test('a corrupt index reads as empty instead of throwing', () async {
    await File(repository.indexFile.path).writeAsString('{not json');
    expect(await repository.readIndex(), isEmpty);

    await File(repository.indexFile.path).writeAsString('[1, 2, 3]');
    expect(await repository.readIndex(), isEmpty);
  });

  test('a missing index reads as empty', () async {
    expect(await repository.readIndex(), isEmpty);
  });

  test('findAudioFile ignores partials and keeps the largest file', () async {
    final part = writeAudio('ccccccccccc', extension: 'm4a.part', size: 10);
    final small = writeAudio('ccccccccccc', extension: 'webm', size: 5);
    final big = writeAudio('ccccccccccc', extension: 'm4a', size: 900);

    final found = await repository.findAudioFile('ccccccccccc');

    expect(found, isNotNull);
    expect(found!.path, big.path);
    expect(part.existsSync(), isFalse);
    expect(small.existsSync(), isFalse);
  });

  test('findAudioFile returns null when only partials exist', () async {
    writeAudio('ddddddddddd', extension: 'm4a.part');
    expect(await repository.findAudioFile('ddddddddddd'), isNull);
  });

  test('findAudioFile never mistakes a cover sidecar for media', () async {
    final cover = writeAudio('aaaaaaaaaaa', extension: 'webp', size: 800);
    final audio = writeAudio('aaaaaaaaaaa', extension: 'm4a', size: 100);

    final found = await repository.findAudioFile('aaaaaaaaaaa');

    expect(found, isNotNull);
    expect(found!.path, audio.path);
    // The sidecar is kept for the UI, not deleted as a stale leftover.
    expect(cover.existsSync(), isTrue);
  });

  test('findArtworkFile finds the thumbnail sidecar', () async {
    writeAudio('bbbbbbbbbbb', extension: 'm4a', size: 100);
    final cover = writeAudio('bbbbbbbbbbb', extension: 'jpg', size: 20);

    final found = await repository.findArtworkFile('bbbbbbbbbbb');

    expect(found, isNotNull);
    expect(found!.path, cover.path);
    expect(await repository.findArtworkFile('nnnnnnnnnnn'), isNull);
  });

  test('deleteFiles removes one video id and nothing else', () async {
    final keep = writeAudio('eeeeeeeeeee');
    final part = writeAudio('fffffffffff', extension: 'm4a.part');
    final finalFile = writeAudio('fffffffffff');

    await repository.deleteFiles('fffffffffff');

    expect(keep.existsSync(), isTrue);
    expect(part.existsSync(), isFalse);
    expect(finalFile.existsSync(), isFalse);
  });

  test('an index with an unknown shape is tolerated', () async {
    await File(
      repository.indexFile.path,
    ).writeAsString(jsonEncode({'version': 1, 'tracks': 'nope'}));
    expect(await repository.readIndex(), isEmpty);
  });
}
