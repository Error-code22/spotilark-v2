// Changelog model and release notes for the About screen's "What's new" section.

import 'package:flutter/foundation.dart';

/// A single release entry: version, human-readable date label, and bullet points.
@immutable
class ReleaseEntry {
  const ReleaseEntry({
    required this.version,
    required this.dateLabel,
    required this.changes,
  });

  final String version;
  final String dateLabel;
  final List<String> changes;

  /// Short header like "1.1.0 — Dec 2026".
  String get header => '$version — $dateLabel';
}

/// All known releases, newest first. Keep this list short — the About screen
/// only shows the latest entry expanded and the previous one collapsed.
const List<ReleaseEntry> releaseNotes = [
  ReleaseEntry(
    version: '1.1.0',
    dateLabel: 'Dec 2026',
    changes: [
      'Streaming URL cache + search preload — online tracks start faster',
      'Richer local play history with context and honest listened-time stats',
      '"Play on PC" — cast a phone-local file to the desktop over LAN',
      'Smart playlists, search, and downloads improvements',
      'New Settings pages (Accent, Sleep timer, Vault PIN, Gapless)',
    ],
  ),
  ReleaseEntry(
    version: '1.0.0',
    dateLabel: 'Nov 2026',
    changes: [
      'Initial public layout: local-first library, mini-player, theming',
      'Offline scanner + drift database, just_audio + media_kit engines',
      'Online search via NewPipe (Android) / yt-dlp (desktop)',
    ],
  ),
];
