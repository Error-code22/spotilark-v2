/// M8d — remote lyrics fetch (the M5b deferral).
///
/// Keyless-first chain, best quality first:
///   1. **LRCLIB** (lrclib.net) — the only keyless source that returns SYNCED
///      LRC, so it gets first refusal. Exact lookup when album + duration are
///      known, free-text search otherwise.
///   2. **Genius** — OPTIONAL, only when built with
///      `--dart-define GENIUS_ACCESS_TOKEN=…`. Official search API for the
///      page URL, then the lyric page scraped to plain text (the API itself
///      serves no lyrics). Brittle by nature, so it can never be the reason a
///      fetch fails.
///   3. **Lyrics.ovh** — plain text, last resort.
///
/// Every source is best-effort: a timeout / non-200 / malformed body just
/// moves on. "Nothing answered" is [LyricsFetchStatus.failed]; "everyone
/// answered, nobody has it" is [LyricsFetchStatus.notFound] — the page words
/// those differently. LRCLIB's `instrumental` flag is treated as no lyrics
/// (the chain continues; the other sources generally agree).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/db/app_database.dart';
import 'lrc_parser.dart';

enum LyricsFetchStatus { found, notFound, failed }

class LyricsFetchResult {
  const LyricsFetchResult.found(this.document, this.source, this.lrcText)
    : status = LyricsFetchStatus.found;

  const LyricsFetchResult.notFound()
    : status = LyricsFetchStatus.notFound,
      document = null,
      source = null,
      lrcText = null;

  const LyricsFetchResult.failed()
    : status = LyricsFetchStatus.failed,
      document = null,
      source = null,
      lrcText = null;

  final LyricsFetchStatus status;

  /// Parsed lyrics when [status] is [LyricsFetchStatus.found].
  final LrcDocument? document;

  /// Source name for the confirmation snackbar ("LRCLIB").
  final String? source;

  /// The source text EXACTLY as received — the controller stores it in the
  /// local `lyrics` table, so repeated opens never hit the network again.
  final String? lrcText;
}

/// Track metadata in, [LyricsFetchResult] out. No caching, no DB, no UI — the
/// controller (lyrics_providers.dart) owns all of that.
class LyricsFetcher {
  /// [client] is positional on purpose: the field is private, and Dart only
  /// allows `this._x` initializing formals for positional parameters.
  LyricsFetcher(
    this._client, {
    this.geniusToken = const String.fromEnvironment('GENIUS_ACCESS_TOKEN'),
    this.timeout = const Duration(seconds: 8),
  });

  final http.Client _client;

  /// Empty => the Genius step is skipped entirely (the keyless chain).
  final String geniusToken;

  final Duration timeout;

  /// LRCLIB's docs ask for a User-Agent that identifies the app.
  static const _headers = {'User-Agent': 'Spotilark/0.1'};

  Future<LyricsFetchResult> fetch(Track track) async {
    if (track.title.trim().isEmpty) {
      return const LyricsFetchResult.notFound();
    }

    var answered = false;

    final chain = <(String, Future<String?> Function())>[
      ('LRCLIB', () => _lrclib(track)),
      if (geniusToken.isNotEmpty) ('Genius', () => _genius(track)),
      ('Lyrics.ovh', () => _lyricsOvh(track)),
    ];

    for (final (name, run) in chain) {
      String? text;
      try {
        text = await run();
        answered = true;
      } catch (_) {
        continue; // Transport error / timeout — the next source may work.
      }
      if (text == null) continue;
      final doc = LrcParser.parse(text);
      if (doc.isEmpty) continue;
      return LyricsFetchResult.found(doc, name, text);
    }

    return answered
        ? const LyricsFetchResult.notFound()
        : const LyricsFetchResult.failed();
  }

  // ── LRCLIB ───────────────────────────────────────────────────────────────

  Future<String?> _lrclib(Track track) async {
    final title = track.title.trim();
    final artist = track.artist.trim();
    final album = track.album.trim();
    final durationSec = (track.durationMs / 1000).round();

    // Exact endpoint needs album + duration; without them it 400s.
    if (artist.isNotEmpty && album.isNotEmpty && durationSec > 0) {
      final json = await _getJson(
        Uri.https('lrclib.net', '/api/get', {
          'artist_name': artist,
          'track_name': title,
          'album_name': album,
          'duration': '$durationSec',
        }),
      );
      if (json is Map) {
        final text = _lrclibText(json);
        if (text != null) return text;
      }
    }

    return _lrclibSearch('$title $artist'.trim());
  }

  Future<String?> _lrclibSearch(String query) async {
    if (query.isEmpty) return null;
    final json = await _getJson(
      Uri.https('lrclib.net', '/api/search', {'q': query}),
    );
    if (json is! List) return null;
    final entries = json.whereType<Map>().toList();

    // Prefer the first SYNCED result; fall back to any plain one. (The list
    // is already best-match-ordered.)
    for (final entry in entries) {
      final synced = entry['syncedLyrics'];
      if (entry['instrumental'] != true &&
          synced is String &&
          synced.trim().isNotEmpty) {
        return synced;
      }
    }
    for (final entry in entries) {
      final text = _lrclibText(entry);
      if (text != null) return text;
    }
    return null;
  }

  String? _lrclibText(Map<Object?, Object?> json) {
    if (json['instrumental'] == true) return null;
    final synced = json['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) return synced;
    final plain = json['plainLyrics'];
    if (plain is String && plain.trim().isNotEmpty) return plain;
    return null;
  }

  // ── Genius (optional) ────────────────────────────────────────────────────

  Future<String?> _genius(Track track) async {
    final query = Uri.encodeQueryComponent(
      '${track.title} ${track.artist}'.trim(),
    );
    final searchRes = await _client
        .get(
          Uri.parse('https://api.genius.com/search?q=$query'),
          headers: {..._headers, 'Authorization': 'Bearer $geniusToken'},
        )
        .timeout(timeout);
    if (searchRes.statusCode != 200) return null;

    final decoded = jsonDecode(searchRes.body);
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
    return _extractGeniusLyrics(page.body);
  }

  static final _geniusBlock = RegExp(
    r'data-lyrics-container="true"[^>]*>(.*?)</div>',
    dotAll: true,
  );
  static final _br = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final _anyTag = RegExp(r'<[^>]+>');
  static final _footnoteOnly = RegExp(r'^\[\d+\]$');

  /// Genius wraps lyrics in one or more `div[data-lyrics-container]` blocks
  /// separated by `<br/>`; annotations are inline spans. Good enough for the
  /// plain-text path — a miss returns null and Lyrics.ovh gets its turn.
  String? _extractGeniusLyrics(String html) {
    final blocks = _geniusBlock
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
        // Numeric footnote markers ([12]) are annotation links, not lyrics.
        .where((line) => line.isNotEmpty && !_footnoteOnly.hasMatch(line))
        .toList(growable: false);

    return lines.isEmpty ? null : lines.join('\n');
  }

  // ── Lyrics.ovh ───────────────────────────────────────────────────────────

  Future<String?> _lyricsOvh(Track track) async {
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
    final text = lyrics.replaceAll('\r\n', '\n').trim();
    return text.isEmpty ? null : text;
  }

  // ── shared ───────────────────────────────────────────────────────────────

  /// 200 => decoded JSON; any other status => null (an ANSWER: "no match").
  /// Transport failures throw and are handled by the chain.
  Future<Object?> _getJson(Uri uri) async {
    final res = await _client.get(uri, headers: _headers).timeout(timeout);
    if (res.statusCode != 200) return null;
    return jsonDecode(res.body);
  }
}
