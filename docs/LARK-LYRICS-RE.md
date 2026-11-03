# Lark Player lyrics: reverse-engineering notes

**Targets:** `Lark Player v2026.10.5 (ViP).apk` (`com.dywx.larkplayer`), the
reference APK in `C:\src\LarkPlayer-Rebuild`, plus a re-check of
`Lark Player v2027.1.8` (versionCode `2027010809`, analysis root
`C:\Users\Droner-Inventer\reverse\lark-player-2027.1.8`). The 2027.1.8
structure is summarised in §2b.

**Short answer (re-checked on v2027.1.8):** the APK still has **no automatic
lyrics API** for arbitrary songs. It shows lyrics that are already local
(embedded metadata, a matching `.lrc`, or a saved `lyrics_info` row), and it
has a **manual** “Search lyrics” flow that opens Google in an in-app WebView,
scrapes text out of the results page with a remote-config JavaScript snippet,
and saves the selected text. The instant-before-playback effect comes from
local resolution and small memory/disk caches, not from a hidden
streaming/lyrics backend.

## 1. The four lyric sources

`com.dywx.larkplayer.data.Lyrics` defines the source constants:

| Source | Meaning |
|---|---|
| `meta` / `meta_lyrics` | Lyrics read from the audio file’s embedded tags (`SYLT`/`USLT`). |
| `local_match` | A sibling `.lrc` file whose name matches the song. |
| `customize`, `open_lyrics_file` | Text the user pasted/imported/edited. |
| `google_search` | Text the user selected from the manual Google-search WebView. |

`com.dywx.larkplayer.feature.lyrics.logic.e` (decompiled file utils) resolves
them in this order:

1. `e.h(media)` → use `media.D()` if its `lyricUrl` is still readable, or if it
   is the special `"meta_lyrics"` URI.
2. `e.j(media)` / `e.g(media)` → read embedded metadata from the audio file.
3. `e.f(media)` → look for `<song-name>.lrc` and other `.lrc` files in the same
   folder. The result becomes a `local_match` `Lyrics` object.
4. If nothing matches, return `null`; the lyrics page shows the empty state.

The local `lyrics_info` database column (see `MediaWrapper.D()`) is the
persistent cache for a previously saved/selected result.

## 2. Playback path (why it can look preloaded)

`com.dywx.v4.gui.viewmodels.m` is `PlayerMediaInfoViewModel`. On a media change
its `o(media)` method calls:

```text
MediaInfoProvider.b(media, onlyFromDB = false, callback)
  -> MediaInfoProvider$getLocalLyricsInfo$1
    -> MediaInfoProvider.a(...)       // cache, then local resolution
```

`MediaInfoProvider` (`com.dywx.larkplayer.feature.lyrics.logic.g`) keeps an
`LruCache` in `yp1`. `LyricsFragment.x0()` reads `MediaInfoProvider.c(media)`
and renders a hit immediately. So a song with embedded lyrics, a sibling
`.lrc`, or a saved database row has its lyrics available before the first
frame of playback.

`LyricsSearchConfig` (`LyricsSearchConfig.java`) has a `lyricsPreloadType` and
`isEnableLyricsPreload()`, but the only use in the player is to choose which
media the lyrics page should display (`LyricsFragment.o0()`/`x0()`). It is not a
network prefetch and it does not fetch lyrics for songs without a local source.

## 2b. What v2027.1.8 changed (and what did not)

A second static pass (JADX 1.5.6, no runtime) found the lyrics subsystem
reorganised but still without a catalogue lyrics provider. The equivalents are:

| 2026.10.5 | 2027.1.8 |
|---|---|
| `feature.lyrics.logic.e` (file utils) | `o.n15` (`h`/`i`/`k`, same local order) |
| `feature.lyrics.logic.g` (`MediaInfoProvider`) | `feature.lyrics.logic.b` singleton + `MediaInfoProvider$getLocalLyricsInfo$1` |
| `v4.gui.viewmodels.m` (`PlayerMediaInfoViewModel`) | `v4.gui.viewmodels.f` (`LyricsViewModel`) |
| `yp1` LRU | `o.gy6(10)` → `LruCache(10)` |
| — | `o.gy6` disk cache: `cacheDir/lark_lyrics`, MD5 keys, 1 MB (`bi6(12, false)`) |

Genuinely new in 2027.1.8:

- **Disk cache.** `gy6.h` checks the 10-entry memory LRU, then the disk cache,
  before parsing a `lyrics_info` URL; parsed results are written back to both.
- **HTTP lyric URL fetch.** `o.m1` (the resolver's `Function1`) can download a
  persisted `lyrics_info.lyricUrl` over `HttpURLConnection` when it is not in
  the disk cache. This is the only HTTP lyric-content path in the APK. It is
  fed by `mediaWrapper.D()` (the local `lyrics_info` JSON) in
  `LyricsViewModel.s`; it does not search a catalogue. Where a remote URL would
  originate (cloud-drive sidecar, imported row, old data) is not established
  statically — it is not evidence of a lyrics API.
- **Removed-lyrics set.** `o.j25` is a `HashSet` of media keys persisted under
  prefs `key_remove_lyrics_medias`; `j25.b(media)` means *lyrics were removed*
  (or suppressed) for that track. `PlayerFragment.i0` uses it as a fast path to
  set `null` lyrics (`viewModel.t(media, null)`), and `n15.h` returns `null`
  for those tracks. It is **not** a “known lyrics” cache.
- **More remote-config keys.** `LyricsSearchConfig` now exposes
  `switch_lyrics_rule`, `switch_intercept_lyrics_search`,
  `lyrics_match_similar_status`, `disable_lyrics_rules`,
  `lyrics_match_title_minimum_length`, `lyrics_match_time_out`,
  `save_text_type`, `lyrics_preload_type`, `lyrics_preprocessing_type`,
  `lyrics_one_to_one_max_count` and
  `lyrics_intercept_lyrics_search_ignore_match_rule`. In this APK
  `lyrics_preload_type` is read only by `LyricsFragment` (which media's lyrics
  the page shows), so it is still not a network prefetch. The other keys have
  no read site in the lyrics package; their runtime effect is unknown.
- **UI internals.** `AbsLyricsView` / `LpLyricsPlayerView` / `LpLyricsDetailView`
  own the line list, highlight and scroll; the selection animation is 520 ms.
  `LyricsTextView` and the refresh interface keep the same role.

What did **not** change:

- `MediaInfo` still has no lyric text, lyric URL or lyric-table id;
  `JsonApiService` still exposes `batch-info`, `batch-info-all`, `ops/dialog`
  and `track-backgrounds`, none of which carries lyric content. The generic
  `ApiService._url_place_holder` endpoint is not lyrics-specific.
- The only online *discovery* flow is still the manual “Search lyrics” button:
  `LyricsFragment` builds `https://www.google.com/search?q=...`, opens
  `LyricsWebViewFragment`, and after page load evaluates the server-delivered
  `google_lyrics_match` snippet (`o.u25`). The user must confirm/save.
- `LyricsSearchConfig.lyrics_preload_type` is still not a prefetch; no code
  fetches lyrics for a track until its lyrics page/player surface asks.
- `OnlineSearchConfig` (`online_search_config`, `search_engine` google/youtube)
  is used by the local search screen (`LocalSearchFragment`), not by the lyrics
  page; lyrics search remains hard-coded to Google.

**Correction to the 2027.1.8 companion report:** `LARK_PLAYER_LYRICS.md`
describes `j25` as a “persisted/known-set fast path” for instant lyrics and
concludes that “for catalog/online songs, the lyrics path goes through Lark's
backend”. Neither is supported by the decompiled code: `j25` is the
removed-lyrics set (fast path to *no* lyrics), and no `Lyrics` object is
constructed from a server response; `Lyrics` is only built from local/temp/
`meta_lyrics` URLs. The report itself marks the backend strategy as inferred,
and its evidence (`_url_place_holder`, batch-info fields) does not show lyric
content. Treat “catalog lyrics ride the backend” as unproven until a runtime
capture shows a lyric request/response.

## 3. The only online path is manual Google search

`LyricsFragment` wires the empty-state “Search lyrics” button to `w0(label)`.
Decompiled `w0`:

```java
Uri uri = Uri.parse("https://www.google.com/search")
    .buildUpon()
    .appendQueryParameter("q", label + " " + searchTitle)
    .build();
// opens larkplayer://lyrics/search_lyrics with this URL
```

`searchTitle` is the title, plus the artist when the title is short. The route
opens `LyricsWebViewFragment` (`search_lyrics_with_google`). On each page
finished, `com.dywx.v4.gui.fragment.bottomsheet.c` calls:

```java
webView.evaluateJavascript(
    "javascript:" + config.getString("google_lyrics_match") + "(false)",
    callback);
```

`google_lyrics_match` is a **server-delivered JavaScript snippet**. It reads the
Google result page and returns the visible lyrics text. The fragment also
watches the clipboard, so copied lyrics can be imported with `LyricsViewModel.o`.
Nothing runs this flow automatically; it starts from the button (or the add
lyrics sheet), and the user must confirm/save with the sheet’s Use button.

`o.nv3.b(uri)` only opens a `ContentResolver` stream (`openInputStream`), so even
the saved result is a local file/URI read, not an HTTP lyrics API.

## 4. How Spotilark compares

Spotilark already has the better version of this pipeline; it should not copy
Lark’s WebView scraper:

- `lyricsForTrackProvider` checks the local SQLite `lyrics` row first. Schema
  v8 stores app-managed lyrics there (online hits, user edits, and pre-v8
  `<trackId>.lrc` files imported once). A song's sidecar
  `<audio basename>.lrc` remains the next fallback and is read from disk.
- When all miss, `LyricsPage._maybeAutoFetch` runs once for the track (and only
  when Settings → Lyrics → “Search lyrics online” is on).
- `LyricsFetcher` tries LRCLIB exact, LRCLIB search, optional Genius (only when
  `GENIUS_ACCESS_TOKEN` is supplied), then Lyrics.ovh.
- `LyricsFetchController` upserts a hit into the `lyrics` table, so the next
  open is local and appears immediately with the page. This is the same
  “already there” effect Lark gets from its cache, but with deterministic
  sources instead of Google page markup and a server-delivered JS snippet.
  Sidecar files are never copied into SQLite, so editing one still takes effect
  on the next open.

Supabase is **not** part of the v1 lyrics path: there is no lyrics database to
query, and the app stores only licensed/user-supplied lyrics locally. If cloud
sync is added later, the `lyrics` table is the data to sync through a private,
RLS-protected store with canonical track identifiers — never by scraping
Lark's APK or reusing its credentials.

The one behavioural difference: Spotilark fetches when the lyrics page first
opens, not when the track starts. Cached lyrics are instant; an uncached song
shows the page’s “Searching online…” state once. Prefetching the current/next
queue item on playback would close that gap, but it adds network work to every
track change and is not part of the current v1 scope.

## 5. Server surface: there is no lyrics database to query

The app’s Retrofit metadata surface (`JsonApiService`) is for song metadata,
AB tests, plans and dialogs, not lyrics. The relevant endpoint,
`/ms-ops-app-server/v3/songs/batch-info[-all]`, returns `MatchResponse` →
`MediaInfo`. `MediaInfo` contains `songId`, `songName`, `album`, `artists`,
`backgrounds`, `copyrightSign` and `externalTmeSingpalId`; it has **no lyric
text, lyric URL or lyric-table id**.

The hosts seen in the APK are:

- `https://api.larkplayerapp.com` — app/metadata API
- `https://api.themsic.com` — alternate main host
- `https://a-api.larkplayerapp.com` — xlog upload (logs, not lyrics)
- `https://push.larkplayerapp.com` — push

`lyrics_info` is a column on the **local** media database (`MediaWrapper.D()`),
not a server table. So there is no Lark lyrics database to “ping” for arbitrary
songs. Even if a private endpoint existed, reusing a modded APK’s credentials or
API surface would be unauthorized and brittle. This static analysis does not
prove that a modified runtime cannot have added another provider; a network
capture is required for that claim.

## 6. Open verification

The code proves this APK’s paths. If the installed build really shows lyrics for
every song without any local/cache source, the next step is a runtime network
capture (or a logcat trace of `LyricsViewModel`/WebView URLs) to find the
modified provider. The static APK alone does not contain one.
