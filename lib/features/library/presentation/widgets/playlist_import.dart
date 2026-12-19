/// Shared playlist import flow.
///
/// Used by the Search screen's "Import playlist" button and by the Playlists
/// `+` action sheet. Accepts either a Spotify playlist link (metadata from
/// Spotify's public embed page, each track matched to YouTube) or a YouTube
/// playlist link (via the platform playlist extractor).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/ui/app_toast.dart';
import '../../../../core/widgets/text_input_dialog.dart';
import '../../../streaming/online_playlist.dart';
import '../../../streaming/spotify_playlist.dart';
import '../../../streaming/streaming_providers.dart';
import '../../data/library_providers.dart';
import 'm3u_import_sheet.dart';
import 'playlist_dialogs.dart';
import 'playlist_file_import.dart';
import 'playlist_import_progress.dart';

export 'playlist_import_progress.dart' show PlaylistImportProgress;

/// Asks for a Spotify or YouTube playlist link.
Future<String?> showPlaylistLinkDialog(BuildContext context) {
  return showTextInputDialog(
    context: context,
    title: 'Import playlist',
    decoration: const InputDecoration(
      hintText: 'Paste a Spotify or YouTube playlist link',
    ),
    confirmLabel: 'Import',
    keyboardType: TextInputType.url,
  );
}

/// Prompts for a link and imports the playlist. A blocking progress dialog is
/// shown while the import runs — matching a long Spotify playlist against
/// YouTube takes a while, and a silent dialog close looks like nothing
/// happened. Shows a pill toast on every outcome and opens the imported
/// playlist on success.
Future<void> importPlaylistLinkPrompt(
  BuildContext context, {
  ValueChanged<bool>? onBusyChanged,
}) async {
  final raw = await showPlaylistLinkDialog(context);
  if (raw == null || raw.trim().isEmpty) return;
  if (!context.mounted) return;

  final progress = showPlaylistImportProgress(context);
  try {
    await importPlaylistFromLink(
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

/// Imports the playlist at [raw] (Spotify or YouTube link), saves it, and
/// navigates to its detail screen. Returns true when a playlist was saved.
Future<bool> importPlaylistFromLink(
  BuildContext context,
  String raw, {
  ValueChanged<bool>? onBusyChanged,
  ValueChanged<PlaylistImportProgress>? onProgress,
  ValueChanged<int>? onSaved,
}) async {
  final spotifyUrl = normalizeSpotifyPlaylistUrl(raw);
  final youtubeUrl = normalizeYouTubePlaylistUrl(raw);
  if (spotifyUrl == null && youtubeUrl == null) {
    showPillToast(
      context,
      'That does not look like a Spotify or YouTube playlist link.',
    );
    return false;
  }

  final container = ProviderScope.containerOf(context, listen: false);
  final playlists = container.read(playlistControllerProvider);
  final spotifyImporter = container.read(spotifyPlaylistImporterProvider);
  final onlineImporter = container.read(onlinePlaylistImporterProvider);
  final search = container.read(onlineSearchProvider);

  onBusyChanged?.call(true);
  try {
    late OnlinePlaylist playlist;
    if (spotifyUrl != null) {
      onProgress?.call(
        const PlaylistImportProgress(stage: 'Reading Spotify playlist…'),
      );
      final imported = await spotifyImporter.importPlaylist(spotifyUrl);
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
        showPillToast(
          context,
          'Found ${imported.tracks.length} '
          '${imported.tracks.length == 1 ? 'track' : 'tracks'} on Spotify, '
          'but none could be matched on YouTube.',
        );
        return false;
      }
      playlist = OnlinePlaylist(
        title: imported.title,
        sourceUrl: spotifyUrl,
        uploader: 'Spotify',
        tracks: onlineTracks,
        thumbnailUrl: imported.thumbnailUrl,
      );
    } else {
      onProgress?.call(
        const PlaylistImportProgress(stage: 'Importing YouTube playlist…'),
      );
      playlist = await onlineImporter.import(youtubeUrl!);
    }

    onProgress?.call(const PlaylistImportProgress(stage: 'Saving playlist…'));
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
    final count = playlist.tracks.length;
    showPillToast(
      context,
      'Imported $count ${count == 1 ? 'track' : 'tracks'}',
    );
    context.pushNamed('playlist', pathParameters: {'id': '$id'});
    return true;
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

/// Playlists `+` action sheet: start a new playlist, import one from a
/// Spotify / YouTube link, or import a CSV/JSON export (Exportify, including
/// Liked Songs).
Future<void> showPlaylistAddSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Add playlist',
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('New playlist'),
              subtitle: const Text('Start with an empty playlist'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showCreatePlaylistDialog(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_check),
              title: const Text('Import playlist'),
              subtitle: const Text('Paste a Spotify or YouTube playlist link'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                importPlaylistLinkPrompt(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Import CSV or JSON'),
              subtitle: const Text('Exportify export, including Liked Songs'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                importPlaylistFilePrompt(context);
              },
            ),
            if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: const Text('Import M3U file'),
                subtitle: const Text('From your music folders'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  showM3uImportSheet(context);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}
