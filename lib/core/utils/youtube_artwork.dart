/// YouTube serves the same still at several sizes. Extractors and saved
/// playlist snapshots often carry the soft 480×360 `hqdefault` (or smaller);
/// the `maxresdefault` master is 1280×720.
///
/// [youtubeMaxresArtwork] rewrites any `i.ytimg.com` / `img.youtube.com`
/// still to that master, keeping the video id and dropping signed query
/// params (which only apply to the original size). Non-YouTube URLs pass
/// through untouched, so local files, downloads and Spotify CDN covers are
/// unaffected.
library;

final RegExp _youtubeStill = RegExp(
  r'(?:i\.ytimg\.com|img\.youtube\.com)/vi/([A-Za-z0-9_-]{11})/',
);

String? youtubeMaxresArtwork(String? url) {
  if (url == null || url.isEmpty) return url;
  final match = _youtubeStill.firstMatch(url);
  if (match == null) return url;
  return 'https://i.ytimg.com/vi/${match.group(1)}/maxresdefault.jpg';
}

/// The always-present `hqdefault` still for a YouTube artwork URL, used as a
/// one-shot fallback when a video has no `maxresdefault` master. Returns null
/// for non-YouTube URLs so callers keep their existing placeholder path.
String? youtubeFallbackArtwork(String? url) {
  if (url == null || url.isEmpty) return null;
  final match = _youtubeStill.firstMatch(url);
  if (match == null) return null;
  return 'https://i.ytimg.com/vi/${match.group(1)}/hqdefault.jpg';
}
