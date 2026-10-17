# M6 — Equalizer + sub-page shell fidelity

Milestone contract. Evidence: `evidence/dumps/10_player_detail.txt`,
`11_player_eq.txt`, `12_player_lyrics.txt`, `13_player_queue.txt` (on-device
uiautomator captures — authoritative over the motion-scene text M3/M5 were
built from), Screen-Spec §5/§5.1/§6.1–6.3, PLAN work-package 7.

User decision (2026-10-17): **retrofit all three sub-pages + ship EQ in M6**
(one shell change, one device re-verify).

## 1. Ground truth — player states (dump px ÷ 1.75 = dp, ratio-based so it
translates to any screen)

| Element | detail state | sub-page state (lyrics/eq/queue) |
|---|---|---|
| Cover | `(86,140)–(634,688)` = **w−96dp square, centred, top ≈10%h** | thumb **64dp** at `(16dp, 5.8%h)` top-left |
| Title / artist | under cover (M3 today) | beside thumb: left 96dp, title top ≈6.0%h, artist ≈8.5%h, **left-aligned** |
| Transport | full (`prev/play/next` row, seek+times above) | `progress_top` thin seek (no time labels) right column ≈82dp→right, y ≈11%h; `action_play_top` 64dp top-right (y ≈4.1%h) |
| Page | — | **top at 15.6%h, height 84.4%h**, `iv_drag` handle row 36dp at panel top |
| Bottom strip | `[EQ 24dp] … [Lyrics centred] … [Queue] [Mode]` at y ≈95.9%h, 33dp tall | covered by panel |

Device-dump preset list = `Equalizer.getPresetNames()` **live from the effect**
(Samsung: Custom, Bass booster, Vocal booster, Treble booster, Normal, Pop, …),
2-column grid. Band count is device-dumped as **10** (31Hz…16kHz on the test
Samsung); read dynamically — never hardcode.

**M3 corrections folded in:** cover top `0.16h → 0.10h` (dump), FullControls
transport = prev/play/next only (queue button moves to the strip), strip gains
Mode. **M5 corrections:** lyrics panel → full-height geometry; its in-panel
bottom transport is removed (header `action_play_top` replaces it); queue gains
§6.2 `menu_layout` (repeat/shuffle) since the main transport is now covered.

## 2. Shell architecture (one shared mechanism)

- Three panel controllers `_queue`, `_lyrics`, `_eq` (all 400 ms
  `Cubic(0.2,0,0.4,1)`, mutually exclusive; `p = max(...)` = "sub-page
  progress"). Back chain: any panel → collapse.
- `_coverRect`/title/artist: two-stage lerp — mini↔detail by `t`, then
  detail↔header by `p`. Header widgets (title, artist, thin seek, top play)
  fade in with `p`; they live in the shell, above panels, below `iv_drag`.
- Panels: `Positioned(top: 0.156h, left, right, bottom)` + SlideTransition
  (slides the full height).
- Drag/tap surface: header region collapses the player (`top_click_mask`
  0→15.6%h); the panel's own `iv_drag` closes the panel.
- Bottom strip (expanded only): EQ left · Lyrics centre · Queue + Mode right.
  FullControls keeps prev/play/next (+ whatever it already shows — read
  before changing). `lyrics-tab` key stays the lyrics opener for tests.

## 3. audiofx core (M6a)

**Kotlin** channel `spotilark/equalizer`:

| Method | Returns / does |
|---|---|
| `attach(sessionId: int)` | creates `Equalizer(0, sid)` + `BassBoost(0, sid)` + `Virtualizer(0, sid)` + `LoudnessEnhancer(sid)` (each guarded — unsupported ⇒ field `supported:false`); returns `info` map: `{bandCount, levelRange:[min,max] mB, centerFreqs:[Hz], levels:[mB], presetNames:[], preset, enabled, bbSupported/strengthRange/strength, vz…, preampSupported/range/gain}` |
| `setEnabled(bool)` / `setBandLevel(band, mB)` / `setPreset(name)` | forward to the effect (`usePreset`) |
| `setBassBoost(mB)` / `setVirtualizer(mB)` / `setPreamp(mB)` | strength/gain sets |
| `release()` | releases all four effects |

Attach driver: `just_audio` `androidAudioSessionIdStream` (BehaviourSubject —
replays current id) exposed from `PlaybackHandler`. Re-attach on id change,
re-apply saved config.

**Dart**: `EqController` (AsyncNotifier) = hardware info + applied config
(enabled, preamp mB, levels, preset, bb, vz); setters write through the channel
then persist. Session-less ⇒ unsupported state (panel says so).

**Persistence (schema v4)**: `app_settings(key TEXT PK, value TEXT)` kv table;
`eq_config` JSON saved on change, loaded and re-applied on every attach.
(Per-output-device split from §6.3 deferred — device identity needs an extra
audio-route API; documented deviation.)

## 4. EQ panel (M6c) — `MotionEqFragment` §6.3

Drag handle + "Equalizer" title + master `Switch` (`equalizer_button`);
device row (`device_icon` + `device_name` from the effect enabled-state —
dump shows `remote-submix`); preamp switch (`input_gain_button`, Loudness
enhancer) — omitted from dump but in §6.3 wiring, include it;
band row: per band `Column [dB readout, vertical Slider, freq label]`
(60Hz…16kHz formatted from center Hz — dump labels 31/63/…/16K);
2-column preset grid (names from `getPresetNames()`), selected preset
accented; bass/virtualizer strength sliders (PLAN work-package 7) under the
bands. Reverb presets (§6.3 small_room…): **deferred** — not in PLAN's EQ row.

## 5. Deviations / deferrals

- Per-output-device persistence (needs audio-route API) — M8.
- Reverb + the §9.4 device/edit tools — out (PLAN row 7 scope).
- `wave_view` decorative waveform in detail state — not in any PLAN row; skip
  unless M8 polish picks it up.
- Dump's exact px grid → our dp ratios (device heights differ: dump 813dp vs
  test phone 891dp; ratios transfer, absolute margins verified on device).

Implementation-time decisions (M6b/c):

- `iv_back` (drag-down) fades out while a page is open — the sub-page dumps
  show the compact header at top, not the handle; the panel's own `iv_drag`
  dismisses the page (back-key chain unchanged: page → collapse).
- The header seek spans to `right: 6` per the dump; its right end sits under
  `action_play_top`'s 64dp box in z-order (the dump bounds overlap too —
  play wins the tap there, as on the dump).
- The strip's right cluster (queue+mode) is an approximation: the dump's
  `action_list` and `action_mode_container` bounds overlap ambiguously.
  Shown as [eq @left 16] [lyrics centred exactly] [queue, mode @right 8].
- M3's "queue inside the transport row" deviation is corrected: the dump's
  transport is `[prev] [play] [next]` only; queue lives in the strip.
- The lyrics page's M5 bottom transport is removed — corrected per dump
  (`progress_top`/`action_play_top` belong to the header, all pages share it).
- §6.3's `input_gain` (preamp master) switch is **not** in the device dump —
  the preamp ships as a plain strength row instead. Deferred with the other
  per-device extras.
- Preset tiles use the generic `Icons.tune` placeholder (§4b asset policy —
  Lark's preset icons are literal assets, not shipped).

## 6. Test plan

- `eq_controller_test`: channel mocked (`spotilark/equalizer`), attach →
  state populated; setters write-through + persist; unsupported effects
  degrade; settings round-trip (schema v4 migration opens old DBs).
- `eq_panel_test`: switches/sliders render from fake info, toggle invokes
  channel, unsupported message.
- `player_shell_test` updates: strip has EQ/Lyrics/Queue/Mode; header seek +
  top play appear when a panel opens (geometry asserts, not types); panel
  fills ≥80% height; cover thumb geometry; back chain ×3 panels; queue/lyrics
  tests adjusted to the new panel geometry.
- `lyrics_page_test`: bottom transport removed (header owns it).
