/// Helper to cast a local phone track to the PC via Connect.
///
/// Usage:
/// ```dart
/// await playLocalTrackOnPc(context, ref, track);
/// ```
///
/// - Checks `canPlayTrackOnHost` (LAN-only, not relay).
/// - Resolves the file path from `track.folderPath` + `track.fileName`.
/// - Fetches cover art bytes (albumId via `albumArtSourceProvider`) and serves
///   them over the phone's `PhoneMediaServer` so the PC host can render the
///   cover (`artworkUrl` in `trackRef`).
/// - Starts the phone's `PhoneMediaServer` (lazy, one per app lifetime),
///   mints an unguessable token URL for this file.
/// - Sends a `ConnectPlayTrack` with `kind: 'url'` to the host. The host's
///   existing `playTrack` handler maps `artworkUrl` into `MediaItem.artUri` and
///   `extras['artUrl']`, so the PC now-playing screen shows the cover.
/// - Marks a pending handoff so the client controller stops phone playback
///   when the PC starts playing and flips the chip to "Playing on PC".
/// - Shows SnackBars for user feedback.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../library/data/library_providers.dart';
import '../data/connect_providers.dart';
import '../data/phone_media_server.dart';
import '../../../../core/db/app_database.dart';

/// Plays a local track from the phone on the connected PC.
///
/// - Requires an active LAN Connect session (`canPlayTrackOnHost == true`).
/// - Resolves the file path from `track.folderPath` + `track.fileName`.
/// - Starts the phone's `PhoneMediaServer` (lazy, one per app lifetime),
///   mints an unguessable token URL for this file.
/// - Sends a `ConnectPlayTrack` with `kind: 'url'` to the host.
/// - The host's existing `playTrack` handler already supports `kind: 'url'`
///   and will stream the audio directly from th
Future<void> playLocalTrackOnPc(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final clientState = ref.read(connectClientProvider);

  // Capability gate: LAN only, not relay, and host must advertise play-local-track
  if (!clientState.canPlayTrackOnHost) {
    _snack(
      ScaffoldMessenger.of(context),
      'Connect to your PC first — same Wi‑Fi, no data needed.',
    );
    return;
  }

  // Build the local file path
  if (track.folderPath.isEmpty || track.fileName.isEmpty) {
    _snack(ScaffoldMessenger.of(context), 'File not found on this device.');
    return;
  }

  final path = p.join(track.folderPath, track.fileName);
  final file = File(path);

  if (!await file.exists()) {
    _snack(ScaffoldMessenger.of(context), 'File not found on this device.');
    return;
  }

  // Fetch cover art bytes (best effort — missing art is not fatal).
  Uint8List? artBytes;
  if (track.albumId != null && track.albumId! > 0) {
    try {
      artBytes = await ref
          .read(albumArtSourceProvider)
          .albumArt(track.albumId!);
    } catch (_) {
      artBytes = null;
    }
  }

  // Serve artwork over LAN if we have it, so the PC shows the cover.
  String? artworkUrl;
  if (artBytes != null && artBytes.isNotEmpty) {
    try {
      final served = await ref
          .read(phoneMediaServerProvider)
          .serveArtwork(artBytes, fileName: 'cover_${track.id}.jpg');
      artworkUrl = served.url.toString();
    } catch (_) {
      artworkUrl = null;
    }
  }

  // Serve the audio file via the phone's HTTP server
  final ServedFile servedFile;
  try {
    servedFile = await ref.read(phoneMediaServerProvider).serveFile(file);
  } catch (e) {
    _snack(ScaffoldMessenger.of(context), 'Could not prepare file: $e');
    return;
  }

  // Build the trackRef for ConnectPlayTrack (kind: 'url')
  final trackRef = <String, dynamic>{
    'kind': 'url',
    'id': servedFile.url.toString(),
    'title': track.title,
    'artist': track.artist,
    'durationMs': track.durationMs,
    'source': 'phone',
    if (artworkUrl != null) 'artworkUrl': artworkUrl,
  };

  // Send to the PC
  final sent = await ref
      .read(connectClientProvider.notifier)
      .playTrackOnHost(trackRef: trackRef);

  // Capture messenger before any potential async gap (though none here)
  final messenger = ScaffoldMessenger.of(context);
  if (sent) {
    _snack(messenger, 'Sending to your PC…');
  } else {
    _snack(messenger, 'Could not reach your PC');
  }
}

void _snack(ScaffoldMessengerState messenger, String text) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(text),
      ),
    );
}
