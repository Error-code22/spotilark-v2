/// Android playlist import: NewPipe Extractor through `yt_extractor`.
///
/// One playlist page at a time, capped by [maxImportedPlaylistEntries]. The
/// saved snapshot contains ids and display metadata only.
library;

import 'package:yt_extractor/yt_extractor.dart' as yt;

import 'online_playlist.dart';
import 'online_search.dart';
import 'yt_extractor_online_search.dart';

class YtExtractorPlaylistImporter implements OnlinePlaylistImporter {
  YtExtractorPlaylistImporter({yt.YtExtractor? extractor})
    : _extractor =
          extractor ?? yt.YtExtractor(timeout: const Duration(seconds: 30));

  final yt.YtExtractor _extractor;

  @override
  Future<OnlinePlaylist> import(String url) async {
    final playlistId = youTubePlaylistIdFromUrl(url);
    if (playlistId == null) {
      throw const OnlinePlaylistException(
        'That does not look like a YouTube playlist link.',
      );
    }
    final sourceUrl = youTubePlaylistUrl(playlistId);

    String? sessionId;
    try {
      final first = await _extractor.getPlaylist(sourceUrl);
      sessionId = first.sessionId;

      final tracks = <OnlineTrack>[];
      appendOnlinePlaylistTracks(
        tracks,
        onlineTracksFromSearchItems(
          first.items,
          limit: maxImportedPlaylistEntries,
        ),
      );

      var pageHasNext = first.hasNext;
      var pageSession = first.sessionId;
      var pageCount = 0;
      while (pageHasNext &&
          pageSession.isNotEmpty &&
          tracks.length < maxImportedPlaylistEntries &&
          pageCount < 50) {
        pageCount++;
        final next = await _extractor.loadMore(pageSession);
        if (next.sessionId.isNotEmpty) {
          pageSession = next.sessionId;
          sessionId = next.sessionId;
        }
        appendOnlinePlaylistTracks(
          tracks,
          onlineTracksFromSearchItems(
            next.items,
            limit: maxImportedPlaylistEntries,
          ),
        );
        pageHasNext = next.hasNext;
      }

      if (tracks.isEmpty) {
        throw const OnlinePlaylistException(
          'This playlist has no playable videos.',
        );
      }

      // Playlist-level thumbnail: best-effort. NewPipe's playlist result may
      // expose a thumbnail URL; fall back to the first track's thumbnail.
      String? playlistThumbnail;
      try {
        final thumbUrl = (first as dynamic).thumbnailUrl;
        if (thumbUrl is String && thumbUrl.isNotEmpty) {
          playlistThumbnail = thumbUrl;
        }
      } catch (_) {
        playlistThumbnail = null;
      }
      if (playlistThumbnail == null && tracks.isNotEmpty) {
        playlistThumbnail = tracks.first.thumbnailUrl;
      }

      return OnlinePlaylist(
        title: first.name.trim().isEmpty ? 'YouTube playlist' : first.name,
        uploader: first.uploaderName.trim(),
        sourceUrl: sourceUrl,
        thumbnailUrl: playlistThumbnail,
        tracks: tracks,
      );
    } on yt.YtExtractorException catch (error) {
      throw OnlinePlaylistException(_messageFor(error), error);
    } finally {
      final id = sessionId;
      if (id != null && id.isNotEmpty) {
        try {
          await _extractor.dispose(id);
        } catch (_) {
          // Sessions also expire on their own.
        }
      }
    }
  }

  String _messageFor(yt.YtExtractorException error) {
    return switch (error) {
      yt.NetworkException() =>
        'Could not reach YouTube. Check your connection.',
      yt.ReCaptchaException() =>
        'YouTube is rate-limiting this device. Try again in a minute.',
      yt.NotFoundException() => 'YouTube could not find that playlist.',
      yt.ExtractorTimeoutException() => 'YouTube timed out while importing.',
      _ => error.message,
    };
  }
}
