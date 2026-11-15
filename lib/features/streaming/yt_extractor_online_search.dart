/// Android online search: NewPipe Extractor through `yt_extractor`.
///
/// Keyless, like the M1 resolver. No Supabase call and no YouTube Data API
/// quota — the same on-device extractor that turns a video id into a stream
/// also performs discovery.
library;

import 'package:yt_extractor/yt_extractor.dart' as yt;

import 'online_search.dart';
import 'stream_models.dart';

class YtExtractorOnlineSearch implements OnlineSearch {
  YtExtractorOnlineSearch({yt.YtExtractor? extractor})
    : _extractor =
          extractor ?? yt.YtExtractor(timeout: const Duration(seconds: 30));

  final yt.YtExtractor _extractor;

  @override
  Future<List<OnlineTrack>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <OnlineTrack>[];

    try {
      final page = await _extractor.search(
        trimmed,
        filter: yt.SearchFilter.videos,
      );
      return onlineTracksFromSearchItems(page.items);
    } on yt.YtExtractorException catch (error) {
      throw OnlineSearchException(_messageFor(error), error);
    } catch (error) {
      throw OnlineSearchException('YouTube search failed.', error);
    }
  }

  String _messageFor(yt.YtExtractorException error) {
    return switch (error) {
      yt.NetworkException() =>
        'Could not reach YouTube. Check your connection.',
      yt.ReCaptchaException() =>
        'YouTube is rate-limiting this device. Try again in a minute.',
      yt.NotFoundException() => 'YouTube returned no results.',
      yt.ExtractorTimeoutException() => 'YouTube search timed out.',
      _ => error.message,
    };
  }
}

/// Pure mapping from NewPipe search items, kept public for tests.
List<OnlineTrack> onlineTracksFromSearchItems(
  Iterable<yt.SearchItem> items, {
  int limit = 25,
}) {
  final tracks = <OnlineTrack>[];
  final seen = <String>{};

  for (final item in items) {
    if (item.infoType != yt.InfoType.stream &&
        item.infoType != yt.InfoType.live) {
      continue;
    }

    final videoId = normalizeVideoId(item.url);
    if (!isYouTubeVideoId(videoId) || !seen.add(videoId)) continue;

    final thumbnail = _bestThumbnail(item, videoId);
    tracks.add(
      OnlineTrack(
        videoId: videoId,
        title: item.name.trim().isEmpty ? videoId : item.name.trim(),
        uploader: item.uploaderName?.trim() ?? '',
        duration: Duration(seconds: item.duration ?? 0),
        thumbnailUrl: thumbnail,
      ),
    );
    if (tracks.length >= limit) break;
  }

  return tracks;
}

String _bestThumbnail(yt.SearchItem item, String videoId) {
  yt.YtImage? best;
  for (final image in item.thumbnails) {
    if (image.url.isEmpty) continue;
    if (best == null || image.width > best.width) best = image;
  }
  return best?.url ?? youtubeThumbnailUrl(videoId);
}
