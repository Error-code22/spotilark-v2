/// Phone-side HTTP server for serving local audio files to the PC over LAN.
///
/// The desktop's Connect host already understands `ConnectPlayTrack` with
/// `kind: 'url'` and will stream from any HTTP(S) URL. This server lets the
/// phone mint a short-lived, unguessable token URL for ONE local file at a time
/// (bounded to ~8 recent files) and hand that URL to the PC — zero internet,
/// zero relay, pure LAN.
///
/// URL shape:
///   `http://<lanIp>:<port>/p/<token>/<urlEncodedFileName>`
///
/// - `token`: 16-byte hex (32 chars), cryptographically random.
/// - `fileName`: URL-encoded original filename (for Content-Disposition).
/// - Only GET and HEAD are allowed. Supports single-range `Range: bytes=...`.
/// - Returns 404 for unknown/mismatched token, 416 for invalid Range.
/// - Sets `Accept-Ranges: bytes`, `Content-Type` by extension, `Content-Length`,
///   and `Content-Range` on 206.
///
/// The server binds once on `InternetAddress.anyIPv4` port 0 (ephemeral) and
/// stays alive for the app lifetime. No background service.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Result of [PhoneMediaServer.serveFile].
class ServedFile {
  const ServedFile({
    required this.url,
    required this.token,
    required this.fileName,
  });

  /// Full HTTP URL the PC will fetch.
  final Uri url;

  /// The 16-byte hex token minted for this file.
  final String token;

  /// Original filename (URL-encoded in the URL path).
  final String fileName;
}

/// HTTP server running on the phone that serves local audio files to the PC.
///
/// - Single HttpServer instance, bound to all IPv4 interfaces on an ephemeral port.
/// - Token registry: Map<token, _ServedEntry> with max ~8 entries (LRU).
/// - LAN IP auto-detection prefers private ranges (192.168.x.x, 10.x.x.x,
///   172.16-31.x.x), skips link-local (169.254.x.x) and loopback.
/// - Optional [bindAddress] for tests (e.g., `InternetAddress.loopbackIPv4`).
class PhoneMediaServer {
  PhoneMediaServer({InternetAddress? bindAddress}) : _bindAddress = bindAddress ?? InternetAddress.anyIPv4;

  final InternetAddress _bindAddress;
  HttpServer? _server;
  Future<void>? _starting;
  int? _port;
  String? _lanIp;
  final Map<String, _ServedEntry> _tokens = <String, _ServedEntry>{};
  final List<String> _tokenOrder = <String>[]; // LRU: first = oldest
  static const int _maxTokens = 8;

  /// Starts the server (if not already running) and mints a URL for [file].
  ///
  /// Returns a [ServedFile] with the full URL, token, and filename.
  /// The file must exist and be readable.
  Future<ServedFile> serveFile(File file) async {
    if (!await file.exists()) {
      throw ArgumentError('File does not exist: ${file.path}');
    }

    await _ensureStarted();

    final token = _mintToken();
    final fileName = p.basename(file.path);
    // pathSegments encodes each part once — building a raw path string and
    // passing it to `Uri(path:)` would double-encode names with spaces or %.
    final url = Uri(
      scheme: 'http',
      host: _lanIp!,
      port: _port!,
      pathSegments: <String>['p', token, fileName],
    );

    _tokens[token] = _ServedEntry(file: file, fileName: fileName);
    _tokenOrder.add(token);
    _evictIfNeeded();

    return ServedFile(url: url, token: token, fileName: fileName);
  }

  /// Serves raw [bytes] as an artwork file under the same token URL scheme.
  /// Used for playlist/album cover art that the PC host will fetch over LAN.
  /// [contentType] defaults to `image/jpeg`.
  Future<ServedFile> serveArtwork(Uint8List bytes, {String? fileName, String contentType = 'image/jpeg'}) async {
    await _ensureStarted();
    final token = _mintToken();
    final name = fileName ?? 'artwork_$token.jpg';
    final url = Uri(
      scheme: 'http',
      host: _lanIp!,
      port: _port!,
      pathSegments: <String>['p', token, name],
    );
    _tokens[token] = _ServedEntry(bytes: bytes, fileName: name, contentType: contentType);
    _tokenOrder.add(token);
    _evictIfNeeded();
    return ServedFile(url: url, token: token, fileName: name);
  }

  /// Stops the server and clears all tokens.
  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _starting = null;
    _port = null;
    _lanIp = null;
    _tokens.clear();
    _tokenOrder.clear();
  }

  /// Current server port, or null if not started.
  int? get port => _port;

  /// Detected LAN IP, or null if not started.
  String? get lanIp => _lanIp;

  /// Starts the listener once, even if two cast actions race.
  Future<void> _ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    _server = await HttpServer.bind(_bindAddress, 0);
    _port = _server!.port;
    // If bound to loopback, use loopback IP; otherwise detect LAN IP.
    if (_bindAddress.isLoopback) {
      _lanIp = '127.0.0.1';
    } else {
      _lanIp = await _detectLanIp();
    }

    _server!.listen(_handleRequest, onError: (_) {});
  }

  Future<String> _detectLanIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      // Collect all non-loopback, non-link-local IPv4 addresses
      final candidates = <InternetAddress>[];
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (addr.isLoopback) continue;
          if (addr.address.startsWith('169.254.')) continue; // link-local
          candidates.add(addr);
        }
      }

      if (candidates.isEmpty) {
        // Fallback: any non-loopback (should not happen on a real LAN)
        for (final interface in interfaces) {
          for (final addr in interface.addresses) {
            if (!addr.isLoopback) {
              return addr.address;
            }
          }
        }
        return '127.0.0.1';
      }

      // Prefer private ranges in order: 192.168.x.x, 10.x.x.x, 172.16-31.x.x
      String? pickFirst(Iterable<String> prefixes) {
        for (final addr in candidates) {
          for (final prefix in prefixes) {
            if (addr.address.startsWith(prefix)) {
              return addr.address;
            }
          }
        }
        return null;
      }

      final ip1 = pickFirst(['192.168.']);
      if (ip1 != null) return ip1;
      final ip2 = pickFirst(['10.']);
      if (ip2 != null) return ip2;
      final ip3 = pickFirst([
        '172.16.', '172.17.', '172.18.', '172.19.', '172.20.',
        '172.21.', '172.22.', '172.23.', '172.24.', '172.25.',
        '172.26.', '172.27.', '172.28.', '172.29.', '172.30.', '172.31.',
      ]);
      if (ip3 != null) return ip3;

      // Fallback: first candidate
      return candidates.first.address;
    } catch (_) {
      return '127.0.0.1';
    }
  }

  String _mintToken() {
    final random = Random.secure();
    final bytes = Uint8List(16);
    for (int i = 0; i < 16; i++) {
      bytes[i] = random.nextInt(256);
    }
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  void _evictIfNeeded() {
    while (_tokenOrder.length > _maxTokens) {
      final oldest = _tokenOrder.removeAt(0);
      _tokens.remove(oldest);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    // `pathSegments` is already percent-decoded; decoding a second time
    // throws on names containing a literal '%' and breaks the match.
    final segments = request.uri.pathSegments;
    if (segments.length != 3 || segments[0] != 'p') {
      request.response
        ..statusCode = HttpStatus.notFound
        ..close();
      return;
    }

    final token = segments[1];
    final fileName = segments[2];
    final entry = _tokens[token];

    if (entry == null || fileName != entry.fileName) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..close();
      return;
    }

    // Move to end (LRU: recently used)
    _tokenOrder.remove(token);
    _tokenOrder.add(token);

    try {
      await _serveFile(request, entry);
    } catch (_) {
      // Client disconnected mid-stream (seek/stop) — nothing to report.
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveFile(HttpRequest request, _ServedEntry entry) async {
    final response = request.response;
    final method = request.method;

    if (method != 'GET' && method != 'HEAD') {
      response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
      response.statusCode = HttpStatus.methodNotAllowed;
      await response.close();
      return;
    }

    final contentType = entry.contentType ?? _contentTypeForPath(entry.fileName);

    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.set(HttpHeaders.contentTypeHeader, contentType);

    // Artwork entries are served in full (small, no Range needed).
    if (entry.isArtwork) {
      final body = entry.bytes!;
      response.statusCode = HttpStatus.ok;
      response.contentLength = body.length;
      if (method == 'GET') {
        response.add(body);
      }
      await response.close();
      return;
    }

    final file = entry.file!;
    if (!await file.exists()) {
      response
        ..statusCode = HttpStatus.notFound
        ..close();
      return;
    }

    final fileStat = await file.stat();
    final size = fileStat.size;

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    ({int start, int endExclusive})? range;
    try {
      range = _parseRangeHeader(rangeHeader, size);
    } on RangeNotSatisfiable {
      // 416 with Content-Range: bytes */<size>
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      response.contentLength = 0;
      await response.close();
      return;
    }

    if (range == null) {
      // No Range: 200 full body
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

  /// Parses a `Range: bytes=...` header.
  ///
  /// Returns `null` for no/empty header (caller answers 200).
  /// Returns `(start, endExclusive)` for a valid, satisfiable single range.
  /// Throws [RangeNotSatisfiable] for malformed, multi-part, or unsatisfiable ranges.
  ({int start, int endExclusive})? _parseRangeHeader(String? header, int size) {
    if (header == null || header.trim().isEmpty) return null;

    final trimmed = header.trim();

    if (!trimmed.toLowerCase().startsWith('bytes=')) {
      throw const RangeNotSatisfiable();
    }

    final rangeSpec = trimmed.substring(6).trim();

    // Multi-range not supported
    if (rangeSpec.contains(',')) {
      throw const RangeNotSatisfiable();
    }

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

    // Start at or beyond EOF is an error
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

    if (start > endInclusive) {
      throw const RangeNotSatisfiable();
    }

    final endExclusive = min(endInclusive + 1, size);
    if (start >= endExclusive) {
      throw const RangeNotSatisfiable();
    }

    return (start: start, endExclusive: endExclusive);
  }

  String _contentTypeForPath(String path) {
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
}

class _ServedEntry {
  _ServedEntry({
    this.file,
    this.bytes,
    required this.fileName,
    this.contentType,
  });

  /// For `serveFile`: the local file to stream.
  final File? file;

  /// For `serveArtwork`: raw image bytes to serve.
  final Uint8List? bytes;

  final String fileName;
  final String? contentType;

  bool get isArtwork => file == null && bytes != null;
}

/// Thrown when a Range header is malformed or unsatisfiable.
class RangeNotSatisfiable implements Exception {
  const RangeNotSatisfiable();
}