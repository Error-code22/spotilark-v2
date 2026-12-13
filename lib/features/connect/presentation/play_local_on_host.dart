/// Helper to cast a local phone track to the PC via Connect.
///
/// Usage:
/// ```dart
/// await playLocalTrackOnPc(context, ref, track);
/// ```
///
/// - Checks `canPlayTrackOnHost` (LAN-only, not relay).
/// - Serves the file via `PhoneMediaServer` (starts server, mints token URL).
/// - Sends `ConnectPlayTrack` with `kind: 'url'` to the host.
/// - Shows SnackBars for user feedback.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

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
///   and will stream the audio directly from the phone.
///
/// Returns normally on success; shows SnackBars for all error cases.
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

  // Serve the file via the phone's HTTP server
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