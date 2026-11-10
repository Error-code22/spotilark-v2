# M3 — Player: minibar ⇄ full player (the Lark motion)

Source of truth: `LarkPlayer-Rebuild\docs\Screen-Spec.md` §4 (minibar), §5 (full player),
§5.1 (animation graph — 11 states / 8 transitions, exact curves), and
`analysis\player_behaviour.md` (per-button behaviour from the JADX decompile).

## Architecture (as prescribed by the spec's own Flutter mapping)

One `AnimationController` `t`: **0 = minibar, 1 = full player** — mirrors the MotionLayout
design 1:1. A single `PlayerShell` sits in `MaterialApp.builder` (above the router), stacking:

```
Stack
 ├─ app content        (router child; gets +minibarHeight injected into MediaQuery.padding)
 ├─ morph layer        (cover + title + artist — ONE set of widgets, rects lerped by t)
 ├─ minibar controls   (opacity (1 − 2t); the mini button row)
 ├─ full controls      (opacity ramps 0.35→0.75; handle, seek, transport, queue)
 └─ queue panel        (slide-up, driven by its own controller)
```

Per §5.1 KeyAttributes, title/artist fade in **early** (17%) and the late chrome (like/more)
**late** (80%) — approximated here as: morph layer always visible (it *is* the shared element),
mini controls out in the first half, full controls in during the back half.

## Exact motion values (§5.1)

| Transition | Value |
|---|---|
| `show` mini→full | **600 ms, `Cubic(0.56, 1.25, 0.6, 1)`** (y>1 → overshoot spring), drag threshold 10dp |
| queue panel in/out | 400 ms, `Cubic(0.2, 0, 0.4, 1)` |
| `play_anim`/`pause_anim` | cover **scale 0.90↔1.00**, 300 ms, same cubic |
| button press | **scale 0.80, 150 ms** (`PressScale` wrapper on every transport button) |
| back press / drag down | collapse to minibar (controller → 0), never exits while expanded |

The overshoot curve (>1 y) is legal in Flutter `Cubic`; opacities clamp, rect lerp may
extrapolate ~5% past full size — that *is* the bounce.

**Collapsed surface (session 26):** the minibar background is a rounded sheet —
top corners 16 dp — flush with the screen's bottom edge, matching Lark's collapsed bar.
Only the top corners are visible; the expanded player surface is unchanged.

**Minibar transport line (session 38–40):** the sheet carries a 3 dp accent line
floating 6 dp below its top edge (never flush against the border) and running the
full transport width — from the cover's right edge (72 dp) to the sheet's own
right padding (12 dp) — so it passes above the button glyphs and never looks cut
short. It is decorative (the sheet itself owns the tap/drag) and rides the 4 Hz
position ticker.

**Minibar transport (sessions 41-44, LOCKED for v1):** the collapsed bar keeps only the two
controls that matter - a 44 dp filled accent play/pause circle with a soft accent
glow and rounded glyphs, plus a 36 dp tonal circular next beside it. The mode
button, previous button and progress ring were removed; the 56 dp cover tile sits
centred in the 64 dp row above the safe inset, with the title starting at 84 dp.
The whole collapsed surface is frozen after the session-44 device pass: no
further size, spacing or style edits without an explicit request.

**Mini title ticker (session 42):** at rest in the minibar the song title is a
self-scrolling `MarqueeText` — it holds, scrolls at 26 dp/s until the tail is
readable, holds, then eases back. Longer titles no longer dead-end in an
ellipsis. While the shell morphs (or for a title that fits) it is a static
ellipsised `Text`, so nothing fights the motion.

**Full-player transport (session 38):** the row is the reference player's
`[like] [−10 s] [previous] [play] [next] [+10 s]`, with the centre button at 68 dp
and an accent glow; the ±10 s jumps clamp to the track from the live engine clock.
The header's drag-down chevron is gone — the expanded player collapses on a
swipe-down over the player face or the system back key only.

## Behaviour (from `player_behaviour.md`, CONFIRMED rows)

- **Mode cycle**: `shuffle → repeat-all → repeat-single → shuffle` — the minibar no longer
  exposes it (session 41 removed the mini mode button); the cycle stays reachable from the
  full player's mode controls. Full player's mode icon is a **display-only badge overlapping
  the queue button** (`action_mode_small` is `setClickable(false)` in the decompile) —
  tapping that area opens the queue.
- Mode change feedback: **pill Snackbar** above the mini button (radius 1000) — mini surface;
  (plain toast on the old base player — not applicable here).
- Transport buttons: prev / play-pause / next → handler methods from M2.
- Seek bar + `pgs_current`/`pgs_total` time labels.
- **Cover is NOT tappable** (decompile found no listener) — collapse is drag-down/back only.
- Long-press: **no handlers anywhere on player screens** (CONFIRMED absence) — none added.

## Deferred (later milestones, deliberately absent in M3)

| Piece | Milestone |
|---|---|
| Album art (placeholder icon now) | M4 data; player cover wired in session 25 |
| Lyrics tab + inline lyric line | M5 |
| EQ button + badge | M6 |
| Like heart (+ favorites schema), more-sheet, speed picker | M8 |
| Carousel 3-cover swipe (needs art) | M8 |
| Empty-queue minibar ("No songs to play") | M8 — minibar is hidden while nothing is loaded |

## Data flow (PLAN §2.4 — no 4 Hz storms)

`positionTickerProvider` = `StreamProvider.autoDispose<Duration>`, 250 ms period, reading the
session's extrapolated `PlaybackState.position`. **Only** the seek bar and the progress ring
watch it — the shell, morph layer and lists never rebuild on tick.
