# Spotilark UI/UX Verification Checklist

**How to use:** Tick `- [ ]` → `- [x]` **only after testing on the target device** (Android APK / Windows exe). Do not assume behaviour from code or emulator — animations, gesture feel, and layout quirks must be verified on real hardware.

- **PC items are NOT verified yet** — all desktop rows start unchecked.
- **Animations must be checked on a real device** — the pill→full expand is still choppy and the swipe animation is being fixed; do not mark animation items done until they feel right in-hand.
- One line per check. Keep notes in PR/comments, not in this file.

---

## Global / Onboarding

- [ ] **Onboarding overlay — Mobile**: 3 cards (library, swipe-to-player, theme), swipe/page dots, "Skip" top-right, "Start listening" on last card, completes and never shows again.
- [ ] **Onboarding overlay — PC**: same 3 cards, keyboard navigation (Tab/Enter), responsive layout at ≥900dp, "Skip" works.
- [ ] **Back behaviour (root)**: on Music tab with no selection and player collapsed → exits app; on other tabs → returns to Music first; in selection mode → clears selection; with full player/panel open → closes panel first.
- [ ] **System back / predictive back**: Android predictive back defers to shell while any panel or full player is open; never kills activity mid-expand.
- [ ] **Orientation handling**: portrait ↔ landscape on all screens; player shell rebuilds correctly; video player locks to portrait first then rotates explicitly.

---

## Library — Tab Host (MainScreen)

- [x] **Music (Home) — Mobile**: list renders, header brand + sort/search/menu pills, 6 tabs (Video/Music/Playlists/Folder/Artists/Albums), row tap plays, long-press selection, overflow menu, pull-to-refresh, density respected.
- [ ] **Music (Home) — PC**: sidebar navigation (no chip strip), header action pills only (no brand), `Title` / `Duration` column labels above the list, hover states on rows, right-click/selection, keyboard navigation.
- [ ] **Tab strip**: scrollable chips, Video chip has icon, selected = accent fill + black text, unselected = surface + dimmed text, animation 150ms.
- [ ] **Header pills (sort/search/menu/connect)**: squircle shape, tooltips, menu items (Profile→Settings, Settings, Connect, History→Memories).
- [ ] **Selection mode**: replaces head with count + select-all + close, hides tab strip, checkboxes on rows, SelectionBar appears at bottom with bulk actions.
- [ ] **Pull-to-refresh**: all tabs refresh library on pull, spinner overlay while scanning.
- [ ] **Empty/loading/error states**: per-tab messages with action buttons (Rescan, Grant access, Choose folder).

---

## Library — Video Tab

- [ ] **Video tab — Mobile**: permission gate (grant button), loading spinner, empty state, grid of cards (2-col), folder button in header, tap → video player, pull-to-refresh, scanning overlay.
- [ ] **Video tab — PC**: same grid but responsive columns (3-4), hover on cards, right-click context, keyboard nav, sidebar integration.
- [ ] **Video grid cards**: thumbnail, duration badge, title (2 lines), uploader, tap plays, long-press → more sheet (not implemented yet? verify).
- [ ] **Video folders screen**: storage volume sections, folder cards with count + 2-video preview strip, long-press hide dialog, sort sheet, hidden folders entry in app bar.
- [ ] **Video folder detail**: same grid as tab, back returns to folders screen.
- [ ] **Hidden video folders**: list of hidden folders, unhide action with snackbar undo.

---

## Library — Music (Songs) Tab

- [ ] **Music tab — Mobile (list)**: A–Z alphabet rail when sort=A–Z, plain list otherwise, SongTile with cover/title/artist/duration/playing wave/overflow, tap plays from index (queue = full list), long-press starts selection, pull-to-refresh.
- [ ] **Music tab — PC**: desktop density, hover states, right-click selection, keyboard nav (arrows, Enter=play, Space=play/pause), sidebar tab highlight.
- [ ] **SongTile states**: playing (accent title + wave), paused (static), selected (checkbox), empty cover fallback, cover tint from dominant color.
- [ ] **Sort sheet (Music)**: options Newest / Most played / A–Z / Artist / Longest; cover shape picker (square/rounded/circle); density picker (Small/Medium/Large); all persist.
- [ ] **Alphabet rail**: fast scroll, correct section headers, no rail on non-A–Z sorts.

---

## Library — Playlists Tab

- [ ] **Playlists tab — Mobile**: smart chips row (Continue/Liked/Recent/Smart), user playlists as responsive card grid (2-4 cols), tap → detail, long-press → cover/rename/delete sheet, empty state with "New playlist" button, pull-to-refresh.
- [ ] **Playlists tab — PC**: same grid, hover on cards, right-click context, keyboard nav, desktop M3U import row at bottom.
- [ ] **Playlist detail**: cover art (editable), name, song list with reorder (drag handle), play/shuffle FAB, three-dot menu (rename/delete/add songs), back returns to tab.
- [ ] **Add songs screen**: searchable library list, multi-select, add button, back returns to detail.
- [ ] **Create playlist dialog**: title "New playlist", hint "Playlist name", Create disabled until non-empty, returns new playlist id.
- [ ] **Rename/Delete dialogs**: prefilled name, destructive delete with confirmation, snackbar on success.

---

## Library — Folder Tab

- [ ] **Folder tab — Mobile**: list of folders with cover/name/count, tap pushes folder tracks, long-press? (verify), empty state, pull-to-refresh.
- [ ] **Folder tab — PC**: hover, right-click, keyboard nav, sidebar integration.
- [ ] **Folder detail**: same SongTile list as Music tab but scoped to folder, back returns to folder list.

---

## Library — Artists / Albums Tabs

- [ ] **Artists tab — Mobile**: circular art + name + count, A–Z rail on A–Z sort, tap → artist tracks, empty state, pull-to-refresh.
- [ ] **Artists tab — PC**: hover, right-click, keyboard nav.
- [ ] **Albums tab — Mobile**: square art + name + count, A–Z rail on A–Z sort, tap → album tracks (track order), empty state, pull-to-refresh.
- [ ] **Albums tab — PC**: hover, right-click, keyboard nav.
- [ ] **GroupTiles**: cover shape respects density/coverShape setting, subtitle shows song count.

---

## Library — Smart Playlists

- [ ] **Smart Playlists list**: FAB to create, list with rule count, tap → detail, long-press → edit, swipe/delete? (verify).
- [ ] **Smart Playlist editor**: name field, rules list (field/op/value), add rule dialog (dropdowns), save/create, delete confirmation.
- [ ] **Smart Playlist detail**: matching tracks list, edit/delete in app bar, empty state when no matches.

---

## Library — Continue Listening / Favorites / Recent

- [ ] **Continue Listening**: resume points with progress rings, tap resumes from position, empty state.
- [ ] **Favorites (Liked songs)**: same SongTile list as Music tab filtered to favorites, empty state.
- [ ] **Recently Played**: SongTile list sorted by last played, empty state.

---

## Search

- [ ] **Search screen — Mobile**: autofocus field, local results instant, YouTube results debounced (450ms, min 2 chars), "In your library" + "On YouTube" sections, history when empty, clear button, mic (Identify), playlist import, YouTube link, pull-to-refresh? (no, list is static).
- [ ] **Search screen — PC**: same but wider field, hover on results, keyboard nav (arrows, Enter=play), right-click context on results.
- [ ] **Local results**: SongTile with play/long-press/overflow, tap plays from filtered list.
- [ ] **Online results**: OnlineTrackTile with thumbnail/title/uploader/duration/YT badge/downloaded badge, tap → play format dialog (audio/video), overflow → online action sheet (download, play on PC, etc.), busy spinner while resolving.
- [ ] **Search history**: list with timestamps, tap re-runs search, trailing X removes entry.
- [ ] **Identify inline**: recording/sending/done/error compact views in search results, "Find on YouTube" / "Play on PC" / "Listen again" buttons, X dismisses a finished/error result, typing a new query dismisses it, and a result from an earlier visit never reappears.
- [ ] **Playlist import dialog**: Spotify/YouTube URL, progress, success → pushes playlist detail.
- [ ] **YouTube link dialog**: URL or video ID, plays directly.

---

## Player — Mini Player (Pill)

- [ ] **Mini player empty — Mobile**: static pill, music note icon, "Tap to play", play button, tap plays the whole library from the last-played song.
- [ ] **Mini player empty - PC**: desktop row layout (left: cover+title+like, center: waveform+controls, right: volume+controls), "Tap to play" behaviour, pill stays visible when the sidebar is used (no expand without a track).
- [x] **Mini player playing — Mobile (layout only)**: cover (40dp) + title/artist + thin progress line (2dp) + play/pause + next, cover tint from dominant color.
- [ ] **Mini player playing — Mobile (gestures)**: swipe up expands, horizontal drag skips (left=next, right=prev) with the new in-pill slide animation and spring return.
- [ ] **Mini player playing — PC**: desktop row with waveform seekbar, prev/play/next, volume slider, cover art click expands, hover states on buttons.
- [ ] **Mini player gestures — Mobile**: vertical drag up (>8dp) expands, horizontal drag skip with rubber-band, tap expands, debounce 500ms prevents double-expand.
- [ ] **Track transition animation**: AnimatedSwitcher with slide direction based on skip direction (left→right for next, right→left for prev), 240ms.
- [ ] **Cover tint cross-fade**: 450ms AnimatedContainer when track changes.

---

## Player — Full Player (Portrait)

- [ ] **Full player — Mobile**: expand animation 600ms overshoot spring (Cubic 0.56,1.25,0.6,1), cover morphs from pill → large centered square (height-capped at 30% of the screen, max 320dp), title/artist morph positions, background gradient from cover color/wallpaper, waveform seekbar, full controls (prev/play-pause/next/±10s), bottom tab strip (EQ/Speed/Lyrics/Queue/Mode).
- [ ] **Portrait stack order**: heart sits at the end of the title's last line; waveform directly under the artist; transport (prev/play/next/±10s) under the waveform; lyrics preview fills the space below and taps through to the full lyrics page.
- [ ] **Cover sharpness**: YouTube and Spotify-import covers use `maxresdefault` where available, with the extractor still (hqdefault) as a one-shot fallback instead of dropping to the placeholder.
- [ ] **Full player gestures**: drag down collapses, tap cover? (no action per decompile), drag on cover/background collapses.
- [ ] **Compact header (when panel open)**: cover → top-left thumb (64dp), title/artist → right of thumb, thin seekbar (no labels), play/pause top-right (64dp), inline lyric fades out.
- [ ] **Wallpaper**: user photo with readability scrim, cross-fades on track change, fallback to cover-color gradient.
- [ ] **Play/pause cover scale**: 0.90↔1.00 spring (300ms) on play/pause toggle.
- [ ] **Speed cycle**: snackbar above minibar shows new speed, persists.
- [ ] **Mode cycle**: shuffle/repeat/repeat-one, snackbar with label, icon in bottom strip updates.

---

## Player — Full Player (Landscape)

- [ ] **Landscape player — Mobile**: two-column (art left, controls right), art fills height minus margins, title/artist/seekbar/controls stacked, bottom row: EQ/Speed/Lyrics/Queue/Mode as icon/text buttons, collapse button top-right.
- [ ] **Landscape player — PC**: same layout but mouse/keyboard friendly, hover states, window resize handles gracefully.
- [ ] **Rotation**: portrait↔landscape crossfades using same `t` animation, no layout jump, controls stay functional.

---

## Player — Panels (Queue / Lyrics / EQ)

- [ ] **Queue panel**: slides up 400ms (Cubic 0.2,0,0.4,1), grab handle (tap/drag down closes), header "Playing queue (N)" + Save as playlist / Clear queue, reorderable list (drag handles), playing row highlighted with wave, remove button per row, tap row seeks, bottom mode buttons (shuffle/repeat/repeat-one).
- [ ] **Lyrics page**: slides up same motion, header "Lyrics" + auto-scroll toggle (icon) + offset editor + edit button, synced lines highlight active (font 20→16, primary color), word-level karaoke for enhanced LRC, tap line seeks, manual drag suspends auto-follow, empty state with "Search online" when enabled, editor for manual LRC.
- [ ] **EQ panel**: slides up same motion, master toggle, preset chips (Custom + hardware presets), band sliders (frequency labels, dB values), bass boost / virtualizer / preamp sliders when supported, unsupported state message (desktop/no session).
- [ ] **Panel mutual exclusion**: opening one closes others, compact header morphs in sync with panel slide.
- [ ] **Back key handling**: lyrics → EQ → queue → collapse player → route pop → app exit.

---

## Player — Video Player (Fullscreen)

- [ ] **Video player — Mobile**: portrait-first, immersive sticky, gestures: left edge brightness, right edge volume, horizontal drag scrub, double-tap left/right ±10s (arc ripple), middle play/pause, tap toggles controls, controls auto-hide 4s.
- [ ] **Video player controls**: title, seekbar (waveform), play/pause/prev/next, speed cycle, rotate (portrait↔landscape), more sheet (aspect ratio: contain/cover/fill, quality, play as audio, PiP), lock (disables gestures, shows unlock).
- [ ] **Video player — PC**: same controls but mouse hover shows controls, keyboard shortcuts (space=play/pause, arrows=seek, f=fullscreen), volume/brightness via OS.
- [ ] **Online video**: resolves stream URL (NewPipe/yt-dlp), attaches external audio for DASH, auto-pause at ~5h30m before URL expiry, re-resolves on resume if stale.
- [ ] **Local video**: plays from file, counts play, prev/next walks Videos tab order.
- [ ] **Downloaded video**: plays offline file, no resolution needed.
- [ ] **Picture-in-Picture**: Android 8+ only, button in more sheet, snackbar if unavailable.
- [ ] **Error overlay**: honest message + retry button (re-resolves online, reopens local).

---

## Downloads

- [ ] **Downloads screen — Mobile**: summary tile (count/size), opt-in gate for YouTube audio downloads (one-time dialog), active jobs (progress bar, cancel), finished jobs (retry failed, clear finished), saved tracks list (TrackTile with offline badge, tap plays, delete with confirmation), empty state with instructions.
- [ ] **Downloads screen — PC**: same but audio+video downloads, video quality depends on ffmpeg, video downloads show in list, no opt-in gate.
- [ ] **Download opt-in dialog**: explains YouTube ToS, confirm enables downloads, persists.
- [ ] **Active job tile**: progress bar + percentage, cancel button, "Waiting in queue" state.
- [ ] **Finished job tile**: success/check, failed/error with retry, cancelled with retry, size shown.
- [ ] **Saved track tile**: plays audio (or video via video player), delete confirmation dialog ("will play from YouTube again").

---

## Memories / History

- [ ] **Memories screen**: "On this day" list, each row: cover placeholder + title/artist + "X years ago" + play count, empty state "Play some music...", tap row? (verify action).
- [ ] **Listening Stats screen** (Settings → Stats): totals, top tracks/artists/albums, time range filters? (verify).

---

## Playlists — Dialogs & Sheets

- [ ] **Create playlist dialog**: tested from Playlists tab (+) and Playlists tab empty state.
- [ ] **Rename playlist dialog**: tested from playlist detail app bar and long-press sheet.
- [ ] **Delete playlist dialog**: destructive styling, confirmation, snackbar on success.
- [ ] **Sort sheet**: per-tab options (see Sort Sheet section), density + cover shape at bottom, closes on select.
- [ ] **Video folder sort sheet**: 4 options (Newest/Most played/A–Z/Longest), no density/shape.
- [ ] **Track action sheet**: Play now / Play on PC (Android+Connect) / Play next / Add to queue / Like toggle / Add to playlist / Remove from playlist (when in playlist) / Media info / Set as ringtone (Android audio only) / Go to album/artist/folder / Remove from library (hide) — all actions work, snackbar feedback.
- [ ] **Online track action sheet**: Download / Play on PC / etc.
- [ ] **Playlist row long-press sheet**: Cover / Rename / Delete.
- [ ] **Video folder long-press**: Hide dialog with undo snackbar.
- [ ] **Hidden files screen**: vault PIN lock (4-digit), unlock dialog, list with "Show in library" per row, "Show all" in app bar, empty state.
- [ ] **Set/change/remove vault PIN dialog**: 4-digit, verify current when changing, remove option.

---

## Connect / Cast

- [ ] **Connect screen — Auto mode (Phone)**: "Control a PC" / "Host this phone" chips, intro text, account strip (sign in for relay), client panel (scan QR / enter host:port/code / saved pairing), QR scanner, pairing code entry, waiting for approval, connected state (now playing + remote library button + identify entry + disconnect/unpair).
- [ ] **Connect screen — Auto mode (PC)**: "Phone remote" title, host panel (enable toggle, status, relay card, QR + code, LAN addresses, remote library toggles, identify toggles, connected peers, paired devices with unpair), "Connect to a phone" shortcut to client panel.
- [ ] **Connect screen — Explicit Host/Client modes**: deep links / tests work, no mode switch shown.
- [ ] **Host panel**: enable/disable starts/stops server, port change dialog, pairing code refresh, QR regenerates, relay approval list (allow/deny), remote library toggles persist, identify toggles persist (desktop only).
- [ ] **Client panel**: QR scan (camera permission), manual host:port+code, saved pairing auto-fills, connecting spinner, waiting for approval, needs sign-in (relay), connected card with playback controls + seekbar + remote library button + identify entry.
- [ ] **Remote Library page**: browses host library (tabs?), tap plays on host, back returns to Connect.
- [ ] **Account strip**: sign in/up form (email/password), error/notice for email verification, sign out, persists across restarts.
- [ ] **LAN vs Relay**: LAN works without account, relay requires same account on both devices, QR token short-lived.

---

## Settings — Sub-pages (one line each)

- [ ] **Settings hub — Mobile**: grid of 9 sections (Appearance, Playback, Audio Effects, Audio Quality, Library, Downloads, Connect, Lyrics, About), tap navigates, back returns to hub.
- [ ] **Settings hub — PC**: same grid, responsive columns, hover on cards, keyboard nav.
- [ ] **Appearance (Theme)**: density segmented button (live preview cards for Songs/Artists), theme mode segmented (System/Light/Dark), accent swatches (horizontal scroll, checkmark on selected), font scale segmented, player wallpaper picker (choose/change/remove), all changes instant + persist.
- [ ] **Playback**: speed filter chips (7 presets), sleep timer tile (opens dialog with presets + custom + end-of-track), preload search results toggle, crossfade row (read-only "Unavailable").
- [ ] **Audio Effects (EQ)**: master toggle, preset chips, band sliders (frequency/dB), bass boost / virtualizer / preamp when supported, unsupported state message.
- [ ] **Audio Quality**: read-only info tiles (streaming format, video quality with/without ffmpeg, download format, storage location, Android vs Desktop engine details with yt-dlp/ffmpeg/QuickJS status).
- [ ] **Library**: minimum duration tile (opens filter sheet with 5 options + Rescan now), links to Hidden files / Removed songs / Duplicates / Listening stats, Rescan library button.
- [ ] **Lyrics**: online toggle (LRCLIB/SyncLRC/Genius/Lyrics.ovh priority), source list with sync type + details, notes on AI/Groq (disabled), local .lrc priority, cached lyrics persist.
- [ ] **Downloads (desktop)**: yt-dlp status, ffmpeg status, QuickJS status, download folder opener? (verify).
- [ ] **ytdlp (desktop)**: yt-dlp binary manager (download/update/remove), version display.
- [ ] **About**: version/build, licenses, GitHub link, copy diagnostics, send feedback (share sheet).
- [ ] **Hidden files**: vault PIN, list, show all, unlock flow.
- [ ] **Removed songs**: list of user-hidden tracks, restore action.
- [ ] **Duplicates**: grouped by title/artist/length, hide copies (no disk delete).
- [ ] **Listening Stats**: play counts, totals, top tracks.
- [ ] **Connect**: same as Connect screen but as settings sub-page.

---

## Desktop-Specific

- [ ] **Sidebar — Expanded**: Home / Videos / Playlists / Folders / Upload / Artists / Albums with labels, selected highlight, hover on unselected, resize handle (drag to collapse/expand), width persists.
- [ ] **Sidebar — Collapsed**: icons only, tooltip on hover, expand on hover/drag, min width 80dp, song list slides left with no dead gap, brand stays put (overlay).
- [ ] **Sidebar — Resizing**: smooth drag, content area flexes, min/max constraints respected, state saved.
- [ ] **Desktop list header**: `Title` and `Duration` labels align with the song rows; duration sits left of the row overflow button; hidden while multi-selecting.
- [ ] **Desktop mini player**: row layout (left cover+title+like, center waveform seekbar+controls, right volume+controls), hover on buttons, click cover expands, keyboard media keys work.
- [ ] **Desktop empty states**: Library tabs show "Choose folder" / "Grant access" buttons that open Settings, not just messages.
- [ ] **Settings grid**: responsive (2-3 cols), hover lift, keyboard focus ring.
- [ ] **Video grid**: 3-4 columns, hover overlay (play icon?), right-click context.
- [ ] **Playlist grid**: 3-4 columns, hover, right-click.
- [ ] **Window controls**: minimize/maximize/close work, remember size/position.
- [ ] **Multi-window?**: verify single instance lock (second launch focuses existing).

---

## Animations & Motion (verify on REAL device)

- [ ] **Pill → Full player expand**: 600ms overshoot spring, cover morph smooth, title/artist lerp without jumps, background gradient fades in, no jank on mid-range phones.
- [ ] **Full player → Pill collapse**: 600ms ease-in-out, no undershoot, cover returns to pill position cleanly.
- [ ] **Panel slide (queue/lyrics/EQ)**: 400ms Cubic(0.2,0,0.4,1), grab handle moves with panel, compact header morphs in sync.
- [ ] **Mini player horizontal drag skip**: rubber-band resistance, spring-back (elasticOut), commit animation (150ms) then skip, direction-aware slide transition on track change.
- [ ] **Mini player vertical drag expand**: follows finger, releases at midpoint+velocity, no accidental expand on scroll.
- [ ] **Track transition in mini player**: AnimatedSwitcher slide+fade 240ms, direction based on skip (left→right for next).
- [ ] **Cover tint cross-fade**: 450ms on track change, no flash.
- [ ] **Play/pause cover scale**: 0.90↔1.00 spring 300ms, feels responsive.
- [ ] **Tab strip chip select**: 150ms color fill, text weight change.
- [ ] **Sort sheet / bottom sheets**: drag handle, slide up, backdrop dim.
- [ ] **Dialogs**: scale+fade in, fade out, no jank.
- [ ] **Video player controls fade**: 4s auto-hide, tap toggles, smooth opacity.
- [ ] **Video player double-tap ripple**: 550ms arc expand+fade, ignores pointers.
- [ ] **Video player gestures**: brightness/volume pill follows finger, scrub seekbar updates real-time.
- [ ] **Rotation (player/video)**: crossfade portrait↔landscape, no layout jump, controls stay functional.
- [ ] **Onboarding page swipe**: 280ms easeOutCubic, dot indicator syncs.
- [ ] **Selection mode enter/exit**: head swap + tab strip hide/show animated.
- [ ] **Snackbars**: slide up from bottom, above minibar, pill shape, auto-dismiss.

---

## Known Gaps / Deferred (do not check — track separately)

- [ ] Queue UI will move to future right-side player panel (desktop) — current bottom panel is temporary.
- [ ] Crossfade — unavailable in current audio engine (just_audio), row shows read-only notice.
- [ ] Windows installer (MSIX/NSIS) — deferred, current distribution is portable exe.
- [ ] Cast hardware checks (Chromecast/AirPlay) — pending, Connect is LAN/relay only.
- [ ] Playlist manual reorder (drag in detail) — UI exists but not wired to persistence.
- [ ] Video grid long-press more sheet — not implemented.
- [ ] Smart playlist playback wiring — detail screen has track list but tap does nothing yet.
- [ ] Equalizer on desktop — shows unsupported state, needs WASM/audio_worklet path.
- [ ] Genius lyrics source — compile-time flag only, not in default build.
- [ ] M3U export — exists in code but no UI entry point.
- [ ] Sleep timer "End of track" — verify it actually stops at track end.
- [ ] Vault PIN biometric unlock — not implemented.
- [ ] Offline video downloads on Android — not supported (NewPipe limitation).
- [ ] Remote library browse on phone — Connect client has button but RemoteLibraryPage is list-only? verify tabs.

---

## Sign-off

| Platform | Tester | Date | Build | Notes |
|----------|--------|------|-------|-------|
| Android  |        |      |       |       |
| Windows  |        |      |       |       |

---

*Generated from codebase audit (router, tabs, player shell, settings, dialogs, sheets). Update when routes/screens change.*