import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart' show Track;
import 'package:spotilark/features/library/data/duplicate_finder.dart';

Track track({
  int id = 1,
  String title = 'Midnight City',
  String artist = 'M83',
  int durationMs = 243000,
  int? bitrate = 320,
  int sizeBytes = 9000000,
  String mimeType = 'audio/mpeg',
  String fileName = 'song.mp3',
  bool isVideo = false,
  bool isDeleted = false,
  bool isUserHidden = false,
}) => Track(
  id: id,
  title: title,
  artist: artist,
  album: '',
  durationMs: durationMs,
  sizeBytes: sizeBytes,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: mimeType,
  bitrate: bitrate,
  isVideo: isVideo,
  isHidden: false,
  isHiddenSuppressed: false,
  isDeleted: isDeleted,
  isUserHidden: isUserHidden,
  playCount: 0,
  isFavorite: false,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  folderPath: '/music',
  fileName: fileName,
);

void main() {
  test('groups two copies and keeps the higher bitrate', () {
    final groups = findDuplicates([
      track(id: 1, bitrate: 192, sizeBytes: 6000000),
      track(id: 2, bitrate: 320, sizeBytes: 9000000),
    ]);

    expect(groups, hasLength(1));
    expect(groups.single.tracks.map((t) => t.id), [2, 1]);
    expect(groups.single.suggested.id, 2);
    expect(groups.single.extraCopies, 1);
    expect(groups.single.wastedBytes, 6000000);
  });

  test('lossless wins even when the lossy copy reports a bigger bitrate', () {
    final groups = findDuplicates([
      track(id: 1, mimeType: 'audio/mpeg', bitrate: 320, fileName: 'a.mp3'),
      track(id: 2, mimeType: 'audio/flac', bitrate: 1411, fileName: 'a.flac'),
    ]);

    expect(groups.single.suggested.id, 2);
    expect(isLossless(groups.single.tracks.first), isTrue);
  });

  test('duration tolerance joins close encodes but not radio edits', () {
    final close = findDuplicates([
      track(id: 1, durationMs: 243000),
      track(id: 2, durationMs: 245100),
    ]);
    expect(close, hasLength(1));

    final far = findDuplicates([
      track(id: 1, durationMs: 243000),
      track(id: 2, durationMs: 249000),
    ]);
    expect(far, isEmpty);
  });

  test('three copies in one group keep exactly one', () {
    final groups = findDuplicates([
      track(id: 1, bitrate: 128, sizeBytes: 1000),
      track(id: 2, bitrate: 320, sizeBytes: 3000),
      track(id: 3, bitrate: 256, sizeBytes: 2000),
    ]);

    expect(groups.single.tracks.map((t) => t.id), [2, 3, 1]);
    expect(groups.single.extraCopies, 2);
    expect(groups.single.wastedBytes, 3000);
  });

  test('case and whitespace are ignored when matching', () {
    final groups = findDuplicates([
      track(id: 1, title: 'Midnight  City', artist: 'M83'),
      track(id: 2, title: 'midnight city', artist: 'm83'),
    ]);

    expect(groups, hasLength(1));
    expect(groups.single.extraCopies, 1);
  });

  test('bracketed versions are not merged', () {
    final groups = findDuplicates([
      track(id: 1, title: 'Midnight City'),
      track(id: 2, title: 'Midnight City (Live)'),
    ]);

    expect(groups, isEmpty);
  });

  test('videos, deleted rows and hidden rows never appear', () {
    final groups = findDuplicates([
      track(id: 1),
      track(id: 2, isVideo: true),
      track(id: 3, isDeleted: true),
      track(id: 4, isUserHidden: true),
    ]);

    expect(groups, isEmpty, reason: 'the only other candidate is excluded');
  });

  test('zero-length files are ignored', () {
    final groups = findDuplicates([
      track(id: 1, durationMs: 0),
      track(id: 2, durationMs: 0),
    ]);

    expect(groups, isEmpty);
  });

  test('a single track is not a duplicate', () {
    expect(findDuplicates([track()]), isEmpty);
    expect(findDuplicates(const []), isEmpty);
  });

  test('groups are ordered by wasted bytes, then title', () {
    final groups = findDuplicates([
      // Small waste: one 1 KB copy.
      track(id: 1, title: 'Small', artist: 'A', sizeBytes: 1000),
      track(id: 2, title: 'Small', artist: 'A', sizeBytes: 500),
      // Big waste: one 8 MB copy.
      track(id: 3, title: 'Big', artist: 'B', sizeBytes: 9000000),
      track(id: 4, title: 'Big', artist: 'B', sizeBytes: 1000000),
    ]);

    expect(groups.map((g) => g.title), ['Big', 'Small']);
  });

  test('the kept file does not depend on input order', () {
    final one = track(id: 1, bitrate: 320);
    final two = track(id: 2, bitrate: 128);

    final forward = findDuplicates([one, two]).single.suggested.id;
    final reverse = findDuplicates([two, one]).single.suggested.id;

    expect(forward, 1);
    expect(reverse, 1);
  });

  test('equal quality falls back to the lower id for a stable choice', () {
    final groups = findDuplicates([
      track(id: 9, bitrate: 320),
      track(id: 4, bitrate: 320),
    ]);

    expect(groups.single.suggested.id, 4);
  });
}
