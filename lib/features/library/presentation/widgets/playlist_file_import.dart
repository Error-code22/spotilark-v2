/// CSV / JSON playlist import (Exportify and similar exports).
///
/// Desktop-first: the user pastes a local file path (no file-picker package
/// is bundled), the file is parsed locally into track names + artists, and
/// each track is matched to YouTube through the existing search backend.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/ui/app_toast.dart';
import '../../../../core/widgets/text_input_dialog.dart';
import '../../../streaming/csv_playlist_importer.dart';
import '../../../streaming/online_playlist.dart';
import '../../../streaming/spotify_playlist.dart';
import '../../../streaming/streaming_providers.dart';
import '../../data/library_providers.dart';
import 'playlist_import_progress.dart';

/// Asks for the path of a `.csv` or `.json` playlist export.
Future<String?> showPlaylistFilePathDialog(BuildContext context) {
  return showTextInputDialog(
    context: context,
    title: 'Import CSV / JSON playlist',
    decoration: const InputDecoration(
      hintText: r'C:\Users\you\Downloads\Liked Songs.csv',
      helperText: 'Exportify CSV or JSON export (including Liked Songs)',
      helperMaxLines: 2,
    ),
    confirmLabel: 'Import',
  );
}

/// Prompts for a playlist file path and imports it with a blocking progress
/// dialog while tracks are matched on YouTube.
Future<void> importPlaylistFilePrompt(
  BuildContext context, {
  ValueChanged<bool>? onBusyChanged,
}) async {
  final raw = await showPlaylistFilePathDialog(context);
  if (raw == null || raw.trim().isEmpty) return;
  if (!context.mounted) return;

  final progress = showPlaylistImportProgress(context);
  try {
    await importPlaylistFromFile(
      context,
      raw,
      onBusyChanged: onBusyChanged,
      onProgress: progress.update,
      // Close the dialog *before* the success path pushes the playlist route,
      // otherwise the pop would hit the new screen instead.
      onSaved: (_) => progress.dismiss(),
    );
  } finally {
    progress.dismiss();
  }
}

/// Imports the CSV/JSON playlist at [raw] (local filesystem path), saves it,
/// and navigates to its detail screen. Returns true when a playlist was saved.
Future<bool> importPlaylistFromFile(
  BuildContext context,
  String raw, {
  ValueChanged<bool>? onBusyChanged,
  ValueChanged<PlaylistImportProgress>? onProgress,
  ValueChanged<int>? onSaved,
}) async {
  final path = _normalizePath(raw);
  if (!isPlaylistFile(path)) {
    if (context.mounted) {
      showPillToast(
        context,
        'Choose a .csv or .json playlist file exported from Exportify.',
      );
    }
    return false;
  }

  final file = File(path);
  if (!file.existsSync()) {
    if (context.mounted) showPillToast(context, 'Could not find that file.');
    return false;
  }

  final container = ProviderScope.containerOf(context, listen: false);
  final playlists = container.read(playlistControllerProvider);
  final search = container.read(onlineSearchProvider);

  onBusyChanged?.call(true);
  try {
    onProgress?.call(
      const PlaylistImportProgress(stage: 'Reading playlist file…'),
    );
    final imported = isCsvFile(path)
        ? await importCsvPlaylist(file)
        : await importJsonPlaylist(file);
    if (imported.tracks.isEmpty) {
      if (context.mounted) {
        showPillToast(
          context,
          'No tracks found in that file. Export a playlist from Exportify as '
          'CSV or JSON.',
        );
      }
      return false;
    }

    onProgress?.call(
      PlaylistImportProgress(
        stage: 'Matching tracks on YouTube…',
        total: imported.tracks.length,
      ),
    );
    final onlineTracks = await matchSpotifyTracksToYouTubeWithSearch(
      search,
      imported.tracks,
      onProgress: (done, total) => onProgress?.call(
        PlaylistImportProgress(
          stage: 'Matching tracks on YouTube…',
          done: done,
          total: total,
        ),
      ),
    );
    if (!context.mounted) return false;
    if (onlineTracks.isEmpty) {
      final total = imported.tracks.length;
      showPillToast(
        context,
        'Found $total ${total == 1 ? 'track' : 'tracks'} in that file, but '
        'none could be matched on YouTube.',
      );
      return false;
    }

    onProgress?.call(const PlaylistImportProgress(stage: 'Saving playlist…'));
    final playlist = OnlinePlaylist(
      title: imported.title,
      sourceUrl: Uri.file(path).toString(),
      uploader: 'Spotify',
      tracks: onlineTracks,
      thumbnailUrl: onlineTracks.first.thumbnailUrl,
    );
    final id = await playlists.importOnlinePlaylist(playlist);
    if (id == null) {
      if (context.mounted) {
        showPillToast(context, 'Could not save the imported playlist.');
      }
      return false;
    }
    // Lets a caller dismiss its progress dialog before we push the new route.
    onSaved?.call(id);
    if (!context.mounted) return false;
    final count = onlineTracks.length;
    showPillToast(
      context,
      'Imported $count ${count == 1 ? 'track' : 'tracks'}',
    );
    context.pushNamed('playlist', pathParameters: {'id': '$id'});
    return true;
  } on FileSystemException {
    if (context.mounted) showPillToast(context, 'Could not read that file.');
    return false;
  } on OnlinePlaylistException catch (error) {
    if (context.mounted) showPillToast(context, error.message);
    return false;
  } catch (_) {
    if (context.mounted) {
      showPillToast(
        context,
        'Could not import that playlist. Check your connection.',
      );
    }
    return false;
  } finally {
    onBusyChanged?.call(false);
  }
}

/// Cleans a pasted path: trims, strips surrounding quotes ("Copy as path" on
/// Windows), expands `%VAR%` environment references and a leading `~`.
String _normalizePath(String raw) {
  var path = raw.trim();
  if (path.length >= 2 && path.startsWith('"') && path.endsWith('"')) {
    path = path.substring(1, path.length - 1).trim();
  }
  path = path.replaceAllMapped(RegExp(r'%([^%]+)%'), (match) {
    final name = match.group(1)!;
    final value =
        Platform.environment[name] ??
        Platform.environment[name.toUpperCase()] ??
        Platform.environment[name.toLowerCase()];
    return value ?? match.group(0)!;
  });
  if (path == '~' ||
      path.startsWith('~/') ||
      path.startsWith(r'~\')) {
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      path = '$home${path.substring(1)}';
    }
  }
  return path;
}
