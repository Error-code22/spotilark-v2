/// Pure-Dart audio metadata: tags, duration and embedded cover art.
///
/// No plugin, no native code — the desktop scanner reads the bytes itself so
/// the same code path works on Windows, Linux and Android. The parser is
/// deliberately forgiving: a file with a broken tag block still yields a row
/// (the file-name fallback), because a library that silently drops songs is
/// worse than one that shows a slightly wrong title.
///
/// Supported containers:
///   * MP3 / AAC — ID3v2.3/2.4 (TIT2, TPE1, TALB, TPE2, TDRC, TRCK, TCON,
///     APIC) plus an MPEG frame-header duration estimate.
///   * MP4 / M4A — `moov/udta/meta/ilst` atoms (©nam, ©ART, ©alb, aART,
///     ©day, trkn, covr) plus `mvhd` for the duration.
///   * FLAC — METADATA_BLOCK_VORBIS_COMMENT + PICTURE, STREAMINFO for the
///     duration.
///   * Ogg (Vorbis / Opus) — the Vorbis comment header and the last page's
///     granule position for the duration.
///
/// Everything else falls back to the file name.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Tags and technical information read from one audio file.
class AudioMetadata {
  const AudioMetadata({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.year,
    this.trackNumber,
    this.genre,
    this.durationMs,
    this.bitrate,
    this.mimeType,
    this.artwork,
    this.artworkMimeType,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final int? year;
  final int? trackNumber;
  final String? genre;

  /// Playing time in milliseconds; null when it could not be determined.
  final int? durationMs;

  /// Bitrate in bits per second; null when unknown.
  final int? bitrate;

  /// MIME type guessed from the container (e.g. `audio/mpeg`).
  final String? mimeType;

  /// Embedded cover art bytes, when the file carries any.
  final Uint8List? artwork;

  /// MIME type of [artwork] (e.g. `image/jpeg`).
  final String? artworkMimeType;

  /// True when nothing usable was read — the caller should fall back to the
  /// file name.
  bool get isEmpty =>
      (title == null || title!.trim().isEmpty) &&
      (artist == null || artist!.trim().isEmpty) &&
      (album == null || album!.trim().isEmpty) &&
      durationMs == null;
}

/// How much of the start of a file the parser sees.
const _headerWindow = 256 * 1024;

/// How much of the end of a file the parser sees (Ogg granule, MP4 `moov`).
const _tailWindow = 64 * 1024;

/// Reads tags, duration and cover art from a file on disk.
///
/// Returns null only when the file cannot be opened at all. A readable file
/// with no tags returns the file-name fallback metadata, never null.
///
/// Only a window at each end of the file is read: tags live at the start and
/// a few containers keep an index at the end, so a 2 GB video never has to be
/// loaded into memory.
Future<AudioMetadata?> readMetadataFromFile(String path) async {
  final name = _baseName(path);
  final RandomAccessFile handle;
  try {
    handle = await File(path).open();
  } catch (_) {
    return null;
  }
  try {
    final length = await handle.length();
    final headerLength = length < _headerWindow ? length : _headerWindow;
    final header = await handle.read(headerLength);
    Uint8List? tail;
    if (length > headerLength + _tailWindow) {
      await handle.setPosition(length - _tailWindow);
      final read = await handle.read(_tailWindow);
      if (read.isNotEmpty) tail = read;
    }
    return parseAudioMetadata(
      header: header,
      tail: tail,
      fileName: name,
      fileSizeBytes: length,
    );
  } catch (_) {
    // A file that opened but cannot be read still deserves a row.
    return fallbackFromFileName(name);
  } finally {
    try {
      await handle.close();
    } catch (_) {
      // Nothing else can be done about a failing close.
    }
  }
}

/// Pure parser over bytes already read from a file.
///
/// [header] is the first chunk of the file (ID3 frames, MP4 `ftyp`/`moov`
/// and FLAC metadata blocks live there), [tail] the last chunk (the Ogg
/// granule position does), [fileName] the base name used for the fallback
/// and [fileSizeBytes] the total size.
AudioMetadata parseAudioMetadata({
  required Uint8List header,
  required Uint8List? tail,
  required String fileName,
  required int fileSizeBytes,
}) {
  try {
    if (_startsWith(header, 0, 'ID3')) {
      final meta = _parseId3(header, fileSizeBytes);
      if (meta != null) {
        return _normalise(meta, fileName, 'audio/mpeg');
      }
    }
    if (header.length >= 8 && _startsWith(header, 4, 'ftyp')) {
      var meta = _parseMp4(header, lenient: false);
      if (meta == null && tail != null) {
        // A non-faststart MP4 keeps `moov` at the end of the file.
        meta = _parseMp4(tail, lenient: true);
      }
      if (meta != null) return _normalise(meta, fileName, 'audio/mp4');
    }
    if (_startsWith(header, 0, 'fLaC')) {
      final meta = _parseFlac(header, fileSizeBytes);
      if (meta != null) return _normalise(meta, fileName, 'audio/flac');
    }
    if (_startsWith(header, 0, 'OggS')) {
      final meta = _parseOgg(header, tail, fileSizeBytes);
      if (meta != null) {
        return _normalise(meta, fileName, meta.mimeType ?? 'audio/ogg');
      }
    }
    // Raw MPEG audio with no ID3 tag at all.
    final mpeg = _parseMpeg(header, fileSizeBytes);
    if (mpeg != null) return _normalise(mpeg, fileName, 'audio/mpeg');
  } catch (_) {
    // A malformed container must not lose the row.
  }
  return fallbackFromFileName(fileName);
}

/// Last-resort metadata built from a file name.
///
/// Recognises the common `"01 - Artist - Title"`, `"Artist - Title"` and
/// `"01. Title"` shapes. Returns an empty [AudioMetadata] when the name
/// carries nothing usable.
AudioMetadata fallbackFromFileName(String fileName) {
  var name = fileName.trim();
  final dot = name.lastIndexOf('.');
  if (dot >= 0) name = name.substring(0, dot);
  name = name.replaceAll('_', ' ').trim();
  if (name.isEmpty) return const AudioMetadata();

  var trackNumber = <int>[];
  // "01 - Artist - Title" / "01. Artist - Title"
  final leading = RegExp(r'^(\d{1,3})\s*[.\-–]\s*(.*)$').firstMatch(name);
  if (leading != null) {
    trackNumber = [int.tryParse(leading.group(1)!) ?? 0];
    name = leading.group(2)!.trim();
  }

  String? artist;
  var title = name;
  final split = RegExp(r'\s+[-–]\s+').firstMatch(name);
  if (split != null) {
    artist = name.substring(0, split.start).trim();
    title = name.substring(split.end).trim();
  }

  if (title.isEmpty) title = name;
  return AudioMetadata(
    title: title.isEmpty ? null : title,
    artist: (artist == null || artist.isEmpty) ? null : artist,
    trackNumber: trackNumber.isEmpty ? null : trackNumber.first,
    mimeType: mimeTypeForFileName(fileName),
  );
}

/// Guesses a MIME type from a file extension.
String? mimeTypeForFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0 || dot == fileName.length - 1) return null;
  final ext = fileName.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'mp4' => 'audio/mp4',
    'aac' => 'audio/aac',
    'flac' => 'audio/flac',
    'ogg' || 'oga' => 'audio/ogg',
    'opus' => 'audio/opus',
    'wav' || 'wave' => 'audio/wav',
    'wma' => 'audio/x-ms-wma',
    'aiff' || 'aif' => 'audio/aiff',
    'mka' => 'audio/x-matroska',
    'webm' => 'audio/webm',
    _ => null,
  };
}

// ── ID3v2 ──────────────────────────────────────────────────────────────────

/// Parses an ID3v2.3/2.4 tag. Returns null when no frame could be read.
AudioMetadata? _parseId3(Uint8List header, int fileSizeBytes) {
  if (header.length < 10) return null;
  final b = _Bytes(header);
  final major = b.u8(3);
  if (major < 3) {
    // ID3v2.2 uses 3-byte frame ids; not supported — the file-name
    // fallback or the MPEG scan takes over.
    return null;
  }
  final flags = b.u8(5);
  final tagSize = _syncSafe(b, 6);
  if (tagSize <= 0) return null;
  final tagEnd = (10 + tagSize).clamp(0, header.length);
  if (tagEnd <= 10) return null;

  var body = header.sublist(10, tagEnd);
  if ((flags & 0x80) != 0) body = _deUnsync(body);

  var pos = 0;
  if ((flags & 0x40) != 0) {
    // Extended header. v2.3's size excludes its own 4 bytes; v2.4's
    // syncsafe size includes them.
    final bodyBytes = _Bytes(body);
    if (major >= 4) {
      pos = body.length >= 4 ? _syncSafe(bodyBytes, 0) : 0;
    } else {
      pos = body.length >= 4 ? 4 + bodyBytes.u32be(0) : 0;
    }
    if (pos < 0 || pos > body.length) pos = 0;
  }

  final bb = _Bytes(body);
  String? title;
  String? artist;
  String? album;
  String? albumArtist;
  String? genre;
  int? year;
  int? trackNumber;
  Uint8List? artwork;
  String? artworkMime;

  while (pos + 10 <= body.length) {
    final id = bb.latin1Str(pos, 4);
    if (!_isFrameId(id)) break;
    final size = major >= 4 ? _syncSafe(bb, pos + 4) : bb.u32be(pos + 4);
    if (size <= 0 || pos + 10 + size > body.length) break;
    final payload = body.sublist(pos + 10, pos + 10 + size);

    if (id == 'TIT2') {
      title ??= _decodeText(payload);
    } else if (id == 'TPE1') {
      artist ??= _decodeText(payload);
    } else if (id == 'TALB') {
      album ??= _decodeText(payload);
    } else if (id == 'TPE2') {
      albumArtist ??= _decodeText(payload);
    } else if (id == 'TDRC') {
      year ??= _yearOf(_decodeText(payload));
    } else if (id == 'TYER') {
      year ??= _yearOf(_decodeText(payload));
    } else if (id == 'TRCK') {
      trackNumber ??= _trackOf(_decodeText(payload));
    } else if (id == 'TCON') {
      genre ??= _decodeText(payload);
    } else if (id == 'APIC') {
      final picture = _parseApic(payload);
      if (picture != null) {
        artwork ??= picture.bytes;
        artworkMime ??= picture.mime;
      }
    }
    pos += 10 + size;
  }

  if (title == null &&
      artist == null &&
      album == null &&
      albumArtist == null &&
      genre == null &&
      year == null &&
      trackNumber == null &&
      artwork == null) {
    return null;
  }

  // The first MPEG frame follows the tag; its bitrate plus the bytes after
  // the tag give a serviceable duration estimate.
  int? durationMs;
  int? bitrate;
  for (var i = tagEnd; i + 4 <= header.length; i++) {
    if (header[i] != 0xFF || (header[i + 1] & 0xE0) != 0xE0) continue;
    final info = _mpegFrameInfo(header, i);
    if (info == null) continue;
    bitrate = info.bitrate;
    if (bitrate != null && bitrate > 0 && fileSizeBytes > i) {
      durationMs = ((fileSizeBytes - i) * 8 * 1000 / bitrate).round();
    }
    break;
  }

  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    trackNumber: trackNumber,
    genre: genre,
    durationMs: durationMs,
    bitrate: bitrate,
    mimeType: 'audio/mpeg',
    artwork: artwork,
    artworkMimeType: artworkMime,
  );
}

/// The text of a `T***` frame: one encoding byte, then the encoded string.
String? _decodeText(Uint8List payload) {
  if (payload.isEmpty) return null;
  return _decodeEncoded(payload.sublist(1), payload[0]);
}

/// Decodes an ID3v2 string in the frame's declared encoding.
String? _decodeEncoded(Uint8List bytes, int encoding) {
  try {
    if (encoding == 1 || encoding == 2) {
      var start = 0;
      var littleEndian = encoding == 1;
      if (encoding == 1 && bytes.length >= 2) {
        if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
          littleEndian = true;
          start = 2;
        } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
          littleEndian = false;
          start = 2;
        }
      }
      final units = <int>[];
      for (var i = start; i + 1 < bytes.length; i += 2) {
        final unit = littleEndian
            ? (bytes[i] | (bytes[i + 1] << 8))
            : ((bytes[i] << 8) | bytes[i + 1]);
        if (unit == 0) break;
        units.add(unit);
      }
      return _clean(String.fromCharCodes(units));
    }
    var end = bytes.length;
    while (end > 0 && bytes[end - 1] == 0) {
      end--;
    }
    if (end <= 0) return null;
    if (encoding == 0) {
      return _clean(latin1.decode(bytes.sublist(0, end), allowInvalid: true));
    }
    return _clean(utf8.decode(bytes.sublist(0, end), allowMalformed: true));
  } catch (_) {
    return null;
  }
}

/// Parses an `APIC` frame into the picture bytes and its MIME type.
({Uint8List bytes, String mime})? _parseApic(Uint8List payload) {
  if (payload.length < 5) return null;
  final encoding = payload[0];
  var pos = 1;

  final mimeStart = pos;
  while (pos < payload.length && payload[pos] != 0) {
    pos++;
  }
  final mime = latin1.decode(
    payload.sublist(mimeStart, pos),
    allowInvalid: true,
  );
  if (pos < payload.length) pos++; // the NUL terminator
  if (pos >= payload.length) return null;
  pos++; // picture type

  pos = _skipTerminated(payload, pos, encoding);
  if (pos >= payload.length) return null;

  final bytes = payload.sublist(pos);
  if (bytes.isEmpty) return null;
  return (bytes: bytes, mime: _imageMime(mime, bytes));
}

/// Skips a NUL-terminated string in the frame's encoding.
int _skipTerminated(Uint8List data, int start, int encoding) {
  if (encoding == 1 || encoding == 2) {
    var i = start;
    while (i + 1 < data.length) {
      if (data[i] == 0 && data[i + 1] == 0) return i + 2;
      i += 2;
    }
    return data.length;
  }
  var i = start;
  while (i < data.length) {
    if (data[i] == 0) return i + 1;
    i++;
  }
  return data.length;
}

/// Reverses ID3 unsynchronisation (`FF 00` back to `FF`).
Uint8List _deUnsync(Uint8List bytes) {
  final out = Uint8List(bytes.length);
  var length = 0;
  for (var i = 0; i < bytes.length; i++) {
    out[length++] = bytes[i];
    if (bytes[i] == 0xFF && i + 1 < bytes.length && bytes[i + 1] == 0x00) {
      i++;
    }
  }
  return Uint8List.sublistView(out, 0, length);
}

// ── MP4 / M4A ──────────────────────────────────────────────────────────────

/// Parses an ISO-BMFF (MP4/M4A) `moov` tree.
AudioMetadata? _parseMp4(Uint8List data, {required bool lenient}) {
  if (data.length < 8) return null;
  final b = _Bytes(data);
  var moov = _findBox(b, 0, data.length, 'moov', lenient: lenient);
  if (moov == null && lenient) {
    // A tail window can start in the middle of an atom, so the box walk
    // begins at a garbage offset. Resynchronise on the `moov` marker.
    moov = _findBoxMarker(b, data, 'moov');
  }
  if (moov == null) return null;

  int? durationMs;
  final mvhd = _findBox(b, moov.start, moov.end, 'mvhd', lenient: lenient);
  if (mvhd != null) {
    final p = mvhd.start;
    final version = p < mvhd.end ? b.u8(p) : 0;
    if (version == 1 && p + 32 <= mvhd.end) {
      final timescale = b.u32be(p + 20);
      final duration = b.u64be(p + 24);
      if (timescale > 0 && duration > 0) {
        durationMs = (duration * 1000 / timescale).round();
      }
    } else if (version == 0 && p + 20 <= mvhd.end) {
      final timescale = b.u32be(p + 12);
      final duration = b.u32be(p + 16);
      if (timescale > 0 && duration > 0) {
        durationMs = (duration * 1000 / timescale).round();
      }
    }
  }

  String? title;
  String? artist;
  String? album;
  String? albumArtist;
  String? genre;
  int? year;
  int? trackNumber;
  Uint8List? artwork;
  String? artworkMime;

  final udta = _findBox(b, moov.start, moov.end, 'udta', lenient: lenient);
  final meta = udta == null
      ? null
      : _findBox(b, udta.start, udta.end, 'meta', lenient: lenient);
  // `meta` is a FullBox: version + flags come before its children.
  final ilst = meta == null
      ? null
      : _findBox(b, meta.start + 4, meta.end, 'ilst', lenient: lenient);

  if (ilst != null) {
    var pos = ilst.start;
    while (pos + 8 <= ilst.end) {
      final size = b.u32be(pos);
      final type = b.latin1Str(pos + 4, 4);
      if (size < 8) break;
      var end = pos + size;
      if (end > ilst.end) {
        if (!lenient) break;
        end = ilst.end;
      }
      final dataBox = _findBox(b, pos + 8, end, 'data', lenient: lenient);
      if (dataBox != null && dataBox.start + 8 <= dataBox.end) {
        final dataType = b.u32be(dataBox.start);
        final payload = data.sublist(dataBox.start + 8, dataBox.end);
        if (type == '\u00A9nam') {
          title ??= _decodeEncoded(payload, 3);
        } else if (type == '\u00A9ART') {
          artist ??= _decodeEncoded(payload, 3);
        } else if (type == '\u00A9alb') {
          album ??= _decodeEncoded(payload, 3);
        } else if (type == 'aART') {
          albumArtist ??= _decodeEncoded(payload, 3);
        } else if (type == '\u00A9day') {
          year ??= _yearOf(_decodeEncoded(payload, 3));
        } else if (type == '\u00A9gen') {
          genre ??= _decodeEncoded(payload, 3);
        } else if (type == 'trkn') {
          if (payload.length >= 4) {
            final number = (payload[2] << 8) | payload[3];
            if (number > 0) trackNumber ??= number;
          }
        } else if (type == 'covr') {
          if (payload.isNotEmpty) {
            artwork ??= payload;
            artworkMime ??= dataType == 14
                ? 'image/png'
                : _imageMime('', payload);
          }
        }
      }
      pos = end;
    }
  }

  if (durationMs == null &&
      title == null &&
      artist == null &&
      album == null &&
      artwork == null) {
    return null;
  }
  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    trackNumber: trackNumber,
    genre: genre,
    durationMs: durationMs,
    mimeType: 'audio/mp4',
    artwork: artwork,
    artworkMimeType: artworkMime,
  );
}

// ── FLAC ───────────────────────────────────────────────────────────────────

/// Parses the FLAC metadata block chain.
AudioMetadata? _parseFlac(Uint8List data, int fileSizeBytes) {
  if (data.length < 8) return null;
  final b = _Bytes(data);
  var pos = 4; // 'fLaC'
  int? sampleRate;
  int? totalSamples;
  String? title;
  String? artist;
  String? album;
  String? albumArtist;
  String? genre;
  int? year;
  int? trackNumber;
  Uint8List? artwork;
  String? artworkMime;
  var sawBlock = false;

  while (pos + 4 <= data.length) {
    final typeAndLast = b.u8(pos);
    final last = (typeAndLast & 0x80) != 0;
    final type = typeAndLast & 0x7F;
    final length = b.u24be(pos + 1);
    final start = pos + 4;
    final end = start + length;
    if (end > data.length) break;
    sawBlock = true;

    if (type == 0 && length >= 34) {
      // STREAMINFO: 20-bit sample rate at bit 80, 36-bit total samples at
      // bit 108.
      final rate =
          (b.u8(start + 10) << 12) |
          (b.u8(start + 11) << 4) |
          (b.u8(start + 12) >> 4);
      final total =
          ((b.u8(start + 13) & 0x0F) << 32) |
          (b.u8(start + 14) << 24) |
          (b.u8(start + 15) << 16) |
          (b.u8(start + 16) << 8) |
          b.u8(start + 17);
      if (rate > 0) sampleRate = rate;
      if (total > 0) totalSamples = total;
    } else if (type == 4) {
      final sink = _TagSink(
        onTitle: (value) => title ??= value,
        onArtist: (value) => artist ??= value,
        onAlbum: (value) => album ??= value,
        onAlbumArtist: (value) => albumArtist ??= value,
        onGenre: (value) => genre ??= value,
        onYear: (value) => year ??= value,
        onTrack: (value) => trackNumber ??= value,
        onPicture: (picture) {
          artwork ??= picture.bytes;
          artworkMime ??= picture.mime;
        },
      );
      _readVorbisComments(b, start, end, sink);
    } else if (type == 6) {
      final picture = _parseFlacPicture(b, start, end);
      if (picture != null) {
        artwork ??= picture.bytes;
        artworkMime ??= picture.mime;
      }
    }

    pos = end;
    if (last) break;
  }

  if (!sawBlock) return null;

  int? durationMs;
  if (sampleRate != null && totalSamples != null && sampleRate > 0) {
    durationMs = (totalSamples * 1000 / sampleRate).round();
  }
  int? bitrate;
  if (durationMs != null && durationMs > 0 && fileSizeBytes > 0) {
    bitrate = (fileSizeBytes * 8 * 1000 / durationMs).round();
  }

  if (title == null &&
      artist == null &&
      album == null &&
      artwork == null &&
      durationMs == null) {
    return null;
  }
  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    trackNumber: trackNumber,
    genre: genre,
    durationMs: durationMs,
    bitrate: bitrate,
    mimeType: 'audio/flac',
    artwork: artwork,
    artworkMimeType: artworkMime,
  );
}

/// Parses one FLAC `PICTURE` block payload.
({Uint8List bytes, String mime})? _parseFlacPicture(
  _Bytes b,
  int start,
  int end,
) {
  var pos = start;
  pos += 4; // picture type
  if (pos + 4 > end) return null;
  final mimeLength = b.u32be(pos);
  pos += 4;
  if (mimeLength < 0 || pos + mimeLength > end) return null;
  final mime = latin1.decode(
    b.data.sublist(pos, pos + mimeLength),
    allowInvalid: true,
  );
  pos += mimeLength;

  if (pos + 4 > end) return null;
  final descriptionLength = b.u32be(pos);
  pos += 4;
  if (descriptionLength < 0 || pos + descriptionLength > end) return null;
  pos += descriptionLength;

  // width, height, colour depth, palette size.
  if (pos + 16 > end) return null;
  pos += 16;

  if (pos + 4 > end) return null;
  final dataLength = b.u32be(pos);
  pos += 4;
  if (dataLength <= 0 || pos + dataLength > end) return null;

  final bytes = b.data.sublist(pos, pos + dataLength);
  return (bytes: bytes, mime: _imageMime(mime, bytes));
}

// ── Ogg (Vorbis / Opus) ────────────────────────────────────────────────────

/// Parses an Ogg Vorbis or Opus stream: comments from the header pages,
/// duration from the last page's granule position.
AudioMetadata? _parseOgg(Uint8List header, Uint8List? tail, int fileSizeBytes) {
  final vorbis = _indexOf(header, const [
    0x01,
    0x76,
    0x6F,
    0x72,
    0x62,
    0x69,
    0x73,
  ]);
  final opus = _indexOf(header, ascii.encode('OpusHead'));

  int? sampleRate;
  int? preSkip;
  int? bitrate;
  String? mime;
  var commentsStart = -1;

  if (vorbis >= 0 && vorbis + 28 <= header.length) {
    sampleRate = _u32le(header, vorbis + 12);
    final nominal = _u32le(header, vorbis + 20);
    bitrate = nominal > 0 ? nominal : null;
    mime = 'audio/ogg';
    final comments = _indexOf(header, const [
      0x03,
      0x76,
      0x6F,
      0x72,
      0x62,
      0x69,
      0x73,
    ]);
    if (comments >= 0) commentsStart = comments + 7;
  } else if (opus >= 0 && opus + 12 <= header.length) {
    preSkip = header[opus + 10] | (header[opus + 11] << 8);
    sampleRate = 48000;
    mime = 'audio/opus';
    final tags = _indexOf(header, ascii.encode('OpusTags'));
    if (tags >= 0) commentsStart = tags + 8;
  } else {
    return null;
  }

  String? title;
  String? artist;
  String? album;
  String? albumArtist;
  String? genre;
  int? year;
  int? trackNumber;
  Uint8List? artwork;
  String? artworkMime;

  if (commentsStart >= 0 && commentsStart < header.length) {
    final sink = _TagSink(
      onTitle: (value) => title ??= value,
      onArtist: (value) => artist ??= value,
      onAlbum: (value) => album ??= value,
      onAlbumArtist: (value) => albumArtist ??= value,
      onGenre: (value) => genre ??= value,
      onYear: (value) => year ??= value,
      onTrack: (value) => trackNumber ??= value,
      onPicture: (picture) {
        artwork ??= picture.bytes;
        artworkMime ??= picture.mime;
      },
    );
    _readVorbisComments(_Bytes(header), commentsStart, header.length, sink);
  }

  // The header window is not the end of the stream, so its last granule only
  // means anything when the window *is* the whole file.
  final granule =
      _lastOggGranule(tail) ??
      (header.length >= fileSizeBytes ? _lastOggGranule(header) : null);
  int? durationMs;
  if (granule != null && sampleRate > 0) {
    final samples = preSkip == null
        ? granule
        : (granule - preSkip).clamp(0, 1 << 62);
    durationMs = (samples * 1000 / sampleRate).round();
  }

  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    year: year,
    trackNumber: trackNumber,
    genre: genre,
    durationMs: durationMs,
    bitrate: bitrate,
    mimeType: mime,
    artwork: artwork,
    artworkMimeType: artworkMime,
  );
}

/// The granule position of the last valid Ogg page in [data].
int? _lastOggGranule(Uint8List? data) {
  if (data == null || data.length < 27) return null;
  for (var i = data.length - 27; i >= 0; i--) {
    if (data[i] != 0x4F || // O
        data[i + 1] != 0x67 || // g
        data[i + 2] != 0x67 || // g
        data[i + 3] != 0x53 || // S
        data[i + 4] != 0) {
      continue;
    }
    final granule =
        data[i + 6] |
        (data[i + 7] << 8) |
        (data[i + 8] << 16) |
        (data[i + 9] << 24) |
        (data[i + 10] << 32) |
        (data[i + 11] << 40) |
        (data[i + 12] << 48) |
        (data[i + 13] << 56);
    // -1 (all ones) means "no packet ends on this page".
    if (granule == 0xFFFFFFFFFFFFFFFF) continue;
    return granule;
  }
  return null;
}

// ── Vorbis comments ────────────────────────────────────────────────────────

/// Receiver for the tag values the comment parsers find.
class _TagSink {
  const _TagSink({
    required this.onTitle,
    required this.onArtist,
    required this.onAlbum,
    required this.onAlbumArtist,
    required this.onGenre,
    required this.onYear,
    required this.onTrack,
    required this.onPicture,
  });

  final void Function(String) onTitle;
  final void Function(String) onArtist;
  final void Function(String) onAlbum;
  final void Function(String) onAlbumArtist;
  final void Function(String) onGenre;
  final void Function(int) onYear;
  final void Function(int) onTrack;
  final void Function(({Uint8List bytes, String mime})) onPicture;
}

/// Parses a Vorbis comment block: vendor, count, then `KEY=value` entries.
void _readVorbisComments(_Bytes b, int start, int end, _TagSink sink) {
  var pos = start;
  if (pos + 4 > end) return;
  final vendorLength = b.u32le(pos);
  pos += 4;
  if (vendorLength < 0 || pos + vendorLength > end) return;
  pos += vendorLength;

  if (pos + 4 > end) return;
  final count = b.u32le(pos);
  pos += 4;

  for (var i = 0; i < count && pos + 4 <= end; i++) {
    final length = b.u32le(pos);
    pos += 4;
    if (length <= 0 || pos + length > end) break;
    final entry = utf8.decode(
      b.data.sublist(pos, pos + length),
      allowMalformed: true,
    );
    pos += length;
    _applyComment(entry, sink);
  }
}

/// Applies one `KEY=value` comment.
void _applyComment(String entry, _TagSink sink) {
  final equals = entry.indexOf('=');
  if (equals <= 0) return;
  final key = entry.substring(0, equals).toUpperCase();
  final value = entry.substring(equals + 1).trim();
  if (value.isEmpty) return;

  if (key == 'TITLE') {
    sink.onTitle(value);
  } else if (key == 'ARTIST') {
    sink.onArtist(value);
  } else if (key == 'ALBUM') {
    sink.onAlbum(value);
  } else if (key == 'ALBUMARTIST' || key == 'ALBUM ARTIST') {
    sink.onAlbumArtist(value);
  } else if (key == 'GENRE') {
    sink.onGenre(value);
  } else if (key == 'DATE' || key == 'YEAR') {
    final year = _yearOf(value);
    if (year != null) sink.onYear(year);
  } else if (key == 'TRACKNUMBER') {
    final track = _trackOf(value);
    if (track != null) sink.onTrack(track);
  } else if (key == 'METADATA_BLOCK_PICTURE') {
    try {
      final bytes = base64.decode(value);
      final picture = _parseFlacPicture(_Bytes(bytes), 0, bytes.length);
      if (picture != null) sink.onPicture(picture);
    } catch (_) {
      // A corrupt embedded picture is not a reason to lose the tags.
    }
  }
}

// ── MPEG audio (no ID3 tag) ────────────────────────────────────────────────

/// Estimates duration and bitrate from the first MPEG audio frame.
AudioMetadata? _parseMpeg(Uint8List header, int fileSizeBytes) {
  for (var i = 0; i + 4 <= header.length; i++) {
    if (header[i] != 0xFF || (header[i + 1] & 0xE0) != 0xE0) continue;
    final info = _mpegFrameInfo(header, i);
    if (info == null) continue;

    int? durationMs;
    final bitrate = info.bitrate;
    if (bitrate != null && bitrate > 0 && fileSizeBytes > i) {
      final audioBytes = fileSizeBytes - i;
      durationMs = (audioBytes * 8 * 1000 / bitrate).round();
    }
    return AudioMetadata(
      durationMs: durationMs,
      bitrate: bitrate,
      mimeType: 'audio/mpeg',
    );
  }
  return null;
}

const _mpeg1Layer1 = [
  0,
  32,
  64,
  96,
  128,
  160,
  192,
  224,
  256,
  288,
  320,
  352,
  384,
  416,
  448,
];
const _mpeg1Layer2 = [
  0,
  32,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
  384,
];
const _mpeg1Layer3 = [
  0,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  160,
  192,
  224,
  256,
  320,
];
const _mpeg2Layer1 = [
  0,
  32,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
  176,
  192,
  224,
  256,
];
const _mpeg2Layer23 = [
  0,
  8,
  16,
  24,
  32,
  40,
  48,
  56,
  64,
  80,
  96,
  112,
  128,
  144,
  160,
];

/// Decodes a 4-byte MPEG audio frame header into its bitrate.
({int? bitrate})? _mpegFrameInfo(Uint8List data, int offset) {
  if (offset + 4 > data.length) return null;
  final second = data[offset + 1];
  if ((second & 0xE0) != 0xE0) return null;

  final versionBits = (second >> 3) & 0x03;
  if (versionBits == 1) return null; // reserved
  final layerBits = (second >> 1) & 0x03;
  if (layerBits == 0) return null; // reserved

  final third = data[offset + 2];
  final bitrateIndex = (third >> 4) & 0x0F;
  if (bitrateIndex == 0 || bitrateIndex == 15) return null;
  final sampleRateIndex = (third >> 2) & 0x03;
  if (sampleRateIndex == 3) return null;

  final List<int> table;
  if (versionBits == 3) {
    table = layerBits == 3
        ? _mpeg1Layer1
        : layerBits == 2
        ? _mpeg1Layer2
        : _mpeg1Layer3;
  } else {
    table = layerBits == 3 ? _mpeg2Layer1 : _mpeg2Layer23;
  }
  final kbps = table[bitrateIndex];
  if (kbps <= 0) return null;
  return (bitrate: kbps * 1000);
}

// ── Shared helpers ─────────────────────────────────────────────────────────

/// A bounds-checked big/little-endian reader over a byte buffer.
class _Bytes {
  const _Bytes(this.data);

  final Uint8List data;

  int get length => data.length;

  int u8(int offset) => data[offset];

  int u32be(int offset) =>
      (data[offset] << 24) |
      (data[offset + 1] << 16) |
      (data[offset + 2] << 8) |
      data[offset + 3];

  int u24be(int offset) =>
      (data[offset] << 16) | (data[offset + 1] << 8) | data[offset + 2];

  int u64be(int offset) => (u32be(offset) << 32) | u32be(offset + 4);

  int u32le(int offset) =>
      data[offset] |
      (data[offset + 1] << 8) |
      (data[offset + 2] << 16) |
      (data[offset + 3] << 24);

  String latin1Str(int start, int length) =>
      latin1.decode(data.sublist(start, start + length), allowInvalid: true);
}

/// Finds [type] among the boxes in `[from, to)`.
///
/// Returns the payload span (after the box header) or null. When [lenient],
/// a box that runs past the end of the buffer is treated as truncated instead
/// of rejected — that is how a `moov` at the end of the file is read from the
/// tail window.
({int start, int end})? _findBox(
  _Bytes b,
  int from,
  int to,
  String type, {
  bool lenient = false,
}) {
  var pos = from;
  while (pos + 8 <= to) {
    var size = b.u32be(pos);
    final boxType = b.latin1Str(pos + 4, 4);
    var headerSize = 8;
    if (size == 1) {
      if (pos + 16 > to) return null;
      size = b.u64be(pos + 8);
      headerSize = 16;
    } else if (size == 0) {
      size = to - pos;
    }
    if (size < headerSize) return null;
    var end = pos + size;
    if (end > to) {
      if (!lenient) return null;
      end = to;
    }
    if (boxType == type) return (start: pos + headerSize, end: end);
    pos = end;
  }
  return null;
}

/// Finds the box whose type is [type] by scanning for the marker itself.
///
/// Used when [data] does not start on a box boundary. The 4 size bytes sit
/// immediately before the type.
({int start, int end})? _findBoxMarker(_Bytes b, Uint8List data, String type) {
  // The window can also begin exactly on the type field, with the size bytes
  // just before it; then the box runs to the end of the buffer.
  if (_startsWith(data, 0, type)) {
    return (start: 4, end: data.length);
  }
  for (var i = 4; i + 4 <= data.length; i++) {
    if (!_startsWith(data, i, type)) continue;
    final size = b.u32be(i - 4);
    if (size < 8) continue;
    final start = i + 4;
    var end = i - 4 + size;
    if (end > data.length) end = data.length;
    if (end <= start) continue;
    return (start: start, end: end);
  }
  return null;
}

/// Reads a 4-byte syncsafe integer (7 bits per byte).
int _syncSafe(_Bytes b, int offset) {
  if (offset + 4 > b.length) return 0;
  return (b.u8(offset) & 0x7F) << 21 |
      (b.u8(offset + 1) & 0x7F) << 14 |
      (b.u8(offset + 2) & 0x7F) << 7 |
      (b.u8(offset + 3) & 0x7F);
}

/// True when [data] contains [text] at [offset].
bool _startsWith(Uint8List data, int offset, String text) {
  if (offset + text.length > data.length) return false;
  for (var i = 0; i < text.length; i++) {
    if (data[offset + i] != text.codeUnitAt(i)) return false;
  }
  return true;
}

/// The first index of [needle] in [haystack], or -1.
int _indexOf(Uint8List haystack, List<int> needle) {
  if (needle.isEmpty || haystack.length < needle.length) return -1;
  final first = needle[0];
  final last = haystack.length - needle.length;
  for (var i = 0; i <= last; i++) {
    if (haystack[i] != first) continue;
    var match = true;
    for (var j = 1; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}

int _u32le(Uint8List data, int offset) =>
    data[offset] |
    (data[offset + 1] << 8) |
    (data[offset + 2] << 16) |
    (data[offset + 3] << 24);

/// True when [id] looks like an ID3v2 frame id (four `A-Z0-9` characters).
bool _isFrameId(String id) {
  if (id.length != 4) return false;
  for (var i = 0; i < 4; i++) {
    final unit = id.codeUnitAt(i);
    final digit = unit >= 0x30 && unit <= 0x39;
    final upper = unit >= 0x41 && unit <= 0x5A;
    if (!digit && !upper) return false;
  }
  return true;
}

/// Trims a tag value; an empty value means "not present".
String? _clean(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// The first four-digit year in a date string.
int? _yearOf(String? value) {
  if (value == null) return null;
  final match = RegExp(r'(\d{4})').firstMatch(value);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  if (year == null || year <= 0 || year > 9999) return null;
  return year;
}

/// The leading track number of `"3"` or `"3/12"`.
int? _trackOf(String? value) {
  if (value == null) return null;
  final match = RegExp(r'(\d{1,4})').firstMatch(value);
  if (match == null) return null;
  final track = int.tryParse(match.group(1)!);
  if (track == null || track <= 0) return null;
  return track;
}

/// Names the picture MIME type, sniffing the magic bytes when the tag lies.
String _imageMime(String declared, Uint8List bytes) {
  final lower = declared.trim().toLowerCase();
  if (lower.startsWith('image/')) return lower;
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (lower == 'jpg' || lower == 'jpeg') return 'image/jpeg';
  if (lower == 'png') return 'image/png';
  return 'image/jpeg';
}

/// Applies the platform-wide rules: trimmed values, artist falls back to the
/// album artist, and the MIME type follows the detected container.
AudioMetadata _normalise(
  AudioMetadata meta,
  String fileName,
  String? detectedMime,
) {
  final albumArtist = _clean(meta.albumArtist);
  final artist = _clean(meta.artist) ?? albumArtist;
  final artwork = meta.artwork;
  final hasArtwork = artwork != null && artwork.isNotEmpty;
  final mime = meta.mimeType ?? detectedMime ?? mimeTypeForFileName(fileName);
  return AudioMetadata(
    title: _clean(meta.title),
    artist: artist,
    album: _clean(meta.album),
    albumArtist: albumArtist,
    year: meta.year,
    trackNumber: meta.trackNumber,
    genre: _clean(meta.genre),
    durationMs: meta.durationMs,
    bitrate: meta.bitrate,
    // `.aac` is ADTS MPEG audio, not MPEG-1 Layer III.
    mimeType:
        mime == 'audio/mpeg' && mimeTypeForFileName(fileName) == 'audio/aac'
        ? 'audio/aac'
        : mime,
    artwork: hasArtwork ? artwork : null,
    artworkMimeType: hasArtwork ? _clean(meta.artworkMimeType) : null,
  );
}

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}
