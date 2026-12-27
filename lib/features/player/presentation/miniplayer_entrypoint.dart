/// Minimal entrypoint for the Spotilark floating miniplayer window.
///
/// This isolate loads ONLY the miniplayer UI widget tree. It does NOT:
///   - Construct AppDatabase (Drift)
///   - Construct AudioPlayer / just_audio_media_kit
///   - Scan the music library
///   - Initialize any connect/relay transport
///
/// All playback state + commands flow over MethodChannel IPC with the main
/// window, which owns PlaybackHandler as the single source of truth.

import 'package:flutter/material.dart';
import 'miniplayer_window.dart';

void main() {
  runApp(const MiniplayerApp());
}

/// Minimal app wrapper for the miniplayer window.
class MiniplayerApp extends StatelessWidget {
  const MiniplayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Spotilark — Miniplayer',
      debugShowCheckedModeBanner: false,
      home: const MiniplayerWindow(),
    );
  }
}
