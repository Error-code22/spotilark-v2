import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:spotilark/features/library/data/audio_metadata.dart';

// ── Byte fixtures ──────────────────────────────────────────────────────────

List<int> _be16(int v) => [(v >> 8) & 0xFF, v & 0xFF];

List<int> _be24(int v) => [(v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];

List<int> _be32(int v) => [
  (v >> 24) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 8) & 0xFF,
  v & 0xFF,
];

List<int> _be64(int v) => [..._be32(v >> 32), ..._be32(v & 0xFFFFFFFF)];

List<int> _le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

List<int> _le32(int v) => [
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];

List<int> _le64(int v) => [..._le32(v & 0xFFFFFFFF), ..._le32(v >> 32)];

List<int> _syncsafe(int v) => [
  (v >> 21) & 0x7F,
  (v >> 14) & 0x7F,
  (v >> 7) & 0x7F,
  v & 0x7F,
];

List<int> _latin1(String value) => latin1.encode(value);

List<int> _utf8(String value) => utf8.encode(value);

final _jpegBytes = <int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 0xFF, 0xD9];
final _pngBytes = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  9,
  9,
  9,
];

Uint8List _bytes(List<int> value) => Uint8List.fromList(value);

List<int> _id3Frame(String id, List<int> payload, {bool v24 = false}) => [
  ..._latin1(id),
  ...(v24 ? _syncsafe(payload.length) : _be32(payload.length)),
  0,
  0,
  ...payload,
];

List<int> _id3Text(String id, String value, {bool v24 = false}) =>
    _id3Frame(id, [3, ..._utf8(value)], v24: v24);

List<int> _id3Utf16Text(String id, String value) => _id3Frame(id, [
  1,
  0xFF,
  0xFE,
  for (final unit in value.codeUnits) ...[unit & 0xFF, (unit >> 8) & 0xFF],
  0,
  0,
]);

List<int> _apic(String mime, List<int> image, {String description = ''}) =>
    _id3Frame('APIC', [
      0,
      ..._latin1(mime),
      0,
      3, // front cover
      ..._latin1(description),
      0,
      ...image,
    ]);

List<int> _id3Tag(List<List<int>> frames, {int major = 3, int flags = 0}) {
  final body = frames.expand((frame) => frame).toList();
  return [
    0x49,
    0x44,
    0x33,
    major,
    0,
    flags,
    ..._syncsafe(body.length),
    ...body,
  ];
}

List<int> _box(String type, List<int> payload) => [
  ..._be32(8 + payload.length),
  ..._latin1(type),
  ...payload,
];

List<int> _fullBox(String type, int version, int flags, List<int> payload) =>
    _box(type, [
      version,
      (flags >> 16) & 0xFF,
      (flags >> 8) & 0xFF,
      flags & 0xFF,
      ...payload,
    ]);

List<int> _mp4Text(String type, String value) =>
    _box(type, _box('data', [..._be32(1), 0, 0, 0, 0, ..._utf8(value)]));

List<int> _mp4Covr(List<int> image, {int dataType = 14}) =>
    _box('covr', _box('data', [..._be32(dataType), 0, 0, 0, 0, ...image]));

List<int> _mp4MvhdV0({required int timescale, required int duration}) =>
    _fullBox('mvhd', 0, 0, [
      ..._be32(0), // creation
      ..._be32(0), // modification
      ..._be32(timescale),
      ..._be32(duration),
    ]);

List<int> _mp4MvhdV1({required int timescale, required int duration}) =>
    _fullBox('mvhd', 1, 0, [
      ..._be64(0),
      ..._be64(0),
      ..._be32(timescale),
      ..._be64(duration),
    ]);

List<int> _mp4Ilst(List<List<int>> items) =>
    _box('ilst', items.expand((item) => item).toList());

List<int> _mp4Moov({required List<int> mvhd, List<int>? ilst}) => _box('moov', [
  ...mvhd,
  if (ilst != null) ..._box('udta', _fullBox('meta', 0, 0, ilst)),
]);

List<int> _ftyp() => _box('ftyp', [..._latin1('M4A '), ..._be32(0)]);

List<int> _streamInfo({
  required int sampleRate,
  required int totalSamples,
  int channels = 2,
  int bitsPerSample = 16,
}) {
  final packed =
      (BigInt.from(sampleRate) << 44) |
      (BigInt.from(channels) << 41) |
      (BigInt.from(bitsPerSample) << 36) |
      BigInt.from(totalSamples);
  final packedBytes = <int>[
    for (var shift = 56; shift >= 0; shift -= 8)
      ((packed >> shift) & BigInt.from(0xFF)).toInt(),
  ];
  return [
    ..._be16(4096), // min block
    ..._be16(4096), // max block
    ..._be24(0), // min frame
    ..._be24(0), // max frame
    ...packedBytes,
    ...List.filled(16, 0), // MD5 signature
  ];
}

List<int> _flacBlock(int type, List<int> payload, {bool last = false}) => [
  (last ? 0x80 : 0) | type,
  ..._be24(payload.length),
  ...payload,
];

List<int> _vorbisComment(List<String> entries, {String vendor = 'spotilark'}) {
  final out = <int>[..._le32(vendor.length), ..._utf8(vendor)];
  out.addAll(_le32(entries.length));
  for (final entry in entries) {
    out.addAll([..._le32(utf8.encode(entry).length), ..._utf8(entry)]);
  }
  return out;
}

List<int> _flacPicture({
  required String mime,
  required List<int> image,
  int type = 3,
}) => [
  ..._be32(type),
  ..._be32(mime.length),
  ..._latin1(mime),
  ..._be32(0), // empty description
  ..._be32(300), // width
  ..._be32(300), // height
  ..._be32(24), // depth
  ..._be32(0), // palette colours
  ..._be32(image.length),
  ...image,
];

List<int> _flacFile({
  required List<int> streamInfo,
  List<String> tags = const [],
  List<int>? picture,
  bool withComments = true,
}) {
  final blocks = <List<int>>[_flacBlock(0, streamInfo)];
  if (withComments) {
    blocks.add(_flacBlock(4, _vorbisComment(tags)));
  }
  if (picture != null) {
    blocks.add(_flacBlock(6, picture, last: true));
  } else {
    blocks[blocks.length - 1] = _flacBlock(
      withComments ? 4 : 0,
      withComments ? _vorbisComment(tags) : streamInfo,
      last: true,
    );
  }
  return [
    0x66,
    0x4C,
    0x61,
    0x43, // fLaC
    ...blocks.expand((block) => block),
  ];
}

List<int> _oggPage(
  List<int> packet, {
  int granule = 0,
  int headerType = 0,
  int sequence = 0,
}) => [
  0x4F,
  0x67,
  0x67,
  0x53,
  0,
  headerType,
  ..._le64(granule),
  ..._le32(1),
  ..._le32(sequence),
  ..._le32(0),
  1,
  packet.length,
  ...packet,
];

List<int> _oggLastPage(int granule) => [
  0x4F,
  0x67,
  0x67,
  0x53,
  0,
  4,
  ..._le64(granule),
  ..._le32(1),
  ..._le32(9),
  ..._le32(0),
  0,
];

List<int> _vorbisIdHeader({int sampleRate = 44100, int bitrate = 128000}) => [
  1,
  ..._latin1('vorbis'),
  ..._le32(0),
  2,
  ..._le32(sampleRate),
  ..._le32(0),
  ..._le32(bitrate),
  ..._le32(0),
  0xB8,
  1,
];

List<int> _vorbisCommentHeader(List<String> entries) => [
  3,
  ..._latin1('vorbis'),
  ..._vorbisComment(entries),
  1,
];

List<int> _opusHead({int preSkip = 312, int sampleRate = 48000}) => [
  ..._latin1('OpusHead'),
  1,
  2,
  ..._le16(preSkip),
  ..._le32(sampleRate),
  ..._le16(0),
  0,
];

List<int> _opusTags(List<String> entries) => [
  ..._latin1('OpusTags'),
  ..._vorbisComment(entries),
];

List<int> _oggFile(List<List<int>> packets, {int? tailGranule}) {
  final pages = <int>[];
  for (var i = 0; i < packets.length; i++) {
    pages.addAll(_oggPage(packets[i], sequence: i));
  }
  if (tailGranule != null) pages.addAll(_oggLastPage(tailGranule));
  return pages;
}

AudioMetadata _parse(
  List<int> bytes, {
  String fileName = 'song.mp3',
  List<int>? tail,
}) => parseAudioMetadata(
  header: _bytes(bytes),
  tail: tail == null ? null : _bytes(tail),
  fileName: fileName,
  fileSizeBytes: bytes.length,
);

void main() {
  group('file-name fallback', () {
    test('splits "01 - Artist - Title"', () {
      final meta = fallbackFromFileName('01 - Queen - Jazz.mp3');
      expect(meta.title, 'Jazz');
      expect(meta.artist, 'Queen');
      expect(meta.trackNumber, 1);
      expect(meta.mimeType, 'audio/mpeg');
    });

    test('splits an en dash and strips underscores', () {
      final meta = fallbackFromFileName('M83 – Midnight_City.flac');
      expect(meta.artist, 'M83');
      expect(meta.title, 'Midnight City');
      expect(meta.mimeType, 'audio/flac');
    });

    test('handles a bare "03.Title" track prefix', () {
      final meta = fallbackFromFileName('03.Title.ogg');
      expect(meta.trackNumber, 3);
      expect(meta.title, 'Title');
      expect(meta.artist, isNull);
      expect(meta.mimeType, 'audio/ogg');
    });

    test('keeps a plain name as the title', () {
      final meta = fallbackFromFileName('Just A Song.m4a');
      expect(meta.title, 'Just A Song');
      expect(meta.artist, isNull);
      expect(meta.trackNumber, isNull);
      expect(meta.mimeType, 'audio/mp4');
    });

    test('returns empty metadata when nothing is usable', () {
      expect(fallbackFromFileName('.mp3').title, isNull);
      expect(fallbackFromFileName('   ').isEmpty, isTrue);
      expect(fallbackFromFileName('').isEmpty, isTrue);
    });

    test('maps extensions, case-insensitively', () {
      expect(mimeTypeForFileName('a.MP3'), 'audio/mpeg');
      expect(mimeTypeForFileName('a.aac'), 'audio/aac');
      expect(mimeTypeForFileName('a.oga'), 'audio/ogg');
      expect(mimeTypeForFileName('a.opus'), 'audio/opus');
      expect(mimeTypeForFileName('a.wav'), 'audio/wav');
      expect(mimeTypeForFileName('a.wma'), 'audio/x-ms-wma');
      expect(mimeTypeForFileName('a.aiff'), 'audio/aiff');
      expect(mimeTypeForFileName('a.mka'), 'audio/x-matroska');
      expect(mimeTypeForFileName('a.webm'), 'audio/webm');
      expect(mimeTypeForFileName('a.txt'), isNull);
      expect(mimeTypeForFileName('no-extension'), isNull);
      expect(mimeTypeForFileName('trailing.'), isNull);
    });
  });

  group('ID3v2', () {
    test('reads v2.3 text frames and embedded APIC artwork', () {
      final file = _id3Tag([
        _id3Text('TIT2', 'Bohemian Rhapsody'),
        _id3Text('TPE1', 'Queen'),
        _id3Text('TALB', 'A Night at the Opera'),
        _id3Text('TPE2', 'Queen'),
        _id3Text('TDRC', '1975-11-21'),
        _id3Text('TRCK', '11/12'),
        _id3Text('TCON', 'Rock'),
        _apic('image/jpeg', _jpegBytes),
      ]);

      final meta = _parse(file, fileName: 'opera.mp3');

      expect(meta.title, 'Bohemian Rhapsody');
      expect(meta.artist, 'Queen');
      expect(meta.album, 'A Night at the Opera');
      expect(meta.albumArtist, 'Queen');
      expect(meta.year, 1975);
      expect(meta.trackNumber, 11);
      expect(meta.genre, 'Rock');
      expect(meta.mimeType, 'audio/mpeg');
      expect(meta.artwork, _jpegBytes);
      expect(meta.artworkMimeType, 'image/jpeg');
    });

    test('reads v2.4 syncsafe frame sizes', () {
      final file = _id3Tag([
        _id3Text('TIT2', 'X' * 200, v24: true),
        _id3Text('TPE1', 'Artist', v24: true),
        _id3Text('TALB', 'Album', v24: true),
      ], major: 4);

      final meta = _parse(file);

      expect(meta.title, 'X' * 200);
      expect(meta.artist, 'Artist');
      expect(meta.album, 'Album');
    });

    test('decodes UTF-16 text with a little-endian BOM', () {
      final meta = _parse(_id3Tag([_id3Utf16Text('TIT2', 'Café Del Mar')]));
      expect(meta.title, 'Café Del Mar');
    });

    test('falls back to the album artist when TPE1 is absent', () {
      final meta = _parse(
        _id3Tag([_id3Text('TIT2', 'Song'), _id3Text('TPE2', 'Various')]),
      );
      expect(meta.artist, 'Various');
      expect(meta.albumArtist, 'Various');
    });

    test('estimates duration from the first MPEG frame after the tag', () {
      final file = [
        ..._id3Tag([_id3Text('TIT2', 'Song')]),
        0xFF,
        0xFB,
        0x90,
        0x00,
        ...List.filled(64, 0),
      ];
      final tagLength = file.length - 68;

      final meta = parseAudioMetadata(
        header: _bytes(file),
        tail: null,
        fileName: 'song.mp3',
        fileSizeBytes: 500000,
      );

      expect(meta.bitrate, 128000);
      expect(
        meta.durationMs,
        ((500000 - tagLength) * 8 * 1000 / 128000).round(),
      );
    });

    test('a corrupt tag body never loses the row', () {
      final file = [
        0x49,
        0x44,
        0x33,
        3,
        0,
        0,
        ..._syncsafe(1000), // claims far more bytes than exist
        ..._latin1('TIT2'),
        ..._be32(4),
        0,
        0,
        0,
      ];

      final meta = _parse(file, fileName: '01 - Artist - Title.mp3');

      expect(meta.title, 'Title');
      expect(meta.artist, 'Artist');
    });
  });

  group('MP4 / M4A', () {
    test('reads ilst tags, cover art and the v0 duration', () {
      final file = [
        ..._ftyp(),
        ..._mp4Moov(
          mvhd: _mp4MvhdV0(timescale: 1000, duration: 240000),
          ilst: _mp4Ilst([
            _mp4Text('\u00A9nam', 'Song'),
            _mp4Text('\u00A9ART', 'Band'),
            _mp4Text('\u00A9alb', 'Record'),
            _mp4Text('aART', 'Band'),
            _mp4Text('\u00A9day', '2003-04-01'),
            _mp4Text('\u00A9gen', 'Jazz'),
            _box(
              'trkn',
              _box('data', [
                ..._be32(0),
                0,
                0,
                0,
                0,
                0,
                0, // trkn reserved
                ..._be16(7),
                ..._be16(12),
              ]),
            ),
            _mp4Covr(_pngBytes),
          ]),
        ),
      ];

      final meta = _parse(file, fileName: 'song.m4a');

      expect(meta.title, 'Song');
      expect(meta.artist, 'Band');
      expect(meta.album, 'Record');
      expect(meta.albumArtist, 'Band');
      expect(meta.year, 2003);
      expect(meta.trackNumber, 7);
      expect(meta.genre, 'Jazz');
      expect(meta.durationMs, 240000);
      expect(meta.mimeType, 'audio/mp4');
      expect(meta.artwork, _pngBytes);
      expect(meta.artworkMimeType, 'image/png');
    });

    test('reads the v1 64-bit duration', () {
      final file = [
        ..._ftyp(),
        ..._mp4Moov(mvhd: _mp4MvhdV1(timescale: 44100, duration: 44100 * 95)),
      ];

      final meta = _parse(file, fileName: 'song.m4a');

      expect(meta.durationMs, 95000);
    });

    test('finds a moov moved to the end of the file', () {
      final moov = _mp4Moov(
        mvhd: _mp4MvhdV0(timescale: 1000, duration: 120000),
        ilst: _mp4Ilst([_mp4Text('\u00A9nam', 'Tail Song')]),
      );
      final header = _ftyp();
      final tail = [...List.filled(40, 0xAA), ...moov];

      final meta = parseAudioMetadata(
        header: _bytes(header),
        tail: _bytes(tail),
        fileName: 'tail.m4a',
        fileSizeBytes: header.length + tail.length,
      );

      expect(meta.title, 'Tail Song');
      expect(meta.durationMs, 120000);
    });

    test('a moov split across the tail-window edge is still read', () {
      final moov = _mp4Moov(mvhd: _mp4MvhdV0(timescale: 1000, duration: 90000));
      // Drop the first four bytes of the moov size header: the marker scan
      // must resynchronise on `moov` itself and clamp the truncated box.
      final tail = moov.sublist(4);

      final meta = parseAudioMetadata(
        header: _bytes(_ftyp()),
        tail: _bytes(tail),
        fileName: 'truncated.m4a',
        fileSizeBytes: 100000,
      );

      expect(meta.durationMs, 90000);
    });

    test('a non-audio MP4 with no tags yields the file-name fallback', () {
      final file = [
        ..._ftyp(),
        ..._box('moov', _mp4MvhdV0(timescale: 1000, duration: 0)),
      ];
      final meta = _parse(file, fileName: 'Clip.mp4');
      expect(meta.title, 'Clip');
    });
  });

  group('FLAC', () {
    test('reads STREAMINFO duration, comments, and a PICTURE block', () {
      final file = _flacFile(
        streamInfo: _streamInfo(sampleRate: 44100, totalSamples: 441000),
        tags: [
          'TITLE=Song',
          'ARTIST=Band',
          'ALBUM=Record',
          'ALBUMARTIST=Band',
          'DATE=2001-02-03',
          'TRACKNUMBER=4/9',
          'GENRE=Rock',
          'COMMENT=ignored',
        ],
        picture: _flacPicture(mime: 'image/jpeg', image: _jpegBytes),
      );

      final meta = parseAudioMetadata(
        header: _bytes(file),
        tail: null,
        fileName: 'song.flac',
        fileSizeBytes: 500000,
      );

      expect(meta.title, 'Song');
      expect(meta.artist, 'Band');
      expect(meta.album, 'Record');
      expect(meta.albumArtist, 'Band');
      expect(meta.year, 2001);
      expect(meta.trackNumber, 4);
      expect(meta.genre, 'Rock');
      expect(meta.durationMs, 10000);
      expect(meta.bitrate, 400000);
      expect(meta.mimeType, 'audio/flac');
      expect(meta.artwork, _jpegBytes);
      expect(meta.artworkMimeType, 'image/jpeg');
    });

    test('reads a base64 METADATA_BLOCK_PICTURE comment', () {
      final encoded = base64.encode(
        _flacPicture(mime: 'image/png', image: _pngBytes),
      );
      final file = _flacFile(
        streamInfo: _streamInfo(sampleRate: 48000, totalSamples: 48000),
        tags: ['TITLE=Song', 'METADATA_BLOCK_PICTURE=$encoded'],
      );

      final meta = _parse(file, fileName: 'song.flac');

      expect(meta.artwork, _pngBytes);
      expect(meta.artworkMimeType, 'image/png');
      expect(meta.durationMs, 1000);
    });

    test('survives a corrupt picture block', () {
      final file = _flacFile(
        streamInfo: _streamInfo(sampleRate: 44100, totalSamples: 44100),
        tags: ['TITLE=Song'],
        picture: [0, 0, 0, 3],
      );

      final meta = _parse(file, fileName: 'song.flac');

      expect(meta.title, 'Song');
      expect(meta.artwork, isNull);
    });
  });

  group('Ogg', () {
    test('reads Vorbis comments and the last-page granule duration', () {
      final header = _oggFile([
        _vorbisIdHeader(),
        _vorbisCommentHeader(['TITLE=Song', 'ARTIST=Band', 'ALBUM=Record']),
      ]);

      final meta = parseAudioMetadata(
        header: _bytes(header),
        tail: _bytes(_oggLastPage(441000)),
        fileName: 'song.ogg',
        fileSizeBytes: 600000,
      );

      expect(meta.title, 'Song');
      expect(meta.artist, 'Band');
      expect(meta.album, 'Record');
      expect(meta.durationMs, 10000);
      expect(meta.bitrate, 128000);
      expect(meta.mimeType, 'audio/ogg');
    });

    test('Opus subtracts the pre-skip from the granule position', () {
      final header = _oggFile([
        _opusHead(),
        _opusTags(['TITLE=Opus Song', 'ARTIST=Band']),
      ]);

      final meta = parseAudioMetadata(
        header: _bytes(header),
        tail: _bytes(_oggLastPage(96312)),
        fileName: 'song.opus',
        fileSizeBytes: 30000,
      );

      expect(meta.title, 'Opus Song');
      expect(meta.durationMs, 2000);
      expect(meta.mimeType, 'audio/opus');
    });

    test('tags alone still produce a row without a tail window', () {
      final header = _oggFile([
        _vorbisIdHeader(),
        _vorbisCommentHeader(['TITLE=Song']),
      ]);

      final meta = parseAudioMetadata(
        header: _bytes(header),
        tail: null,
        fileName: 'song.ogg',
        fileSizeBytes: 600000,
      );

      expect(meta.title, 'Song');
      expect(meta.durationMs, isNull);
    });
  });

  group('raw MPEG', () {
    test('estimates duration and bitrate without any tag', () {
      final file = [0xFF, 0xFB, 0x90, 0x00, ...List.filled(128, 0)];

      final meta = parseAudioMetadata(
        header: _bytes(file),
        tail: null,
        fileName: 'Song.mp3',
        fileSizeBytes: 1000000,
      );

      expect(meta.bitrate, 128000);
      expect(meta.durationMs, 62500);
      expect(meta.mimeType, 'audio/mpeg');
      expect(meta.title, isNull);
    });

    test('detects an ADTS AAC file by its extension', () {
      final file = [0xFF, 0xF1, 0x50, 0x80, ...List.filled(64, 0)];

      final meta = _parse(file, fileName: 'Song.aac');

      expect(meta.mimeType, 'audio/aac');
    });
  });

  group('robustness', () {
    test('garbage bytes fall back to the file name', () {
      final meta = _parse([0, 0, 0, 0], fileName: '01 - Artist - Title.mp3');
      expect(meta.title, 'Title');
      expect(meta.artist, 'Artist');
    });

    test('an empty buffer falls back to the file name', () {
      final meta = _parse([], fileName: 'Song.mp3');
      expect(meta.title, 'Song');
      expect(meta.mimeType, 'audio/mpeg');
    });

    test('unknown containers still get a file-name title', () {
      final meta = _parse(
        _latin1('not really audio at all'),
        fileName: 'Mystery.wav',
      );
      expect(meta.title, 'Mystery');
      expect(meta.mimeType, 'audio/wav');
    });
  });

  group('readMetadataFromFile', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('spotilark_metadata_test');
    });

    tearDown(() async {
      try {
        await temp.delete(recursive: true);
      } catch (_) {
        // Best effort on Windows file locks.
      }
    });

    test('reads a tagged file from disk', () async {
      final file = File(p.join(temp.path, '01 - Queen - Jazz.mp3'));
      await file.writeAsBytes(
        _id3Tag([
          _id3Text('TIT2', 'Jazz'),
          _id3Text('TPE1', 'Queen'),
          _apic('image/jpeg', _jpegBytes),
        ]),
      );

      final meta = await readMetadataFromFile(file.path);

      expect(meta, isNotNull);
      expect(meta!.title, 'Jazz');
      expect(meta.artist, 'Queen');
      expect(meta.artwork, _jpegBytes);
    });

    test('returns null for a missing file', () async {
      final meta = await readMetadataFromFile(
        p.join(temp.path, 'does-not-exist.mp3'),
      );
      expect(meta, isNull);
    });

    test('a readable file with no tags returns the fallback', () async {
      final file = File(p.join(temp.path, 'Artist - Title.ogg'));
      await file.writeAsBytes(_bytes([1, 2, 3, 4]));

      final meta = await readMetadataFromFile(file.path);

      expect(meta, isNotNull);
      expect(meta!.title, 'Title');
      expect(meta.artist, 'Artist');
    });
  });
}
