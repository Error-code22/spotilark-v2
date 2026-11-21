/// Remote lyrics sources.
///
/// Each source returns a [LyricsCandidate] (or null for "answered, no match")
/// and throws only for transport failures, so the fetcher can tell "offline"
/// apart from "nobody has this song". Text is normalised to LRC here — TTML is
/// converted, never stored — which keeps the existing SQLite cache readable.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/db/app_database.dart';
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
    final title = track.title.trim();
    final artist = track.artist.trim();
    final album = track.album.trim();
    final durationSec = (track.durationMs / 1000).round();

    // Exact endpoint needs album + duration; without them it 400s.
    if (artist.isNotEmpty && album.isNotEmpty && durationSec > 0) {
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
        final candidate = _fromEntry(json);
        if (candidate != null) return candidate;
      }
    }

    return _search('$title $artist'.trim());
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
    final title = track.title.trim();
    final artist = track.artist.trim();
    if (title.isEmpty) return null;

    final album = track.album.trim();
    final durationSec = (track.durationMs / 1000).round();
    final json = await _getJson(
      _client,
      Uri.https('api.synclrc.dev', '/lyrics', {
        'track': title,
        'artist': artist,
        if (album.isNotEmpty) 'album': album,
        if (durationSec > 0) 'duration': '$durationSec',
      }),
      timeout,
    );
    if (json is! Map) return null;
    if (json['instrumental'] == true) return null;

    final karaoke = json['karaoke'];
    if (karaoke is String && karaoke.trim().isNotEmpty) {
      return candidateFromText(karaoke, name, word: true);
    }
    final synced = json['synced'];
    if (synced is String && synced.trim().isNotEmpty) {
      return candidateFromText(synced, name);
    }
    final plain = json['plain'];
    return candidateFromText(plain is String ? plain : null, name);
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
