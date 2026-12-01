# ZYX — Lyrics and Spotify import: research notes for Spotilark

Research/design note only. No implementation is approved. ZYX is MIT-licensed; ideas/code borrowed from it must carry MIT attribution. Nothing here should be read as a commitment to ship.

Re-read before discussion: `docs/M5-lyrics-design.md` (Spotilark's current lyrics contract) and `lib/features/streaming/spotify_playlist.dart` (Spotilark's current Spotify importer).

---

## PART A — ZYX lyrics: how it works

ZYX is an Expo/React Native app at tag v1.2.0. Its clone lives in `research/players/zyx/repo` (git-ignored); file cites below are relative to that folder.

### 1. Source order and endpoints

`src/music/lyrics.ts`, `fetchLyrics` (lines 66-134). Order, first synced win:

1. **YouTube Music** — `src/music/lazy.ts`, `getYTLyrics(t.id)` (lazy-loaded, line 76). Returns synced lines or plain. Source tag set to `y.source`.
2. **SimpMusic** — `https://api-lyrics.simpmusic.org/v1/<videoId>` (line 85). Keyed by YouTube videoId so timestamps match the video being played. JSON shape `{ data: [{ syncedLyrics, plainLyric }] }` (lines 86-93).
3. **LRCLIB** — `https://lrclib.net/api/get?track_name=...&artist_name=...&duration=...` (line 100), then `/search` (line 105). Duration tolerance `MAX_DURATION_DIFF = 3` seconds (line 14); only accepts tracks within 3s of the real player duration. Up to 8 nearest candidates checked for synced; then up to 8 for plain (lines 111-121).
4. **Zing MP3** — `src/music/zing.ts`, `zingLyrics(title, artist, len)` (line 126). Duration tolerance 4s (comment line 124). Only consulted when no synced lyrics found above.
5. **Plain fallback** — last-resort non-synced text from any source that had it (line 133).

`getJson` (lines 43-54): 8000ms abort timeout per request; returns null on non-OK or throw.

**Caching/expiry:** in-memory `Map<string, Lyrics | null>` keyed by track id (line 12), session-only, no expiry, no disk persistence. Inflight deduplication via `Map<string, Promise>` (line 13) so re-opening the player while a fetch is in flight reuses the same request (comment lines 160-161). `useLyrics` (lines 137-185) returns cached lyrics immediately on first render; waits up to 4s for the player to report duration before fetching (line 159).

### 2. LRC parsing

`parseLrc` (lines 19-30). Regex `^\s*((?:\[\d+:\d+(?:\.\d+)?\])+)\s*(.*)$`. Accepts `[m:s]`, `[m:s.x]`, `[m:s.xx]`, `[m:s.xxx]`. Multiple timestamps per line expand to one line each (line 25). Lines sorted by time (line 29). No offset tag handling visible in this file (Spotilark handles `[offset:±ms]`; ZYX does not appear to).

`fromItem` (lines 32-41): `syncedLyrics` preferred; if present and non-empty → synced. Else `plainLyrics` → plain lines with `t: null`. Empty/invalid → null.

Blank/instrumental handling is in the view layer, not the parser: empty LRC lines become `music: true` rows (LyricsView.tsx lines 141-145); long gaps between lines auto-insert a "music only" row (lines 148-152). Duplicate timestamps are not deduped; later sort is stable enough.

### 3. Rendering

`src/components/LyricsView.tsx`.

- **Line model** (`Row`, line 129): `{ t: number | null, text: string, music?: boolean }`. Built by `buildRows` (lines 134-155) from synced lines; plain lyrics map to `t: null` rows.
- **Active-line detection** (`currentIndex`, lines 157-164): last row with `t <= time + LEAD`, `LEAD = 0.2` s (line 18) so the new line shows a little early. `-1` before the first line.
- **Dual-layer glow:** each line is two `Animated.Text` layers stacked (lines 60-93): a dim base layer and a bright top layer that only exists for the active/near line. Opacity animated 0→1 over 300ms with `Easing.out(Easing.quad)` (line 70). No font/style changes on line switch — only opacity — to avoid re-layout.
- **Karaoke/highlighter/bounce modes:** `PopMarker` (lines 98-126) — a spring-animated outlined highlighter box behind the active line, sized to the line's measured width/height. `MusicNotes` (lines 167-199) — three blinking ♪ glyphs for instrumental rows, 1500ms loop.
- **Scrolling:** `ScrollView` with measured per-line `y`/`height` arrays (lines 245-247). `scrollToLine` centres the active line (line 309). Auto-follow on active-index change; manual drag suspends follow, resumes 1500ms after last touch (`BACK_MS`, line 21).
- **Landscape/vinyl:** `ScaleCtx` (line 202) — text-size multiplier; landscape bento tile passes `scale < 1`. `focus` prop (line 230) pins the active line at a custom height instead of centre. Top/bottom fade mask via `MaskedView` + `LinearGradient` (lines 395-411) so lines fade out rather than cut off.
- **Source attribution:** small footer line showing `lyrics.source` (lines 507-511).

### 4. Performance tricks worth copying

- **Clock source:** `playClock` in `src/player/PlayerProvider.tsx` (line 127): `{ t, at, playing }` updated from the native player's `playlistStatusUpdate` event (line 696). Lyrics view interpolates `playClock.t + (Date.now() - playClock.at) / 1000 * getLiveRate()` (LyricsView.tsx lines 278-284) instead of polling the player 12×/s — avoids blocking the JS track during long loads.
- **Avoid blur:** glow uses `textShadowRadius`, not real blur (LyricsView.tsx comment line 24); dim layer has no shadow at all (line 37 comment).
- **Per-line widgets avoided:** only near/active lines get the bright top layer (line 47 comment); far lines are just dim text.
- **Tick rate:** `TICK_MS = 80` (line 17) for the active-line loop; paused/background app stops ticking (`AppState` check line 295).
- **Deferred placement:** view hides until the first scroll-to-line completes (lines 260-262), avoiding a visible jump.

### 5. Spotilark already has vs gaps; borrowable pieces (ranked by effort)

Spotilark already has (from `docs/M5-lyrics-design.md`): sidecar `.lrc` files, `LrcParser` with `[m:s.xxx]`, multi-timestamp, offset tag, metadata-skip, sort, plain fallback, binary-search active line, single-line inline lyric, scrolling lyrics page with auto-follow and tap-to-seek, empty state. Gaps vs ZYX: remote fetch, dual-layer glow, highlighter/music-notes, browse-then-resume, per-line measured centring, source attribution, session cache.

Ranked borrowable pieces (low → high effort):

1. **Source-attribution footer** — one small text line showing where lyrics came from. Trivial. (ZYX lines 507-511)
2. **Dual-layer glow / opacity-only line switch** — bright top layer + dim base, animated by opacity only, no style changes. Low. (ZYX LyricsView.tsx lines 60-93, 44-48)
3. **Interpolated play-clock instead of polling** — read position from a JS-side clock updated by the audio player, interpolated between ticks. Medium. (ZYX PlayerProvider.tsx line 127; LyricsView.tsx lines 278-284)
4. **Browse-then-resume scrolling** — manual drag suspends auto-follow; returns to active line 1.5s after last touch. Medium. (ZYX lines 315-345, `BACK_MS = 1500`)
5. **Highlighter + music-notes (PopMarker / MusicNotes)** — spring-animated outline box behind active line; ♪ bounce for instrumental rows. Medium-high, needs Reanimated. (ZYX lines 98-199)

---

## PART B — ZYX Spotify playlist import

### 1. Exact flow

`src/music/spotifyImport.ts`, `src/screens/ImportScreen.tsx`.

- **URL/id parsing** (`parseRef`, lines 18-21): accepts `open.spotify.com/playlist/ID`, `open.spotify.com/intl-XX/playlist/ID`, `spotify:playlist:ID`; id length 10-40 alphanum. Short links (`spotify.link/…`, `spotify.app.link/…`) are followed via a `fetch` with a mobile UA and the final URL/HTML is re-parsed (`resolveLink`, lines 24-38).
- **Embed page fetch** (`fetchEmbed`, lines 79-92): `GET https://open.spotify.com/embed/<kind>/<id>` with `User-Agent` = iPhone Safari and `Accept-Language: en`. HTML parsed for `<script id="__NEXT_DATA__">` JSON (line 86).
- **Track data source:** the embed page's `__NEXT_DATA__` JSON is walked generically (`walk`, lines 41-49) to find an object with `trackList` and a `name`/`title`, plus an `accessToken` (lines 57-60). Tracks come from `trackList[].title` and `trackList[].subtitle` (artists, split on `,`, `&`, `feat.`) (lines 64-69). Cover art URL matched against `scdn|spotifycdn|mosaic` hosts (line 72).
- **Pagination** (`fetchRest`, lines 95-115): if the embed page is truncated (playlists ~100, albums ~50) and a token was found, calls `https://api.spotify.com/v1/<kind>s/<id>/tracks?offset=...&limit=...` with `Authorization: Bearer <token>`, up to 100 pages. Stops quietly on non-OK (line 102).
- **Error handling / partial imports:** non-OK embed → null and error screen (ImportScreen lines 54-58). No tracks → `import.empty` error (line 59). Paging failures are logged and ignored; import keeps what it got (lines 129-131). `ImportScreen` shows `import.partial` when `total > tracks.length` (line 137) and lists missing tracks (lines 139-145).
- **No auth:** entirely anonymous; no client ID/secret, no user token.

### 2. Matching

`matchTrack` (lines 180-203): query = title (with parentheticals stripped) + first artist; searches ZYX's own catalogue via `ytmusic().searchSongs`; one retry on failure. Scores up to 8 results (lines 164-176):

- Title: exact = 1, else word-overlap ratio.
- Artist: any Spotify artist contained in catalogue artist string = 1, else 0.5 (0 if no Spotify artists).
- Duration: ≤3s = 1, ≤10s = 0.7, ≤30s = 0.3, else 0 (0.5 if unknown).
- Version mismatch penalty -0.25 when Spotify title has a version word (remix/live/…) the candidate doesn't.
- Weights: title 0.5, artist 0.3, length 0.2. `MATCH_MIN = 0.55` (line 178); below that → miss.

`matchAll` (lines 206-237): 3 concurrent workers, `requestAnimationFrame` + `setTimeout(0)` frame between searches, progress callback throttled to ~4/s, `cancelled()` aborts. Results keep Spotify order; duplicates by id dropped (ImportScreen lines 68-74).

### 3. Legal / ToS

Spotilark must not ship embed scraping as-is. Facts vs risk:

**Fact:** ZYX fetches `open.spotify.com/embed/…` and reads `__NEXT_DATA__`, then calls Spotify's public Web API track endpoints with an anonymous token scraped from the same page (`src/music/spotifyImport.ts` lines 80-115).

**Risk (not verified against a current contract):** scraping the embed page and using its anonymous token to call `api.spotify.com` is likely outside Spotify's permitted use. Spotify Developer Terms restrict API use to authenticated, registered applications and prohibit circumventing rate limits or accessing data in ways not provided for by the API. Embed pages are intended for playback widgets, not programmatic catalogue extraction. The exact clause numbers change over time and I have not read the current Developer Terms in this session, so I cite no section numbers here. Do not overstate: this is an assessment of risk, not a confirmed violation.

**Spotilark position:** no accounts, no telemetry, no API keys is a core design point. An anonymous embed scraper contradicts that and adds ongoing maintenance risk (Spotify reshuffles embed HTML; note line 40 comment "Spotify reshuffles it often").

### 4. Spotilark current importer

`lib/features/streaming/spotify_playlist.dart`: desktop-only, uses `yt-dlp -J --flat-playlist` on the Spotify URL, parses `entries[].title/artist/duration` from JSON (lines 104-203), then searches YouTube sequentially for `{artist} - {title}` (lines 212-251). No auth, no client ID. Android lacks a Spotify extractor in NewPipe/yt-dlp mobile builds, so import is desktop-only there (doc comment lines 10-11). One unmatched track does not stop the import (line 244-247). No pagination, no partial-import reporting, no missing-track list.

### 5. Options for Spotilark

| Option | Android | Windows | Auth needed | ToS/legal risk | Effort | Maintenance risk | UX |
|---|---|---|---|---|---|---|---|
| (a) Keep yt-dlp desktop-only | No | Yes | None | Low (yt-dlp extracts public metadata) | None (ships) | Low | Desktop-only gap |
| (b) Official Spotify Web API (OAuth/PKCE) | Yes | Yes | Yes (user login, app registration, playlist-read scopes) | Low (official) | High | Medium (token refresh, app review) | Requires account |
| (c) User-exported CSV/JSON (Exportify etc.) | Yes | Yes | No | Lowest (user supplies data) | Medium | Low | Extra step for user |
| (d) oEmbed metadata only | Yes | Yes | No | Low-Medium | Low | Low | Playlist name/cover only, no track list |
| (e) Embed scraping (ZYX-style) | Yes | Yes | None | High (likely ToS violation) | Medium | High (HTML changes) | Good when it works |

### 6. Recommendation (for discussion)

Favour **(c) user-exported CSV/JSON** as the primary path, with **(a) kept for desktop**. A user-supplied Exportify/Spotilark-exported file works fully offline, on Android, needs no account, no tokens, no keys, and carries the lowest legal risk. Option (b) is the "official" alternative if the project later decides accounts are acceptable; it requires app registration and user login, which conflicts with Spotilark's no-accounts stance. Option (e) should not be shipped: legal risk and maintenance risk are both high, and it contradicts the local-first/no-accounts design.

### 7. Privacy

No tokens or credentials should ever be stored. No telemetry. No API keys or secrets in this doc or in any borrowed code. If option (c) is taken, the imported file is read once and converted into local `OnlinePlaylist`/`SpotifyTrack` data; nothing is uploaded.

---

## Open questions for discussion

1. Should Spotilark ever accept any form of Spotify auth (PKCE), given the no-accounts principle?
2. Is a user-supplied CSV/JSON import (option c) sufficient, or do we need one-click link paste despite legal risk?
3. For lyrics: which remote sources (SyncLRC/LRCLIB/Genius/Lyrics.ovh from Spotilark's existing chain) map to ZYX's YouTube Music → SimpMusic → LRCLIB order?
4. Should Spotilark persist a lyrics cache to disk (ZYX keeps it in-memory only)?
5. If option (c), what export formats do we accept, and who maintains the importer?
6. Does the dual-layer glow/highlighter work well on low-end Android, or should it be a toggle?