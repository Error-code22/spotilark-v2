/// Remote lyrics fetch.
///
/// Two waves, best quality first:
///   1. **SyncLRC** — keyless word-by-word Enhanced LRC (30 req/min). A hit
///      here wins immediately and skips the slower text-only sources.
///   2. **LRCLIB** (synced or plain) → optional **Genius** → **Lyrics.ovh**.
///
/// Every source is best-effort: a timeout / non-200 / malformed body just
/// moves on. "Nothing answered" is [LyricsFetchStatus.failed]; "everyone
/// answered, nobody has it" is [LyricsFetchStatus.notFound] — the page words
/// those differently. An `instrumental` flag counts as no lyrics.
///
/// Unison is not wired yet: its licence requires a visible "Lyrics from Unison
/// · submitted by …" credit, and there is no link/launcher package available
/// offline. The TTML adapter and parser are ready for it.
library;

import 'package:http/http.dart' as http;

import '../../core/db/app_database.dart';
import 'lrc_parser.dart';
import 'lyrics_sources.dart';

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

  /// Source name for the confirmation snackbar ("SyncLRC").
  final String? source;

  /// The source text EXACTLY as received — the controller stores it in the
  /// local `lyrics` table, so repeated opens never hit the network again.
  final String? lrcText;

  bool get isWordByWord => document?.isWordByWord ?? false;
}

/// Track metadata in, [LyricsFetchResult] out. No caching, no DB, no UI — the
/// controller (lyrics_providers.dart) owns all of that.
class LyricsFetcher {
  /// [client] is positional on purpose: tests inject a MockClient.
  LyricsFetcher(
    http.Client client, {
    this.geniusToken = const String.fromEnvironment('GENIUS_ACCESS_TOKEN'),
    this.timeout = const Duration(seconds: 8),
  }) : _rich = [SyncLrcSource(client, timeout: const Duration(seconds: 4))],
       _fallback = [
         LrclibSource(client, timeout: timeout),
         if (geniusToken.isNotEmpty)
           GeniusSource(client, geniusToken, timeout: timeout),
         LyricsOvhSource(client, timeout: timeout),
       ];

  /// Empty => the Genius step is skipped entirely.
  final String geniusToken;

  final Duration timeout;

  /// Word-level sources, raced together. Kept separate so a future Unison
  /// adapter can join without touching the plain fallback order.
  final List<LyricsSource> _rich;

  /// Line/plain sources, tried in order only when the rich wave misses.
  final List<LyricsSource> _fallback;

  Future<LyricsFetchResult> fetch(Track track) async {
    if (track.title.trim().isEmpty) {
      return const LyricsFetchResult.notFound();
    }

    var answered = false;

    Future<LyricsCandidate?> run(LyricsSource source) async {
      try {
        final candidate = await source.fetch(track);
        answered = true;
        return candidate;
      } catch (_) {
        return null; // Transport error / timeout — the next source may work.
      }
    }

    final rich = await Future.wait(_rich.map(run));
    final bestRich = _best(rich.whereType<LyricsCandidate>());
    if (bestRich != null) {
      final doc = LrcParser.parse(bestRich.text);
      if (!doc.isEmpty) {
        return LyricsFetchResult.found(doc, bestRich.source, bestRich.text);
      }
    }

    for (final source in _fallback) {
      final candidate = await run(source);
      if (candidate == null) continue;
      final doc = LrcParser.parse(candidate.text);
      if (doc.isEmpty) continue;
      return LyricsFetchResult.found(doc, candidate.source, candidate.text);
    }

    return answered
        ? const LyricsFetchResult.notFound()
        : const LyricsFetchResult.failed();
  }

  static LyricsCandidate? _best(Iterable<LyricsCandidate> candidates) {
    LyricsCandidate? best;
    for (final candidate in candidates) {
      if (candidate.isEmpty) continue;
      if (best == null || _score(candidate) > _score(best)) {
        best = candidate;
      }
    }
    return best;
  }

  static int _score(LyricsCandidate candidate) => switch (candidate.sync) {
    LyricsSync.word => 3,
    LyricsSync.line => 2,
    LyricsSync.plain => 1,
  };
}
