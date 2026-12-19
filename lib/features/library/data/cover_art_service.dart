/// Cover art fetcher for albums missing local art.
///
/// Queries MusicBrainz (via Cover Art Archive) first, then falls back to iTunes.
/// Never throws — a missing cover is a normal miss, not an error.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cover_art_eligibility.dart';
import 'cover_art_match.dart';

/// Outcome of a catalog lookup — distinguishes a definitive miss from a
/// transport failure so callers can cache misses and notice when offline.
enum CoverArtLookupStatus { found, notFound, failed }

/// Result of [CoverArtService.lookup].
class CoverArtLookup {
  const CoverArtLookup.found({required this.url, required this.source})
    : status = CoverArtLookupStatus.found;

  const CoverArtLookup.notFound()
    : status = CoverArtLookupStatus.notFound,
      url = null,
      source = null;

  const CoverArtLookup.failed()
    : status = CoverArtLookupStatus.failed,
      url = null,
      source = null;

  final CoverArtLookupStatus status;

  /// Cover image URL when [status] is [CoverArtLookupStatus.found].
  final String? url;

  /// Catalog that supplied the hit ("MusicBrainz" / "iTunes").
  final String? source;
}

/// Tracks whether any catalog actually answered during a lookup.
class _Probe {
  bool attempted = false;
  bool answered = false;
}

class _CoverHit {
  const _CoverHit(this.url, this.source);

  final String url;
  final String source;
}

/// Fetches album cover URLs from public catalogs.
class CoverArtService {
  CoverArtService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const userAgent = 'Spotilark/1.0';
  static const _musicBrainzSearchTimeout = Duration(seconds: 8);
  static const _coverHeadTimeout = Duration(seconds: 5);
  static const _itunesSearchTimeout = Duration(seconds: 8);

  /// Looks up a cover image URL for [album] and/or [title].
  ///
  /// Tries the album leg first (MusicBrainz Cover Art Archive, then iTunes).
  /// When [title] is given and the album leg misses — or [album] is empty,
  /// as for loose songs with no album tag — falls back to a song-level search
  /// using the title. The returned [CoverArtLookupStatus] distinguishes a
  /// definitive catalog miss from a transport failure.
  ///
  /// Never throws.
  Future<CoverArtLookup> lookup({
    String? album,
    String? artist,
    String? title,
  }) async {
    final probe = _Probe();
    final rawAlbum = album ?? '';
    final rawTitle = title ?? '';
    final rawArtist = artist;
    final cleanedArtist = rawArtist != null ? cleanTitle(rawArtist) : null;

    // Voice notes/recordings and placeholder tags must never be looked up:
    // title-only catalog hits would attach a random cover to them.
    if (!isUsableCoverArtMetadata(
      album: rawAlbum,
      artist: rawArtist,
      title: rawTitle,
    )) {
      return const CoverArtLookup.notFound();
    }

    if (rawAlbum.trim().isNotEmpty) {
      final hit = await _searchLeg(
        rawQuery: rawAlbum,
        cleanedQuery: cleanTitle(rawAlbum),
        rawArtist: rawArtist,
        cleanedArtist: cleanedArtist,
        probe: probe,
      );
      if (hit != null) {
        return CoverArtLookup.found(url: hit.url, source: hit.source);
      }
    }

    if (rawTitle.trim().isNotEmpty) {
      final hit = await _searchLeg(
        rawQuery: rawTitle,
        cleanedQuery: cleanTitle(rawTitle),
        rawArtist: rawArtist,
        cleanedArtist: cleanedArtist,
        probe: probe,
      );
      if (hit != null) {
        return CoverArtLookup.found(url: hit.url, source: hit.source);
      }
    }

    if (probe.attempted && !probe.answered) {
      return const CoverArtLookup.failed();
    }
    return const CoverArtLookup.notFound();
  }

  Future<_CoverHit?> _searchLeg({
    required String rawQuery,
    required String cleanedQuery,
    required String? rawArtist,
    required String? cleanedArtist,
    required _Probe probe,
  }) async {
    // Try MusicBrainz first.
    final mbUrl = await _fetchFromMusicBrainz(
      cleanedQuery,
      cleanedArtist,
      probe,
    );
    if (mbUrl != null) return _CoverHit(mbUrl, 'MusicBrainz');

    // Fall back to iTunes.
    final itunesUrl = await _fetchFromItunes(
      cleanedQuery,
      cleanedArtist,
      probe,
    );
    if (itunesUrl != null) return _CoverHit(itunesUrl, 'iTunes');

    // Try raw (uncleaned) as last resort for iTunes.
    if (cleanedQuery != rawQuery ||
        (cleanedArtist != null && cleanedArtist != rawArtist)) {
      final rawUrl = await _fetchFromItunes(rawQuery, rawArtist, probe);
      if (rawUrl != null) return _CoverHit(rawUrl, 'iTunes');
    }
    return null;
  }

  /// Fetches a cover image URL for the given album and artist.
  ///
  /// Returns null when nothing is found. Never throws.
  Future<String?> fetchCoverUrl(String album, String? artist) async {
    final result = await lookup(album: album, artist: artist);
    return result.url;
  }

  /// Strips common noise from track/album/artist strings.
  static String cleanTitle(String input) {
    var s = input.trim();

    // Remove parenthetical/bracketed noise groups
    final noisePatterns = [
      r'\([^)]*\b(official|video|lyrics|audio|vevo|topic|music)\b[^)]*\)',
      r'\[[^\]]*\b(official|video|lyrics|audio|vevo|topic|music|sped|slowed|nightcore|tiktok)\b[^)]*\]',
      r'\([^)]*\b(sped up|slowed down|nightcore|tiktok viral|viral)\b[^)]*\)',
      r'\[[^\]]*\b(sped up|slowed down|nightcore|tiktok viral|viral)\b[^)]*\]',
    ];

    for (final pattern in noisePatterns) {
      s = s.replaceAll(RegExp(pattern, caseSensitive: false), '');
    }

    // Remove standalone noise words in parentheses/brackets
    s = s.replaceAll(
      RegExp(
        r'\((official|video|lyrics|audio|vevo|topic)\)',
        caseSensitive: false,
      ),
      '',
    );
    s = s.replaceAll(
      RegExp(
        r'\[(official|video|lyrics|audio|vevo|topic|sped up|slowed|nightcore)\]',
        caseSensitive: false,
      ),
      '',
    );

    // Peel trailing " - <noise>" segments FIRST (before standalone noise)
    const trailingNoise = [
      'official video',
      'official audio',
      'lyrics',
      'music video',
      'vevo',
      'topic',
      'sped up',
      'slowed',
      'nightcore',
      'tiktok viral',
      'viral',
      'audio',
      'video',
    ];

    for (final noise in trailingNoise) {
      final pattern = RegExp(
        r'\s*-\s*' + RegExp.escape(noise) + r'\s*$',
        caseSensitive: false,
      );
      s = s.replaceAll(pattern, '');
    }

    // Remove standalone noise words (not in parentheses/brackets, not trailing with " - ")
    // These are common suffixes that appear after the actual title
    const standaloneNoise = [
      'official video',
      'official audio',
      'lyrics',
      'music video',
      'vevo',
      'topic',
      'sped up',
      'slowed',
      'nightcore',
      'tiktok viral',
      'viral',
      'audio',
      'video',
    ];

    for (final noise in standaloneNoise) {
      // Match noise as whole word at end of string, possibly preceded by whitespace
      final pattern = RegExp(
        r'\s+' + RegExp.escape(noise) + r'\s*$',
        caseSensitive: false,
      );
      s = s.replaceAll(pattern, '');
    }

    // Clean up extra whitespace
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();

    return s;
  }

  Future<String?> _fetchFromMusicBrainz(
    String album,
    String? artist,
    _Probe probe,
  ) async {
    // Search for recordings matching the album/title and artist
    final queryParts = ['recording:"$album"'];
    if (artist != null && artist.isNotEmpty) {
      queryParts.add('artist:"$artist"');
    }
    final query = queryParts.join(' AND ');
    final searchUrl = Uri.https('musicbrainz.org', '/ws/2/recording', {
      'query': query,
      'limit': '5',
      'fmt': 'json',
    });

    probe.attempted = true;
    http.Response searchResponse;
    try {
      searchResponse = await _client
          .get(searchUrl, headers: {'User-Agent': userAgent})
          .timeout(_musicBrainzSearchTimeout);
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }

    // One retry on 503/429
    if (searchResponse.statusCode == 503 || searchResponse.statusCode == 429) {
      await Future.delayed(const Duration(milliseconds: 1500));
      try {
        searchResponse = await _client
            .get(searchUrl, headers: {'User-Agent': userAgent})
            .timeout(_musicBrainzSearchTimeout);
      } on TimeoutException {
        return null;
      } catch (_) {
        return null;
      }
    }

    if (searchResponse.statusCode != 200) {
      // A reachable catalog with a client error is a definitive miss; 5xx /
      // 429 after the retry leaves `answered` false (treated as failed).
      if (searchResponse.statusCode < 500 && searchResponse.statusCode != 429) {
        probe.answered = true;
      }
      return null;
    }

    final Map<String, dynamic> searchData;
    try {
      final decoded = jsonDecode(searchResponse.body);
      if (decoded is! Map<String, dynamic>) return null;
      searchData = decoded;
    } catch (_) {
      return null;
    }
    probe.answered = true;
    final recordings = searchData['recordings'] as List<dynamic>?;

    if (recordings == null || recordings.isEmpty) return null;

    // For each recording, check its releases for cover art
    for (final recording in recordings) {
      final releases = recording['releases'] as List<dynamic>?;
      if (releases == null || releases.isEmpty) continue;

      for (final release in releases) {
        final releaseId = release['id'] as String?;
        if (releaseId == null) continue;

        final coverUrl =
            'https://coverartarchive.org/release/$releaseId/front-250';

        // HEAD request to verify the cover exists
        try {
          final headResponse = await _client
              .head(Uri.parse(coverUrl), headers: {'User-Agent': userAgent})
              .timeout(_coverHeadTimeout);

          if (headResponse.statusCode == 200 ||
              headResponse.statusCode == 307) {
            return coverUrl;
          }
        } on TimeoutException {
          continue;
        } catch (_) {
          continue;
        }

        // Respect rate limit: 1 req/s to Cover Art Archive
        await Future.delayed(const Duration(milliseconds: 1100));
      }
    }
    return null;
  }

  Future<String?> _fetchFromItunes(
    String album,
    String? artist,
    _Probe probe,
  ) async {
    try {
      final termParts = <String>[];
      if (artist != null && artist.isNotEmpty) termParts.add(artist);
      termParts.add(album);
      final term = termParts.join(' ');

      final searchUrl = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'media': 'music',
        'entity': 'song',
        'limit': '5',
      });

      probe.attempted = true;
      final response = await _client
          .get(searchUrl, headers: {'User-Agent': userAgent})
          .timeout(_itunesSearchTimeout);

      if (response.statusCode == 200) {
        probe.answered = true;
      } else {
        if (response.statusCode < 500 && response.statusCode != 429) {
          probe.answered = true;
        }
        return null;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final results = data['results'] as List<dynamic>?;

      if (results == null || results.isEmpty) return null;

      for (final result in results) {
        if (result is! Map) continue;
        final artworkUrl = result['artworkUrl100'] as String?;
        if (artworkUrl == null) continue;
        if (!iTunesResultMatches(result, query: album, artist: artist)) {
          continue;
        }

        // Upgrade to 600x600
        final highResUrl = artworkUrl.replaceAll('100x100bb', '600x600bb');
        return highResUrl;
      }
    } on TimeoutException {
      // Timeout — give up
    } catch (_) {
      // Any error — give up
    }
    return null;
  }

  /// Closes the underlying HTTP client if we created it.
  void dispose() {
    _client.close();
  }
}
