/// Remote lyrics sources.
///
/// Each source returns a [LyricsCandidate] (or null for "answered, no match")
/// and throws only for transport failures, so the fetcher can tell "offline"
/// apart from "nobody has this song". Text is normalised to LRC here — TTML is
/// converted, never stored — which keeps the existing SQLite cache readable.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/db/app_database.dart';
import 'lyrics_metadata.dart';
import 'ttml_parser.dart';

enum LyricsSync { plain, line, word }

class LyricsCandidate {
  const LyricsCandidate({
    required this.text,
    required this.source,
    required this.sync,
  });

  /// LRC, Enhanced LRC, or plain text — never TTML.
  final String text;

  /// Shown in the confirmation snackbar.
  final String source;

  final LyricsSync sync;

  bool get isEmpty => text.trim().isEmpty;
}

abstract class LyricsSource {
  String get name;
  Future<LyricsCandidate?> fetch(Track track);
}

const _headers = {'User-Agent': 'Spotilark/0.1'};

/// One-line debug log for missing-lyrics diagnosis (debug mode only). Records
/// the source, whether a candidate was found, and the query pair used — nothing
/// beyond the track metadata already passed in.
void _logQuery(
  String source,
  bool found,
  LyricsQuery raw,
  LyricsQuery cleaned,
) {
  if (kDebugMode) {
    debugPrint(
      'Lyrics[$source] found=$found raw="${raw.title} ${raw.artist}" '
      'cleaned="${cleaned.title} ${cleaned.artist}"',
    );
  }
}

final RegExp _wordTag = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
final RegExp _lineTag = RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]');

LyricsCandidate? candidateFromText(
  String? text,
  String source, {
  bool word = false,
}) {
  final value = text?.trim();
  if (value == null || value.isEmpty) return null;
  final sync = word || _wordTag.hasMatch(value)
      ? LyricsSync.word
      : _lineTag.hasMatch(value)
      ? LyricsSync.line
      : LyricsSync.plain;
  return LyricsCandidate(text: value, source: source, sync: sync);
}

Future<Object?> _getJson(http.Client client, Uri uri, Duration timeout) async {
  final res = await client.get(uri, headers: _headers).timeout(timeout);
  if (res.statusCode != 200) return null;
  return jsonDecode(res.body);
}

/// LRCLIB — the broad, keyless, line-synced baseline.
class LrclibSource implements LyricsSource {
  LrclibSource(this._client, {this.timeout = const Duration(seconds: 8)});

  final http.Client _client;
  final Duration timeout;

  @override
  String get name => 'LRCLIB';

  @override
  Future<LyricsCandidate?> fetch(Track track) async {
    final album = track.album.trim();
    final durationSec = (track.durationMs / 1000).round();

    // Exact endpoint needs album + duration; without them it 400s.
    final canExact =
        track.artist.trim().isNotEmpty && album.isNotEmpty && durationSec > 0;

    final raw = LyricsQuery(
      title: track.title.trim(),
      artist: track.artist.trim(),
    );
    final cleaned = cleanLyricsQuery(raw.title, raw.artist);

    // 1. Exact endpoint with the RAW title/artist — a database entry may
    //    legitimately contain "(Remastered)".
    if (canExact) {
      final candidate = await _exact(raw.title, raw.artist, album, durationSec);
      if (candidate != null) {
        _logQuery(name, true, raw, cleaned);
        return candidate;
      }
    }

    // 2. Exact endpoint with the cleaned pair, if it differs.
    if (canExact &&
        (cleaned.title != raw.title || cleaned.artist != raw.artist)) {
      final candidate = await _exact(
        cleaned.title,
        cleaned.artist,
        album,
        durationSec,
      );
      if (candidate != null) {
        _logQuery(name, true, raw, cleaned);
        return candidate;
      }
    }

    // 3. Search with the cleaned pair. A clean track repeats the raw query in
    //    step 4, so that step is skipped when the two collapse to the same
    //    string — one search is enough.
    final cleanedSearchQuery = '${cleaned.title} ${cleaned.artist}'.trim();
    final cleanedSearch = await _search(cleanedSearchQuery);
    if (cleanedSearch != null) {
      _logQuery(name, true, raw, cleaned);
      return cleanedSearch;
    }

    // 4. Search with the raw pair.
    final rawSearchQuery = '${raw.title} ${raw.artist}'.trim();
    if (rawSearchQuery != cleanedSearchQuery) {
      final rawSearch = await _search(rawSearchQuery);
      if (rawSearch != null) {
        _logQuery(name, true, raw, cleaned);
        return rawSearch;
      }
    }

    _logQuery(name, false, raw, cleaned);
    return null;
  }

  Future<LyricsCandidate?> _exact(
    String title,
    String artist,
    String album,
    int durationSec,
  ) async {
    final json = await _getJson(
      _client,
      Uri.https('lrclib.net', '/api/get', {
        'artist_name': artist,
        'track_name': title,
        'album_name': album,
        'duration': '$durationSec',
      }),
      timeout,
    );
    if (json is Map) {
      return _fromEntry(json);
    }
    return null;
  }

  Future<LyricsCandidate?> _search(String query) async {
    if (query.isEmpty) return null;
    final json = await _getJson(
      _client,
      Uri.https('lrclib.net', '/api/search', {'q': query}),
      timeout,
    );
    if (json is! List) return null;
    final entries = json.whereType<Map>().toList(growable: false);

    // Prefer the first SYNCED result; fall back to any plain one. (The list
    // is already best-match-ordered.)
    for (final entry in entries) {
      if (entry['instrumental'] == true) continue;
      final synced = entry['syncedLyrics'];
      if (synced is String && synced.trim().isNotEmpty) {
        return candidateFromText(synced, name);
      }
    }
    for (final entry in entries) {
      final candidate = _fromEntry(entry);
      if (candidate != null) return candidate;
    }
    return null;
  }

  LyricsCandidate? _fromEntry(Map<Object?, Object?> json) {
    if (json['instrumental'] == true) return null;
    final synced = json['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) {
      return candidateFromText(synced, name);
    }
    final plain = json['plainLyrics'];
    if (plain is String && plain.trim().isNotEmpty) {
      return candidateFromText(plain, name);
    }
    return null;
  }
}

/// SyncLRC — keyless word-by-word Enhanced LRC, 30 requests/minute.
class SyncLrcSource implements LyricsSource {
  SyncLrcSource(this._client, {this.timeout = const Duration(seconds: 4)});

  final http.Client _client;
  final Duration timeout;

  @override
  String get name => 'SyncLRC';

  @override
  Future<LyricsCandidate?> fetch(Track track) async {
    final raw = LyricsQuery(
      title: track.title.trim(),
      artist: track.artist.trim(),
    );
    if (raw.title.isEmpty) {
      _logQuery(name, false, raw, raw);
      return null;
    }

    final cleaned = cleanLyricsQuery(raw.title, raw.artist);
    final query =
        cleaned.title.isNotEmpty &&
            (cleaned.title != raw.title || cleaned.artist != raw.artist)
        ? cleaned
        : raw;

    final album = track.album.trim();
    final durationSec = (track.durationMs / 1000).round();
    final json = await _getJson(
      _client,
      Uri.https('api.synclrc.dev', '/lyrics', {
        'track': query.title,
        'artist': query.artist,
        if (album.isNotEmpty) 'album': album,
        if (durationSec > 0) 'duration': '$durationSec',
      }),
      timeout,
    );
    if (json is! Map) {
      _logQuery(name, false, raw, cleaned);
      return null;
    }
    if (json['instrumental'] == true) {
      _logQuery(name, false, raw, cleaned);
      return null;
    }

    final karaoke = json['karaoke'];
    if (karaoke is String && karaoke.trim().isNotEmpty) {
      final candidate = candidateFromText(karaoke, name, word: true);
      _logQuery(name, true, raw, cleaned);
      return candidate;
    }
    final synced = json['synced'];
    if (synced is String && synced.trim().isNotEmpty) {
      final candidate = candidateFromText(synced, name);
      _logQuery(name, true, raw, cleaned);
      return candidate;
    }
    final plain = json['plain'];
    final candidate = candidateFromText(plain is String ? plain : null, name);
    _logQuery(name, candidate != null, raw, cleaned);
    return candidate;
  }
}

/// Genius — optional, compiled in only with `--dart-define
/// GENIUS_ACCESS_TOKEN=…`. Plain text, so it can never beat a synced source.
class GeniusSource implements LyricsSource {
  GeniusSource(
    this._client,
    this._token, {
    this.timeout = const Duration(seconds: 8),
  });

  final http.Client _client;
  final String _token;
  final Duration timeout;

  static final _block = RegExp(
    r'data-lyrics-container="true"[^>]*>(.*?)</div>',
    dotAll: true,
  );
  static final _br = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final _anyTag = RegExp(r'<[^>]+>');
  static final _footnoteOnly = RegExp(r'^\[\d+\]$');

  @override
  String get name => 'Genius';

  @override
  Future<LyricsCandidate?> fetch(Track track) async {
    final query = Uri.encodeQueryComponent(
      '${track.title} ${track.artist}'.trim(),
    );
    final search = await _client
        .get(
          Uri.parse('https://api.genius.com/search?q=$query'),
          headers: {..._headers, 'Authorization': 'Bearer $_token'},
        )
        .timeout(timeout);
    if (search.statusCode != 200) return null;

    final decoded = jsonDecode(search.body);
    if (decoded is! Map) return null;
    final hits = (decoded['response'] as Map?)?['hits'];
    if (hits is! List || hits.isEmpty) return null;

    final first = hits.first;
    final hit = first is Map ? first['result'] : null;
    final url = hit is Map ? hit['url'] : null;
    if (url is! String || url.isEmpty) return null;

    final page = await _client
        .get(Uri.parse(url), headers: _headers)
        .timeout(timeout);
    if (page.statusCode != 200) return null;
    return candidateFromText(_extract(page.body), name);
  }

  /// Genius wraps lyrics in one or more `div[data-lyrics-container]` blocks
  /// separated by `<br/>`; annotations are inline spans.
  String? _extract(String html) {
    final blocks = _block
        .allMatches(html)
        .map((m) => m.group(1)!)
        .toList(growable: false);
    if (blocks.isEmpty) return null;

    final text = blocks
        .join('\n')
        .replaceAll(_br, '\n')
        .replaceAll(_anyTag, '')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#x27;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');

    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !_footnoteOnly.hasMatch(line))
        .toList(growable: false);

    return lines.isEmpty ? null : lines.join('\n');
  }
}

/// Lyrics.ovh — plain text, last resort.
class LyricsOvhSource implements LyricsSource {
  LyricsOvhSource(this._client, {this.timeout = const Duration(seconds: 8)});

  final http.Client _client;
  final Duration timeout;

  @override
  String get name => 'Lyrics.ovh';

  @override
  Future<LyricsCandidate?> fetch(Track track) async {
    final artist = track.artist.trim();
    final title = track.title.trim();
    if (title.isEmpty) return null;

    final res = await _client
        .get(
          Uri.parse(
            'https://api.lyrics.ovh/v1/'
            '${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}',
          ),
          headers: _headers,
        )
        .timeout(timeout);
    if (res.statusCode != 200) return null;

    final decoded = jsonDecode(res.body);
    final lyrics = decoded is Map ? decoded['lyrics'] : null;
    if (lyrics is! String) return null;
    return candidateFromText(lyrics.replaceAll('\r\n', '\n'), name);
  }
}

/// Future Unison/BetterLyrics adapter: TTML in, Enhanced LRC out.
LyricsCandidate? candidateFromTtml(
  String? xml,
  String source, {
  bool word = true,
}) {
  if (xml == null || xml.trim().isEmpty) return null;
  final lrc = TtmlParser.toEnhancedLrc(xml);
  if (lrc == null) return null;
  return candidateFromText(lrc, source, word: word);
}
