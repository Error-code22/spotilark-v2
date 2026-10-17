# M5 — Lyrics overlay (LRC)

Milestone contract for the lyrics layer. Sources: Screen-Spec §5 (player face:
`lyrics_tab_container`, `view_lyrics`, `tv_lyrics_content`, `tv_stop_lyrics_content`),
§5.1 (`audio_lyrics_state`, `show_lyrics` = 400 ms `cubic-bezier(.2,0,.4,1)`),
§6.1 (`MotionLyricsFragment` layout + wiring).

## v1 scope

Offline-first per PLAN: lyrics come from files already on the device.
Remote fetch (Groq/Genius pipeline, M5b candidate) is explicitly deferred.

**Sources, in priority order**
1. Fetched-lyrics cache: `<appDocuments>/lyrics/<trackId>.lrc` (reserved for M5b).
2. Sidecar: `<same folder>/<audio basename>.lrc` — resolved on demand at
   lyrics-request time (no scan coupling, no schema change; a file added later
   is picked up on next open).

**Parsing** — pure Dart `LrcParser`:
- Timestamps `[mm:ss]`, `[mm:ss.x]` (deci), `[mm:ss.xx]` (centi), `[mm:ss.xxx]`
  (milli); multiple timestamps per line expand to one line each.
- Metadata tags (`[ti:…]`, `[ar:…]`, `[length:…]`, …) are skipped; `[offset:±ms]`
  applies to every line (`timeMs + offset` → positive = lyrics shift later).
- No timestamps anywhere → plain-lyrics fallback (static list, no sync/seek),
  Lark's `view_txt_lyrics` / `view_txt_lyrics_hide` pair.
- Lines sorted by time; active line = last with `timeMs <= position` (binary
  search, `-1` before the first).

## UI mapping

**Player face** (§5 player fragment):
- `tv_lyrics_content` → `_InlineLyricLine`: single current lyric under the
  artist line on the expanded cover page, crossfades 200 ms on line change,
  visible only when lyrics exist (paused state keeps it — Lark's
  `tv_stop_lyrics_content`). Decorative: sits in the IgnorePointer morph layer.
- `lyrics_tab_container` (`iv_lyrics` + `tv_lyrics_tab`) → a centred "Lyrics"
  pill at the bottom of the expanded player. Tap slides the page up; drags
  still fall through to the collapse surface.

**Lyrics page** (`MotionLyricsFragment`, slides over the lower player):
- Second slide controller `_lyrics` in the shell, identical motion to the
  queue (`show_lyrics` = same 400 ms `Cubic(0.2, 0, 0.4, 1)`). Panels are
  mutually exclusive; back chain = lyrics → queue → collapse.
- Height 0.50 screen (queue is 0.40 — lyrics get more room; cover+title stay
  visible on the reference device: panel top lands at the cover's bottom edge).
- Header: drag handle, "Lyrics" title, auto-scroll toggle
  (`iv_scroll` / `ic_scroll_off_icon` → `vertical_align_center` / `sync_disabled`).
- Body: synced list — active line accent + w600/20sp, others dimmed;
  tap line = seek to its timestamp; auto-follow centres the active line
  (`Scrollable.ensureVisible`, 300 ms ease-out, alignment 0.5) whenever the
  active index changes; a manual drag suspends follow until re-enabled.
- Bottom: slim transport (`progress_top` + `action_play_top`) — play/pause
  + `PlayerSeekBar`, because the panel covers the main transport.
- Empty state: icon + "No lyrics found" + sidecar hint.

## Deferred (documented deviations from §6.1)

- `iv_info` / `iv_delete` / media-info edit (§9.4), lyrics search (§9.3),
  lyrics editor (§9.2) — no lyric storage/edits exist yet.
- The inline scrolling lyrics block over the cover (`view_lyrics`
  `LpLyricsPlayerView`) — only the single-line variant ships.
- Embedded (ID3 USLT/SYLT) lyrics — needs a tag reader; candidate for M8.
- Remote fetch — M5b decision at hand-off (needs user's API keys).

## Test plan

- `lrc_parser_test.dart` — timestamp variants, multi-timestamp, offset,
  metadata skip, sort, plain fallback, active-index edges.
- `lyrics_page_test.dart` — render + highlight from a fake ticker, tap-to-seek,
  empty state, auto-follow suspension on drag, manual toggle.
- `player_shell_test.dart` — pill opens the page; back closes lyrics → queue
  → collapse (three-press chain).
