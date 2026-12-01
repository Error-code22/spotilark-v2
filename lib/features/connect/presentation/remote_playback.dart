/// Remote playback utilities for playing a paired host's library on the phone.
///
/// Pure, testable helpers — no Riverpod/UI dependencies in the core functions.
library;

import 'package:audio_service/audio_service.dart';

import '../domain/connect_client_controller.dart';
import '../domain/connect_protocol.dart';
import '../../../../core/audio/audio_handler.dart';

/// Builds a [MediaItem] for a remote track from the host's library.
///
/// - [id]: `remote:<hostId>:<trackId>` (no numeric suffix so `_trackIdOf` yields null)
/// - [extras]: `{'streamUrl': 'http://host:port/media/token/trackId', 'remote': true}`
/// - No numeric `trackId` extra (prevents play-count writes)
/// - [artUri] only when [artworkUrl] is a valid http(s) URI
MediaItem remoteMediaItem({
  required int trackId,
  required String host,
  required int port,
  required String token,
  required String title,
  required String artist,
  required String album,
  required int durationMs,
  String? artworkUrl,
  String? hostId,
}) {
  final id = hostId != null && hostId.isNotEmpty
      ? 'remote:$hostId:$trackId'
      : 'remote:$trackId';

  final streamUrl = 'http://$host:$port/media/$token/$trackId';

  final extras = <String, dynamic>{'streamUrl': streamUrl, 'remote': true};

  Uri? artUri;
  if (artworkUrl != null && artworkUrl.isNotEmpty) {
    final uri = Uri.tryParse(artworkUrl);
    if (uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      artUri = uri;
    }
  }

  return MediaItem(
    id: id,
    title: title,
    artist: artist.isEmpty ? null : artist,
    album: album.isEmpty ? null : album,
    duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
    artUri: artUri,
    extras: extras,
  );
}

/// Starts remote playback from the loaded library rows.
///
/// 1. Pauses the host via `sendCommand(pause)`.
/// 2. Builds queue items from [rows] starting at [startIndex] (capped at 200 items).
/// 3. Calls [playCallback] with the items and start index 0 (queue starts at tapped track).
///
/// Returns false when there is no valid media token (expired, missing, or host unknown),
/// or when [startIndex] is out of bounds.
Future<bool> startRemotePlayback({
  required ConnectClientController clientController,
  required ConnectClientState clientState,
  required List<ConnectLibraryItem> rows,
  required int startIndex,
  required bool isMobilePlatform,
  required PlaybackHandler audioHandler,
  Future<void> Function(List<MediaItem> items, int startIndex)? playCallback,
}) async {
  // Desktop gate: only mobile (Android) plays; desktop shows a snackbar instead.
  if (!isMobilePlatform) return false;

  // Bounds check
  if (startIndex < 0 || startIndex >= rows.length) return false;

  // Verify we have a valid media grant
  final testUrl = clientState.mediaUrlFor(rows[startIndex].id);
  if (testUrl == null) return false;

  // Pause the host first
  clientController.sendCommand(ConnectCommandAction.pause);

  // Build queue items (cap at 200)
  final maxItems = 200;
  final endIndex = (startIndex + maxItems).clamp(0, rows.length);
  final items = <MediaItem>[];
  for (var i = startIndex; i < endIndex; i++) {
    final row = rows[i];
    final url = clientState.mediaUrlFor(row.id);
    if (url == null) {
      continue; // Should not happen if first succeeded, but be safe
    }
    items.add(
      remoteMediaItem(
        trackId: row.id,
        host: clientState.mediaHost!,
        port: clientState.mediaPort!,
        token: clientState.mediaToken!,
        title: row.title,
        artist: row.artist,
        album: row.album,
        durationMs: row.durationMs,
        artworkUrl: null, // No artwork endpoint in v1
        hostId: clientState.pairing?.hostId,
      ),
    );
  }

  if (items.isEmpty) return false;

  final callback =
      playCallback ??
      (List<MediaItem> items, int startIndex) async {
        await audioHandler.setQueueAndPlay(items, startIndex: startIndex);
      };
  // Queue starts at the tapped track (index 0 in the new queue)
  await callback(items, 0);
  return true;
}
