/// Routes HTTP /media/ requests to the correct file with token validation.
///
/// Pure logic; no I/O except the final serveMedia call. All errors map to
/// the status codes in §5.3 of M12. Never logs or echoes the token.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../domain/media_access.dart';
import 'media_stream_handler.dart';

/// Looks up a track's absolute location (folderPath + fileName) by its library id.
///
/// Returns null when the track is not visible (deleted, video, hidden, missing
/// path, etc.). The lookup must apply the same visibility predicate as
/// [AppDatabase.fetchLibraryPage].
typedef MediaTrackLocationLookup =
    Future<({String folderPath, String fileName})?> Function(int trackId);

/// Looks up album artwork bytes for a track by its library id.
///
/// Returns null when artwork is unavailable. The lookup should apply the same
/// visibility predicate as [AppDatabase.fetchLibraryPage].
typedef MediaArtworkLookup = Future<Uint8List?> Function(int trackId);

/// Clock function for injectable time in tests.
typedef Clock = DateTime Function();

/// Routes /media/ requests with token validation, sharing/download gates, and rate limiting.
class MediaRequestRouter {
  MediaRequestRouter({
    required MediaTokenStore tokens,
    required MediaTrackLocationLookup lookup,
    required bool Function() sharingEnabled,
    required bool Function() downloadsAllowed,
    this.artwork,
    Clock? clock,
    this.maxConcurrentStreams = 8,
    this.maxRequestsPerWindow = 200,
    this.maxArtworkRequestsPerWindow = 2000,
    this.window = const Duration(minutes: 1),
  }) : _tokens = tokens,
       _lookup = lookup,
       _sharingEnabled = sharingEnabled,
       _downloadsAllowed = downloadsAllowed,
       _clock = clock ?? DateTime.now;

  final MediaTokenStore _tokens;
  final MediaTrackLocationLookup _lookup;
  final bool Function() _sharingEnabled;
  final bool Function() _downloadsAllowed;
  final Clock _clock;
  final MediaArtworkLookup? artwork;
  final int maxConcurrentStreams;
  final int maxRequestsPerWindow;

  /// Artwork gets its own, much larger bucket: a library scroll requests one
  /// cover per visible row and must not starve (or be starved by) audio.
  final int maxArtworkRequestsPerWindow;
  final Duration window;

  // Per-peer in-flight stream count and request timestamps
  final Map<String, int> _inFlight = <String, int>{};
  final Map<String, List<DateTime>> _requestTimes = <String, List<DateTime>>{};
  final Map<String, List<DateTime>> _artworkRequestTimes =
      <String, List<DateTime>>{};

  /// Handles an incoming /media/ HTTP request.
  ///
  /// Audio path: `/media/<token>/<trackId>` (optionally with `?download=1`).
  /// Artwork path: `/media/<token>/<trackId>/artwork`.
  /// Any other path → 404 without touching the filesystem or database.
  /// Unknown/expired/revoked token or wrong peer → 403.
  /// Sharing disabled → 403 for every media request.
  /// `?download=1` with downloads off → 403.
  /// Invalid trackId, missing row, missing file → 404.
  /// Filesystem error (vanished) → 404, other → 500.
  /// Concurrent stream cap exceeded → 429.
  /// Request rate cap exceeded → 429.
  /// Never logs or echoes the token.
  Future<void> handle(HttpRequest request) async {
    final path = request.uri.path;
    final segments = path.split('/');

    // Accept paths of length 4 (audio) or 5 with 'artwork' as the 5th segment.
    // Segments are ['', 'media', <token>, <trackId>] or ['', 'media', <token>, <trackId>, 'artwork'].
    if (segments.length != 4 && segments.length != 5) {
      _send404(request);
      return;
    }
    if (segments[0] != '' || segments[1] != 'media') {
      _send404(request);
      return;
    }

    final bool isArtwork = segments.length == 5 && segments[4] == 'artwork';
    if (segments.length == 5 && !isArtwork) {
      _send404(request);
      return;
    }

    final token = segments[2];
    final trackIdStr = segments[3];

    // Validate token and get peerId
    final peerId = _tokens.peerForToken(token);
    if (peerId == null) {
      _send403(request);
      return;
    }

    // Sharing gate: if sharing is off, reject all media requests
    if (!_sharingEnabled()) {
      _send403(request);
      return;
    }

    // Download gate: if ?download=1 and downloads are off, reject
    final download = request.uri.queryParameters['download'] == '1';
    if (download && !_downloadsAllowed()) {
      _send403(request);
      return;
    }

    // Rate limiting: artwork has its own generous bucket (thumbnails are
    // small and cached host-side); audio uses the strict stream budget.
    if (isArtwork) {
      if (!_checkArtworkRate(peerId)) {
        _send429(request);
        return;
      }
    } else if (!_checkRequestRate(peerId)) {
      _send429(request);
      return;
    }

    // Parse trackId
    final trackId = int.tryParse(trackIdStr);
    if (trackId == null || trackId <= 0) {
      _send404(request);
      return;
    }

    // Room-scoped grant: only allow track ids currently in the room's queue.
    // A full grant (M12 paired peers) has allowedTrackIds == null and passes.
    final allowed = _tokens.allowedTrackIdsForPeer(peerId);
    if (allowed != null && !allowed.contains(trackId)) {
      _send403(request);
      return;
    }

    if (isArtwork) {
      // Artwork path: no concurrent stream slot, no Range, simple 200 with bytes.
      final artworkLookup = artwork;
      if (artworkLookup == null) {
        _send404(request);
        return;
      }
      final bytes = await artworkLookup(trackId);
      if (bytes == null || bytes.isEmpty) {
        _send404(request);
        return;
      }
      // Detect content type from magic bytes.
      final contentType = _detectImageContentType(bytes);
      try {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.set(HttpHeaders.contentTypeHeader, contentType)
          ..headers.set(HttpHeaders.cacheControlHeader, 'private, max-age=3600')
          ..contentLength = bytes.length
          ..add(bytes)
          ..close();
      } catch (_) {
        // Response already committed or client disconnected.
      }
      return;
    }

    // Audio path (original behavior).
    // Concurrent stream limit: check before lookup to avoid unnecessary work
    if (!_acquireStreamSlot(peerId)) {
      _send429(request);
      return;
    }

    try {
      // Lookup track location
      final location = await _lookup(trackId);
      if (location == null) {
        _send404(request);
        return;
      }

      final folderPath = location.folderPath;
      final fileName = location.fileName;
      if (folderPath.isEmpty || fileName.isEmpty) {
        _send404(request);
        return;
      }

      // Build absolute file path and verify existence
      final filePath = p.join(folderPath, fileName);
      final file = File(filePath);
      try {
        if (!await file.exists()) {
          _send404(request);
          return;
        }
      } on FileSystemException {
        // File vanished between lookup and stat
        _send404(request);
        return;
      } catch (_) {
        // Other filesystem error
        _send500(request);
        return;
      }

      // Serve the file
      try {
        await serveMedia(
          request,
          file: file,
          fileName: fileName,
          download: download,
        );
      } on FileSystemException {
        // File vanished during serve
        _send404(request);
      } catch (_) {
        // Other error during serve
        _send500(request);
      }
    } finally {
      _releaseStreamSlot(peerId);
    }
  }

  /// Detects image content type from magic bytes.
  ///
  /// Returns the appropriate MIME type, or `application/octet-stream` if unknown.
  static String _detectImageContentType(Uint8List bytes) {
    if (bytes.length < 4) return 'application/octet-stream';

    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    // PNG: 89 50 4E 47
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    // GIF: GIF8 (GIF87a or GIF89a)
    if (bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return 'image/gif';
    }
    // WebP: RIFF....WEBP (RIFF + size + WEBP)
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }

    return 'application/octet-stream';
  }

  /// Checks the request rate for [peerId] against the rolling window limit.
  /// Returns true if the request is allowed, false if rate limited.
  bool _checkRequestRate(String peerId) {
    return _checkRate(_requestTimes, peerId, maxRequestsPerWindow);
  }

  /// Checks the artwork request rate for [peerId] against its own window.
  bool _checkArtworkRate(String peerId) {
    return _checkRate(
      _artworkRequestTimes,
      peerId,
      maxArtworkRequestsPerWindow,
    );
  }

  bool _checkRate(
    Map<String, List<DateTime>> buckets,
    String peerId,
    int limit,
  ) {
    final now = _clock();
    final windowStart = now.subtract(window);
    final times = buckets[peerId] ?? <DateTime>[];
    // Remove timestamps outside the window
    times.removeWhere((t) => t.isBefore(windowStart));
    if (times.length >= limit) {
      return false;
    }
    times.add(now);
    buckets[peerId] = times;
    return true;
  }

  /// Attempts to acquire a concurrent stream slot for [peerId].
  /// Returns true if acquired, false if at capacity.
  bool _acquireStreamSlot(String peerId) {
    final current = _inFlight[peerId] ?? 0;
    if (current >= maxConcurrentStreams) {
      return false;
    }
    _inFlight[peerId] = current + 1;
    return true;
  }

  /// Releases a concurrent stream slot for [peerId].
  void _releaseStreamSlot(String peerId) {
    final current = _inFlight[peerId] ?? 0;
    if (current <= 1) {
      _inFlight.remove(peerId);
    } else {
      _inFlight[peerId] = current - 1;
    }
  }

  void _send403(HttpRequest request) {
    try {
      request.response
        ..statusCode = HttpStatus.forbidden
        ..close();
    } catch (_) {
      // Response already committed.
    }
  }

  void _send404(HttpRequest request) {
    try {
      request.response
        ..statusCode = HttpStatus.notFound
        ..close();
    } catch (_) {
      // Response already committed.
    }
  }

  void _send429(HttpRequest request) {
    try {
      request.response
        ..statusCode = HttpStatus.tooManyRequests
        ..close();
    } catch (_) {
      // Response already committed.
    }
  }

  void _send500(HttpRequest request) {
    try {
      request.response
        ..statusCode = HttpStatus.internalServerError
        ..close();
    } catch (_) {
      // Response already committed.
    }
  }
}
