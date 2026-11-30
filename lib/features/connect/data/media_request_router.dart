/// Routes HTTP /media/ requests to the correct file with token validation.
///
/// Pure logic; no I/O except the final serveMedia call. All errors map to
/// the status codes in §5.3 of M12. Never logs or echoes the token.
library;

import 'dart:io';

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

/// Routes /media/ requests with token validation and file serving.
class MediaRequestRouter {
  MediaRequestRouter({
    required MediaTokenStore tokens,
    required MediaTrackLocationLookup lookup,
  }) : _tokens = tokens,
       _lookup = lookup;

  final MediaTokenStore _tokens;
  final MediaTrackLocationLookup _lookup;

  /// Handles an incoming /media/ HTTP request.
  ///
  /// Path must be exactly `/media/<token>/<trackId>` (optionally with query).
  /// Any other path → 404 without touching the filesystem or database.
  /// Unknown/expired/revoked token or wrong peer → 403.
  /// Invalid trackId, missing row, missing file → 404.
  /// Filesystem error (vanished) → 404, other → 500.
  /// Never logs or echoes the token.
  Future<void> handle(HttpRequest request) async {
    // Path segments must be exactly ['', 'media', <token>, <trackId>]
    final path = request.uri.path;
    final segments = path.split('/');
    if (segments.length != 4 || segments[0] != '' || segments[1] != 'media') {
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

    // Parse trackId
    final trackId = int.tryParse(trackIdStr);
    if (trackId == null || trackId <= 0) {
      _send404(request);
      return;
    }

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
    final download = request.uri.queryParameters['download'] == '1';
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
