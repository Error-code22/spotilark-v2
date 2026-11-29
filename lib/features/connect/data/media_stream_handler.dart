/// HTTP /media/ endpoint building blocks.
///
/// Pure logic for Range parsing, content types, filename sanitization,
/// and the serveMedia handler. No wiring into the transport or host controller.
library;

import 'dart:io';
import 'dart:math';

/// Thrown when a Range header is malformed or unsatisfiable.
class RangeNotSatisfiable implements Exception {
  const RangeNotSatisfiable();
}

/// Parses a `Range: bytes=...` header per §5.4 of M12.
///
/// Returns `null` for no header / empty header (caller answers 200 full body).
/// Returns `(start, endExclusive)` for a valid, satisfiable range.
/// Throws [RangeNotSatisfiable] for any malformed, multi-part, or unsatisfiable range.
({int start, int endExclusive})? parseRangeHeader(String? header, int size) {
  if (header == null || header.trim().isEmpty) return null;

  final trimmed = header.trim();

  // Case-insensitive "bytes=" prefix check
  if (!trimmed.toLowerCase().startsWith('bytes=')) {
    throw const RangeNotSatisfiable();
  }

  final rangeSpec = trimmed.substring(6).trim(); // after "bytes="

  // Multi-range not supported
  if (rangeSpec.contains(',')) {
    throw const RangeNotSatisfiable();
  }

  // Empty after "bytes=" is invalid
  if (rangeSpec.isEmpty) {
    throw const RangeNotSatisfiable();
  }

  // Suffix form: bytes=-N
  if (rangeSpec.startsWith('-')) {
    final suffixStr = rangeSpec.substring(1);
    final suffix = int.tryParse(suffixStr);
    if (suffix == null || suffix < 0) {
      throw const RangeNotSatisfiable();
    }
    if (size == 0) {
      throw const RangeNotSatisfiable();
    }
    // Suffix larger than file = whole file (not an error)
    final start = max(0, size - suffix);
    return (start: start, endExclusive: size);
  }

  // Prefix form: bytes=START- or bytes=START-END
  final parts = rangeSpec.split('-');
  if (parts.length != 2) {
    throw const RangeNotSatisfiable();
  }

  final startStr = parts[0];
  final endStr = parts[1];

  final start = int.tryParse(startStr);
  if (start == null || start < 0) {
    throw const RangeNotSatisfiable();
  }

  // Start at or beyond EOF is an error (even for 0-byte file)
  if (start >= size) {
    throw const RangeNotSatisfiable();
  }

  // Open-ended: bytes=START-
  if (endStr.isEmpty) {
    return (start: start, endExclusive: size);
  }

  // Bounded: bytes=START-END (inclusive)
  final endInclusive = int.tryParse(endStr);
  if (endInclusive == null || endInclusive < 0) {
    throw const RangeNotSatisfiable();
  }

  // start > end is invalid
  if (start > endInclusive) {
    throw const RangeNotSatisfiable();
  }

  // Clamp to EOF
  final endExclusive = min(endInclusive + 1, size);

  // If clamp resulted in empty range (shouldn't happen since start < size), error
  if (start >= endExclusive) {
    throw const RangeNotSatisfiable();
  }

  return (start: start, endExclusive: endExclusive);
}

/// Returns the Content-Type for a file path based on extension (§5.5).
///
/// Case-insensitive extension lookup. Unknown → application/octet-stream.
String contentTypeForPath(String path) {
  final ext = path.split('.').last.toLowerCase();
  return switch (ext) {
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'mp4' => 'audio/mp4',
    'aac' => 'audio/aac',
    'flac' => 'audio/flac',
    'ogg' => 'audio/ogg',
    'opus' => 'audio/ogg',
    'wav' => 'audio/wav',
    'wma' => 'audio/x-ms-wma',
    _ => 'application/octet-stream',
  };
}

/// Sanitizes a filename for Content-Disposition per §5.5.
///
/// - Keeps only [A-Za-z0-9._ -]
/// - Collapses consecutive spaces/hyphens/underscores
/// - Trims, max 120 chars
/// - Never a path (no slashes, no backslashes)
/// - Empty input → "track"
String sanitizeDownloadName(String fileName) {
  if (fileName.trim().isEmpty) return 'track';

  // Replace any run of disallowed characters with a single space. Underscores,
  // hyphens and dots are allowed and kept as-is (§5.5).
  final allowed = RegExp(r'[^A-Za-z0-9._ -]+');
  var sanitized = fileName.replaceAll(allowed, ' ');

  // Collapse runs of spaces only — do not touch `_` or `-`.
  sanitized = sanitized.replaceAll(RegExp(r' +'), ' ');

  // Trim and limit
  sanitized = sanitized.trim();
  if (sanitized.length > 120) {
    sanitized = sanitized.substring(0, 120).trim();
  }

  // Ensure not empty after sanitization
  if (sanitized.isEmpty) return 'track';

  return sanitized;
}

/// Serves a media file over HTTP with Range support, HEAD, and optional download.
///
/// - Only GET and HEAD allowed (405 otherwise with Allow header).
/// - Always sets: Accept-Ranges: bytes, Cache-Control: no-store.
/// - 200 for no Range, 206 with Content-Range for valid Range.
/// - 416 with Content-Range: bytes */\<size\> for bad/unsatisfiable Range.
/// - HEAD sends headers only, Content-Length matches what GET would send.
/// - Streams via file.openRead(start, endExclusive).pipe(response) — never readAsBytes().
/// - ?download=1 adds Content-Disposition: attachment; filename="\<sanitized\>".
/// - Caller must have already resolved and validated [file] and [fileName].
Future<void> serveMedia(
  HttpRequest request, {
  required File file,
  required String fileName,
  required bool download,
}) async {
  final response = request.response;
  final method = request.method;

  // Only GET and HEAD allowed
  if (method != 'GET' && method != 'HEAD') {
    response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
    response.statusCode = HttpStatus.methodNotAllowed;
    await response.close();
    return;
  }

  final fileStat = await file.stat();
  final size = fileStat.size;

  // Always set these headers
  response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
  response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');

  // Content-Type from extension
  final contentType = contentTypeForPath(fileName);
  response.headers.set(HttpHeaders.contentTypeHeader, contentType);

  // Content-Disposition for download
  if (download) {
    final sanitized = sanitizeDownloadName(fileName);
    response.headers.set(
      'content-disposition',
      'attachment; filename="$sanitized"',
    );
  }

  // Parse Range header
  final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
  ({int start, int endExclusive})? range;
  try {
    range = parseRangeHeader(rangeHeader, size);
  } on RangeNotSatisfiable {
    // 416 with Content-Range: bytes */<size>
    response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
    response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
    response.contentLength = 0;
    await response.close();
    return;
  }

  if (range == null) {
    // No Range header: 200 full body
    response.statusCode = HttpStatus.ok;
    response.contentLength = size;
    if (method == 'GET') {
      await file.openRead().pipe(response);
    } else {
      await response.close();
    }
    return;
  }

  // Valid range: 206 Partial Content
  final start = range.start;
  final endExclusive = range.endExclusive;
  final sliceLength = endExclusive - start;

  response.statusCode = HttpStatus.partialContent;
  response.headers.set(
    HttpHeaders.contentRangeHeader,
    'bytes $start-${endExclusive - 1}/$size',
  );
  response.contentLength = sliceLength;

  if (method == 'GET') {
    await file.openRead(start, endExclusive).pipe(response);
  } else {
    await response.close();
  }
}
