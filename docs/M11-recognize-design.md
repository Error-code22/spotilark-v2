# M11 — Identify (recognize music: phone mic → PC → Shazam)

**Status: SHIPPED (MVP, on-device unverified).** Design locked 2026-11-23.
Helper, recognizer, history, host gating/limits, Android capture, phone client,
flow and screen are all in. **Two result actions are deferred:** "Play on PC"
(the host API only resumes its own queue) and "Open track" (the match carries
the *PC's* library id, not the phone's). Everything else is implemented;
on-device verification is the only gate left.

---

## 0. TL;DR

A "Identify" button on the phone records 3–10 s, ships raw PCM over the existing
Connect WebSocket to the paired desktop, and the desktop runs **shazamio**
(user-installed, never bundled) on it. The match comes back as a card: play on
PC, add to queue, or find on YouTube. Results are cached in SQLite; audio never
is.

Why this shape: Android has no Python runtime and shazamio is a Python library.
The desktop already runs a LAN server (`LanConnectHostTransport` →
`HttpServer.bind(anyIPv4, 8787)`, WebSocket upgrade on `/connect`), so the phone
is the microphone and the PC is the brain. Pairing, QR, version handshake and
capability negotiation are all reused — no second channel.

Build order: **R1 protocol → R2 recorder → R3 host runner → R4 actions → R5
history.** R1 is demoable with a canned result and no Python at all.

---

## 1. What it is / is not

**Is:** an opt-in convenience for "what song is this?" — recognize → match →
play. Explicitly a grey-area integration: shazamio is an unofficial client for
Shazam's private API. It can break at any time.

**Is not:** a Shazam SDK integration (there is none on Android — ShazamKit is
Apple-only), a bundled dependency, a Spotify-catalogue lookup, or an always-on
listener. No background mic, no auto-identify.

**Naming:** the user-facing feature is **Identify**, not "Listen" — §4.1b's AI
lyrics sync already "listens to the song", and two features called Listen would
be a permanent source of confusion. Wire messages stay `recognize` /
`recognized`; the capability and settings keys are `identify`.

---

## 2. Locked decisions

| # | Decision | Why |
|---|---|---|
| 1 | **16 kHz mono 16-bit PCM** | 8 kHz caps at 4 kHz Nyquist and drops the top of Shazam's peak band (~5 kHz). 16 kHz is a strict superset; the host can always downsample down, never up. LAN bandwidth is irrelevant. |
| 2 | **Raw PCM + WAV header, not m4a** | `pydub`/shazamio reads WAV through the stdlib. No ffmpeg install step. Header is added in Dart (`wav_header.dart`) so it is unit-testable. |
| 3 | **LAN only** | Over the Supabase relay the mic audio would go to a third party and add latency for no gain. Refuse on the phone before sending. |
| 4 | **Never bundle shazamio** | Bundling (PyInstaller sidecar) would mean *we* distribute a grey-area API client and ship a wheel that may not match the user's Python. Detect + guide, like yt-dlp. |
| 5 | **Opt-in on both ends** | Phone: user taps Identify. Host: "Allow paired devices to identify music" defaults **off**. A paired phone must not silently turn a PC into a Shazam client. |
| 6 | **Paired peers only** | Reuse the existing pair handshake; `recognize` from an unpaired peer is dropped. |
| 7 | **10 s hard cap on the phone** | Enforced at the recorder, not only at the host. 3 s minimum. |
| 8 | **Do not pause host playback** | Recognizing Spotilark's own output is pointless — you already have that song. Instead show the hint "Turn down Spotilark on your PC, or you'll recognize your own song", and if the match equals the host's now-playing track, say so. |
| 9 | **Audio never persisted** | Host writes one temp WAV, deletes it in `finally`. No cache, no history of clips. |
| 10 | **Score threshold** | Show the top match confidently only above a cutoff; below it show "not sure" *with* the guess, never a silent wrong answer. Calibrate on device. |

---

## 3. Topology

```
 📱 Android                          🖥 Windows (or any desktop build)
 AudioRecord 16 kHz mono      WS       LanConnectHostTransport :8787 /connect
   → WAV bytes           ─────────►   → size cap → rate limit → paired check
   → base64 in JSON                   → temp .wav
                                      → python tools/shazamio_helper.py <file>
                                      → shazamio (user-installed) → Shazam API
   result card           ◄─────────   ← {"track":…,"matches":[…]} JSON
```

---

## 4. Protocol additions (`connect_protocol.dart`)

### 4.1 Capability

```dart
static const recognize = 'recognize';
static const all = <String>[remoteControl, playOnHost, resolveDelegate, recognize];
```

**GOTCHA — fix this in the same commit.** `ConnectMessage.decode` currently does
`capabilities: capabilities ?? ConnectCapabilities.all`, so a peer that *omits*
the field is treated as supporting everything, including `recognize`. Change the
fallback for a missing field to the v1 trio
(`[remoteControl, playOnHost, resolveDelegate]`). Keep `all` as "what this build
knows". Without this, an older host looks capable and the phone sends audio into
a void. Do **not** bump `connectProtocolVersion` — the decoder throws on any
other version, which would break existing pairings.

### 4.2 Messages (all v1 envelope: `{v,type,payload}`)

```json
{"type":"recognize","payload":{
  "id":"r-7","format":"pcm16","sampleRate":16000,
  "durationMs":6200,"audio":"<base64 WAV bytes>"}}

{"type":"recognized","payload":{
  "id":"r-7","key":"123456789","title":"…","artist":"…","album":"…",
  "artworkUrl":"https://…","score":0.94,"matchedTrackId":null}}

{"type":"recognizeFailed","payload":{
  "id":"r-7","code":"noMatch","message":"…"}}
```

Codes: `noMatch` · `lowScore` · `notAllowed` · `unavailable` · `busy` ·
`tooLarge` · `timeout` · `upstream`.

`id` correlates the reply; the phone ignores replies with an unknown id (a stale
answer must not overwrite a newer one). Unknown *types* already decode to
`ConnectUnknown`, so an old peer logs and ignores — that behaviour must stay.

### 4.3 Limits (host-side, both checked before decoding base64)

| Check | Value | Failure |
|---|---|---|
| JSON `audio` string length | > 512,000 chars → reject | `tooLarge` |
| Decoded bytes | > 384,000 B (12 s @ 16 kHz) | `tooLarge` |
| `sampleRate` | must be 8000–48000 | `upstream` |
| Rate limit | 1 per 3 s, 20 per hour | `busy` |
| Backoff after 429/block | 1 min, doubling to 15 min | `upstream` |
| Recognition timeout | 15 s, process killed | `timeout` |

Phone-side pre-checks (before any send): paired host present, host advertises
`recognize`, transport is LAN not relay, host not busy.

---

## 5. Android recorder (`MainActivity.kt` + `identify_recorder.dart`)

No plugin is available offline, so this is a small `MethodChannel`
(`spotilark/identify`):

| Method | Returns |
|---|---|
| `hasPermission` | `bool` |
| `requestPermission` | `"granted" \| "denied" \| "permanentlyDenied"` |
| `start` | `{started:true, sampleRate:16000}` |
| `stop` | `Uint8List` (WAV bytes) |
| `cancel` | `null` |

- `AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, 16000,
  CHANNEL_IN_MONO, ENCODING_PCM_16BIT, buffer)`. Fall back to `DEFAULT` if the
  source is unavailable. `VOICE_RECOGNITION` disables AGC/noise suppression,
  which is what a fingerprint wants.
- Capture on a worker thread into a `ByteArrayOutputStream`; **auto-stop at
  10 s**; under 1.5 s → `tooShort`.
- Return raw PCM as `Uint8List` over the channel (StandardMethodCodec handles
  binary). Dart adds the WAV header — do not build it in Kotlin.
- Manifest: `<uses-permission android:name="android.permission.RECORD_AUDIO"/>`.
- Request at the **tap**, not at startup. `denied` → snackbar. `permanentlyDenied`
  → dialog with an "Open settings" intent (`ACTION_APPLICATION_DETAILS_SETTINGS`).
- No foreground service: 10 s, app in foreground.

---

## 6. Host runner

```dart
abstract interface class Recognizer {
  Future<RecognitionResult> recognize(Uint8List wav);
}
```

`ShazamioRecognizer implements Recognizer` — injectable process runner so tests
never need Python.

**Do not shell out to a guessed CLI.** shazamio's console entry point is not a
stable contract. Ship our own `tools/shazamio_helper.py` (~40 lines, our GPL
code, `import shazamio` at runtime from the user's environment):

```
python tools/shazamio_helper.py <temp.wav>
→ {"ok":true,"track":{"key","title","subtitle","images":{…}},
   "matches":[{"score","offset","timeSkew"}]}
→ {"ok":false,"error":"import"|"decode"|"network"|"unknown","detail":"…"}
```

- Python path is a setting (`identify.pythonPath`), default `python` on Windows,
  `python3` elsewhere. A **Check** button runs
  `python -c "import shazamio; print(shazamio.__version__)"` and shows
  Ready / Not found / Error.
- The peer's bytes are written to a temp file we created. **Never** interpolate
  peer data into a command line; args are `[helperScript, tempPath]` only.
- Delete the temp file in `finally`, even on timeout.
- Parse defensively: missing `track` or empty `matches` → `noMatch`. A `score`
  below the cutoff → `lowScore` (still return title/artist).

---

## 7. Caching & persistence (schema v11)

### 7.1 New table `recognitions`

```
id              INTEGER PK AUTOINCREMENT
shazam_key      TEXT NOT NULL DEFAULT ''
title           TEXT NOT NULL
artist          TEXT NOT NULL DEFAULT ''
album           TEXT NOT NULL DEFAULT ''
artwork_url     TEXT
score           REAL NOT NULL DEFAULT 0
matched_track_id INTEGER          -- nullable, no FK; validated on open
device_label    TEXT NOT NULL DEFAULT ''
clip_ms         INTEGER NOT NULL DEFAULT 0
created_at_ms   INTEGER NOT NULL
```

Index on `created_at_ms DESC`. Migration is additive under `if (from < 11)`;
existing rows untouched. Prune to the newest 100 in the same transaction as the
insert.

### 7.2 What is cached

| Cache | Key | Lives in | Bound | Why |
|---|---|---|---|---|
| Recognition history | row id | SQLite `recognitions` | last 100 | Re-open a result without recording again |
| Track metadata | `shazam_key` | `recognitions` (latest row) | permanent | Play / add later without a second Shazam call |
| Artwork | URL only | Flutter in-memory image cache | session | No binary artwork cache in v1; M10's artwork cache is for library files |
| Library match | `matched_track_id` | `recognitions` | validated on open | "In your library" without re-fuzzy-matching |
| Repeat guard | last clip hash | phone memory | 1.5 s | Double-tap debounce |
| Rate limit / backoff | — | host memory | §4.3 | Protect a grey-area API |

### 7.3 What is deliberately **not** cached

- **Audio clips.** Mic bytes are never byte-identical twice, so a clip cache can
  never hit. It would be a privacy liability that buys nothing. Never written to
  disk except the host's temp WAV, deleted immediately.
- **Negative results.** There is no reliable key for "the same song again"; the
  next clip may match where this one failed.
- **Fingerprints.** shazamio computes them internally; nothing to reuse.

### 7.4 Privacy controls

- `identify.saveHistory` (default **on**, local only) gates the `recognitions`
  insert.
- "Clear history" deletes all rows and the `recognitions` sequence.
- History is local-only. Never synced to Supabase, never in the relay payload.

---

## 8. UI flow

Entry: **Connect screen** → "Identify a song" card, shown only while the
connected host advertises `recognize` and the route is LAN (not relay).

```
idle → recording (one tap, 10 s cap, no early release) → sending
     → done (success card) | error
```

One-shot by design: no auto-retry, no background listening. Cancel returns to
idle at once; a run token discards a stale capture or reply.

Result card: artwork, title, artist, album when present, "NN% match" when the
score is above zero, and **Find on YouTube** (pre-fills the online search).

Deferred, both needing host-side work:
- **Play on PC** — `playOnHost` only takes a YouTube `videoId`; there is no host
  call that plays a resolved local track.
- **Open track** — `matchedTrackId` is the *PC's* library id, so it cannot
  address a row in the phone's database.

Below the card: "Recently heard" (last 20, newest first, tap → detail dialog).
History is local and saved only while `identify.saveHistory` is on. There is a
single **Clear** action with a confirm dialog; per-row swipe delete is not
implemented (the DB has `clearRecognitions()` but no per-row delete).

### 8.1 Quick Settings tile (the Wi-Fi / Bluetooth / airplane row)

Yes — Android lets an app publish **its own** tile next to those toggles via
`TileService` (API 24+, which is exactly our floor). The tile is ours alone; it
cannot touch another app's tile. The user adds it from the tile edit screen, or
our Settings row prompts for it on Android 13+ with
`requestAddTileService(ComponentName, label, icon, executor, intentSender)`.

**Shape: shortcut, not a background recorder.** Tapping the tile opens Spotilark
straight into Identify and starts recording (10 s cap) — one tap, then hold the
phone up. We deliberately do **not** record inside the tile service:

- background mic capture needs a typed `microphone` foreground service
  (Android 14+) and its own permission path;
- the result card, permission prompt and error copy all live in Flutter;
- a tile cannot show progress, a dialog, or the warning text.

The launch is a direct user interaction, so starting the activity (and the
recorder) is allowed; `RECORD_AUDIO` is still requested at that moment if it is
missing.

**States** (`onStartListening` refreshes `qsTile.state`): `ACTIVE` while
recording, `INACTIVE` otherwise, **`UNAVAILABLE` (greyed)** when no PC is paired
or the host lacks the `identify` capability — the tile must never promise
something that will fail.

**Wiring:** tile → `Intent` carrying `spotilark://identify` → `MainActivity` →
the existing `MethodChannel` → go_router `/identify` → auto-start. Use
`startActivityAndCollapse(PendingIntent)` on Android 14+; the `Intent` overload
is deprecated and unreliable there.

**Manifest:** `<service>` with
`android:permission="android.permission.BIND_QUICK_SETTINGS_TILE"`,
`android:exported="true"`, a `QS_TILE` intent filter, label `Identify`, and a
vector icon (small waveform + dot) — no asset dependency.

**OEM caveat:** MIUI, One UI and others bury or restrict custom tiles, and some
drop them after an update. So the Settings row must fall back to written
instructions ("add it from the tile editor") whenever the prompt is unavailable.

---

## 9. Error copy (exact strings)

| Situation | Copy |
|---|---|
| No host paired | "Pair a PC first — Identify needs Spotilark running on your computer." |
| Host lacks capability | "Update Spotilark on your PC to use Identify." |
| Relay transport | "Identify only works when both devices are on the same Wi-Fi." |
| Host has it switched off | "Your PC hasn't allowed Identify. Turn it on there: Connect → Identify." |
| shazamio missing | "Shazamio isn't installed on your PC. See Settings → Identify there." |
| Busy | "Still listening to the last one…" |
| Timeout | "Your PC took too long to answer." |
| No match | "Couldn't identify this. Try again closer to the speaker." |
| Low score | "Not sure. Best guess: <title> — <artist>." |
| Mic denied | "Spotilark needs microphone access to identify." |
| Match == host now-playing | "That's already playing on your PC." |

---

## 10. Settings

**Host (desktop) → Connect → Identify card** (shown while hosting)
- Let paired devices identify music — **off by default**, with the warning.
- Keep recognition history — local SQLite only, **on by default**.
- Python path + **Check** are designed but not built yet; the helper uses
  `python` (Windows) / `python3` elsewhere.

Toggling Identify re-sends `welcome` to connected phones, so the card appears
without unpairing or reconnecting.

Warning copy (both ends, shortened on the phone):
> Audio is sent to your PC, which sends a fingerprint of it to Shazam through an
> unofficial connection. It may stop working at any time, and it is not
> affiliated with or endorsed by Shazam.

**Phone → Settings → Identify**
- Save recognition history (on/off), Clear history.
- **Add Identify to Quick Settings** (Android 13+ prompts; older shows instructions).

---

## 11. Security, privacy, licence

- Paired peers only; capability gate; size cap both directions; rate limit and
  backoff on the host.
- No peer-controlled command lines, paths, or script names.
- No audio at rest; temp file deleted in `finally`.
- LAN-only, so mic audio never transits Supabase.
- **shazamio is not a dependency, not imported by our code, not bundled.** The
  repo ships `tools/shazamio_helper.py`, which imports it from the user's
  environment at runtime. PyInstaller bundling was considered and rejected
  (decision 4).

---

## 12. Testing

| Test | Covers |
|---|---|
| `connect_protocol_test` | new messages round-trip; `id` correlation; size cap; **missing `capabilities` defaults to the v1 trio** |
| `wav_header_test` | 44-byte header fields, byte-rate/block-align math, PCM length |
| `recognizer_test` | `ShazamioRecognizer` with an injected fake process: ok / import error / decode error / timeout / low score / temp file deleted |
| `identify_controller_test` | state machine, 1.5 s debounce, relay refusal, client timeout, stale-`id` reply ignored |
| `identify_page_test` (widget) | button hidden without capability; result card; every error string |
| Manual (user) | Windows + phone, 3 known songs, 1 noisy room, 1 no-match, speaker-bleed case |

---

## 13. Build order

| Slice | What lands | Demo |
|---|---|---|
| **R1** | Protocol messages + capability + the missing-capabilities fix + a `FakeRecognizer` on the host | Tap Identify, get a canned result card. No Python, no mic. |
| **R2** | Kotlin recorder channel, permission flow, WAV header, phone-side caps | Record on the phone, see byte count + duration in the log |
| **R3** | `tools/shazamio_helper.py`, `ShazamioRecognizer`, temp-file lifecycle, host settings row + Check | Real recognition of a real song |
| **R4** | Result actions: play on PC, add to queue, find on YouTube, library match | Recognized song starts playing on the desktop |
| **R5** | `recognitions` table (schema v11), history list, clear, privacy toggle | Reopen yesterday's match without recording |
| **R6** | Quick Settings `TileService` + `/identify` deep link + "Add to Quick Settings" row | One tap from the shade, hold the phone up, song identified |

Each slice is independently committable and leaves the app working.

---

## 14. Out of scope (do not drift into these)

- On-device/offline recognition on Android (no Shazam, no PC).
- Desktop mic capture (the PC identifies, it does not listen).
- Background or automatic listening.
- Spotify/Apple Music library writes.
- Storing or uploading audio for later.
- History sync to Supabase or across devices.
- Bundling shazamio or a Python runtime.

---

## 15. Future

- **On-device library fingerprinting** — match against the user's own tracks
  with no network and no Shazam; makes Identify work on Android without a PC and
  cannot be blocked. The transport work is not wasted.
- **Long-lived helper process** (stdin/stdout JSON) to skip ~1 s of Python
  startup per request. Deferred: only one file changes when it matters.
- **ShazamKit** if the iOS community port happens — the only officially
  supported route, Apple-only.

---

## 16. Verify on device before trusting

1. Exact shazamio response field names (`track.key`, `matches[].score`) for the
   installed version — print raw JSON once with the debug toggle.
2. Whether a plain WAV needs ffmpeg at all on a clean machine.
3. Score cutoff values for confident vs "not sure".
4. `VOICE_RECOGNITION` audio source availability across OEMs.
5. Whether 10 s is enough in a noisy room (raise the cap only if proven).
6. The Quick Settings tile on the user's actual OEM: does the
   `requestAddTileService` prompt appear on 13+, and does the tile survive a
   reboot/update?
