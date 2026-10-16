# Account Connect — DESIGN (Plan 9)

> Status: DESIGN — no app code changed to produce this file (except this doc + log entries).
> Goal: two devices signed into the **same Supabase account** can control each other's playback
> from anywhere (phone on mobile data ↔ laptop at home), like Spotify Connect — with the
> **account as the lock** instead of a LAN PIN.
> Supersedes nothing: the existing direct-LAN WebSocket (CONNECT_DESIGN.md) stays as the
> low-latency local path; this adds a second transport through Supabase Realtime.
> Constraints honored: zero new package dependencies (`supabase_flutter 2.12.4` already
> pinned, `realtime_client 2.7.3` transitively present); existing Connect JSON protocol reused
> unchanged; audio still never crosses the network (each device plays its own audio).

---

## 1. Architecture overview (short prose)

Today's Connect is **one socket, two roles**: laptop = server (`0.0.0.0:8787`), phone = client.
It works only when both devices share a LAN. Account Connect adds a **second pipe**: both
devices join one **Supabase Realtime channel** named `connect:<uid>:<secret>` and exchange the
*exact same JSON envelopes* (`cmd`, `state.patch`, `yt.search`, `res`, `lyrics.push`) through
Supabase's servers instead of a direct socket. Because both ends already speak the protocol,
the message schema, typed parsers, request/response ids, seq dedupe, coalescing and tick
extrapolation are all reused — only the pipe changes.

**Identity comes free**: the channel is keyed to the signed-in user (`auth.uid()`), and a 128-bit
`channel_secret` (stored in the RLS-protected `devices` table) makes the topic unguessable, so
only devices of that account can join or post — no PIN, no plaintext window, works on any plan
(private-channel hardening in §9). **Presence** (built into the same channel) powers the device
picker's online dots; the **`devices` table** (already exists in the codebase with unused
helpers) is the durable device registry. **Cover art for local files** can't be fetched from the
laptop anymore, so any device publishing a local-file track uploads its cover once to
**Cloudinary** (signed upload already exists) and puts the CDN URL in `state.patch` — the phone's
`CoverArtWidget` renders `https` URLs unchanged.

Both devices are symmetric peers on the relay: each publishes **its own** `PlayerProvider` state
and accepts addressed `cmd`s — that's what makes *phone controls laptop* **and**
*laptop controls phone* work. Requests (`yt.search`, `yt.resolve`) are routed by `to`/`from`
device ids, so the phone can still borrow the laptop's yt-dlp over the internet.

---

## 2. Research summary (what exists and where it hooks in)

| Concern | Existing code | Hook for Account Connect |
|---|---|---|
| Supabase client | `Supabase.initialize` main.dart:68-72; static `SupabaseService.client` supabase_service.dart:10-12 | Relay uses `SupabaseService.client.channel(...)` |
| Current user | `AuthProvider.user` auth_provider.dart:15, `.id` (:58); `onAuthStateChange` (:32-46) | Channel topic from `user.id`; join on signedIn, leave on signedOut |
| Realtime usage today | **None** (0 matches for `.channel(`/presence/broadcast in lib/) | Greenfield — `realtime_client 2.7.3` present via supabase_flutter `^2.10.6` |
| Device identity | `SettingsService.connectDeviceId` (32-hex, lazy-generated) settings_service.dart:201-202, connect_client.dart:603-613; name connect_client.dart:616-628 | Promote to `SettingsService.getOrCreateDeviceId()` — the `from`/`to` address |
| Device registry (DB) | `devices` table + **unused** helpers `registerDevice`/`fetchDevices`/`updatePlaybackState` supabase_service.dart:494-557 (zero callers) | Revive: upsert by `device_id` + `channel_secret`; `fetchDevices` for the picker |
| Protocol | `connect_protocol.dart` — pure envelopes/typed messages/helpers (file:line list in §10); **transport-free** | Relay carries the same frames verbatim inside a thin wrapper |
| Request/response | `_pending`/`_request`/`_nextId`/`_failPending` in **ConnectClient** connect_client.dart:38,336-365,589 | Lift into shared `ConnectSession` used by LAN client **and** relay (both peers request) |
| Command dispatch | **ConnectServer only** (LAN): maps `cmd.action` → `PlayerProvider` methods | Extract `ConnectCommandTarget` so *any* device can apply commands → enables laptop→phone |
| State building | **ConnectServer only**: `attach(player)` listener + coalesce ≥500ms + 1 Hz tick (connect_server.dart:198,205,374) | Extract `ConnectStateBuilder` → LAN server and each device's relay link both publish |
| Cover bytes | LAN: `GET /c/<token>/<key>` from `_composeCoverUrl` (connect_server.dart:294,1262-1271) — embeds LAN IP | LAN path unchanged; **relay path** → Cloudinary upload, CDN URL |
| Cover upload | `CloudinaryService.uploadCover(file)` cloudinary_service.dart:83-88; signed via `cloudinary-sign` edge fn (:18-28), no secret in app | `ConnectCoverCache`: upload once per `buildCoverKey(...)` (connect_protocol.dart:941), memo in prefs (cap 100) |
| Search proxy branches | `youtube_service.dart:31` (searchLocal → `ConnectClient.ytSearch`), `:147` (resolve → `ytResolve`) | Generalize to "LAN link first, relay second, then existing Render/Edge chain" |
| Liveness | LAN: ping 5s / offline 15s connect_client.dart:512-533 | Relay: Realtime **presence** (join/leave) = online; no pings needed (saves event budget) |
| Auth out | `unpair()` clears token connect_client.dart:162-181 | `disconnectAccount()` → leave channel + clear registry rows + keep LAN pairing |
| Free-tier limits | Supabase docs (verified 2026): 200 conns, **100 events/s**, **256 KB payload**, 100 channels/conn, 10 presence keys/object, 20 presence msgs/s, 100 joins/s | Budget table §8 — we need <20 events/s worst case |

---

## 3. Components & data flow

```
┌────────────────────── PHONE (Android) ──────────────────────┐   ┌────── LAPTOP (Windows) ──────┐
│ ConnectProvider (unchanged public API + new: targetDevice,  │   │ ConnectProvider              │
│   accountDevices, accountOnline)                            │   │   ├─ ConnectServer (LAN,    │
│   ├─ ConnectClient ──(LAN WS, preferred when reachable)──┐  │   │   │  existing, unchanged)   │
│   └─ ConnectRelay ──(Supabase channel)─────────────┐     │  │   │   └─ state/covers to LAN  │
│        │  join connect:<uid>:<secret>               │     │  │   └─ ConnectRelay ──────────│──┐
│        │  presence: {deviceId,name,platform}        │     │  │      (same channel, same    │  │
│        │  broadcast: {r:1,from,to,frame:{...}}      │     │  │       wrapper)              │  │
│ ConnectSession (shared req/resp plumbing)───────────┼─────┼──┼──────────────────────────────┘  │
│ ConnectStateBuilder (publish own PlayerProvider)────┼─────┼──┼──► state.patch ─┐               │
│ ConnectCommandTarget (apply incoming cmd)◄──────────┼─────┼──┼─────────────────┼─── PlayerProv │
│ YouTubeService: yt.search/yt.resolve ──(req to)─────┼─────┼──┼─────────────────┘               │
└─────────────────────────────────────────────────────┼─────┼──┼─────────────────────────────────┘
                                                      ▼     ▼  ▼
                    ┌──────────────────────────────────────────────┐
                    │ SUPABASE REALTIME  (channel connect:uid:sec) │
                    │  broadcast (envelopes) + presence (online)   │
                    └──────────────────────────────────────────────┘
        Audio: NEVER relayed — phone streams YT via Render/CDN itself; laptop-local files play on the laptop.

Cover path (relay): publisher ──Cloudinary signed upload──► CDN url ──in state.patch──► peer's CoverArtWidget
Registry: public.devices (RLS: user_id = auth.uid(), carries channel_secret + device_id)
```

**Publishers:** every device with the relay active runs one `ConnectStateBuilder` on its own
`PlayerProvider` (the pattern already proven in ConnectServer). **Consumers:** every peer applies
incoming `cmd` through `ConnectCommandTarget` (extracted from ConnectServer's dispatcher) and
feeds `state.patch` into its existing `ConnectRemoteState` view (the ConnectPlayerScreen model).

---

## 4. Wire format (relay wrapper; inner frame untouched)

```jsonc
// one broadcast event carries one wrapper
{"r":1,                              // relay envelope version
 "from":"a1b2…",                     // sender deviceId (SettingsService.connectDeviceId)
 "to":"c3d4…",                       // target deviceId, or "*" = everyone (state, lyrics)
 "frame":{                           // EXACT existing ConnectEnvelope JSON
   "v":1,"t":"cmd","id":"q7","action":"pause"
 }}

// response routes back by swapping from/to; inner t:"res" + id resolves the Completer
{"r":1,"from":"c3d4…","to":"a1b2…","frame":{"v":1,"t":"res","id":"q7","ok":true,"data":{"applied":true}}}
```

- **Routing rule (receiver):** process iff `to == myDeviceId || to == "*"`; ignore others.
- **`t` semantics unchanged**: `cmd`, `state.patch`, `state.tick`, `lyrics.push`, `yt.search`,
  `yt.resolve`, `res`, `bye` — all existing typed parsers reused as-is.
- **seq**: now **per-sender** — receivers keep `lastSeq` keyed by `from` (dedupes a peer's state
  arriving over both LAN and relay simultaneously).
- **Command idempotency**: receivers memo the last ~32 applied `cmd` ids (24 h) — a sender that
  retries after a relay timeout can't double-apply a seek/skip.
- **`yt.search`/`yt.resolve`**: same request ids; the *laptop's* dispatcher (extracted from
  ConnectServer) answers them regardless of transport. Phone timeout stays 22 s
  (`kConnectSearchTimeout`); relay RTT (~100–300 ms) is noise next to yt-dlp's 2–6 s.
- **LAN frames stay bare** (no wrapper) — direct sockets keep today's format; the wrapper exists
  only inside broadcasts.

### Presence payload (online dots — no pings)

```jsonc
{"deviceId":"a1b2…","name":"Pixel 7","platform":"android","playing":true}   // track() on join
```
Online ⇔ present in the channel's presence set (supabase presence join/sync/leave events
replace the LAN ping/pong entirely — zero extra event budget).

---

## 5. Transport selection & coexistence

| Path | Rule |
|---|---|
| Phone → laptop (`cmd`, `yt.*`) | **LAN WS if open+authenticated, else relay if laptop in presence, else today's fallback chain** (Render/Edge search, disabled transport UI) |
| Laptop → phone (`cmd`, targeted state) | **Relay only** (phone runs no listener — same as Spotify: your laptop can command the phone because *both* are signed-in clients of the cloud) |
| State publish | Each device publishes to **both** LAN (laptop only, existing) **and** relay (when active). Receivers dedupe by `(from, seq)`. A few extra events/s is cheaper than cross-transport coordination |
| Sign-out / no account | Relay absent entirely — behavior identical to today (LAN PIN pairing) |
| Supabase outage | Relay reconnects with realtime_client's built-in backoff; LAN unaffected; status chip shows "account: reconnecting" |

**Why publish both:** one rule, no disagreement between ends about which pipe is "the" pipe —
dedupe by seq was already designed for multi-phone convergence, it extends to multi-transport.

---

## 6. Security

**Baseline (works on the Free plan, no dashboard uncertainty):**
1. `devices` table RLS: `user_id = auth.uid()` — only your account can read its rows.
2. Each account has one `channel_secret` (16 random bytes, hex — stored per-account, readable
   only via that RLS). Topic = `connect:<uid>:<secret>` — a 128-bit unguessable name on a
   *public* channel type; without the secret you cannot discover or join the topic.
3. Sign-in is Supabase Auth over TLS; anon key is public by design — the secret is the crown.

**Upgrade (if available on the project's plan — verify at implementation):** switch the topic to
a Supabase **private channel** + RLS on `realtime.messages` (`select`/`insert` guarded by
`topic = 'connect:' || auth.uid()`), documented at supabase.com/docs/guides/realtime/concepts.
Private and public topics with the same name are distinct channels — the migration is a config
flip plus policy, no protocol change.

| Threat | Outcome vs. today's PIN design |
|---|---|
| Passive LAN sniffer | Sees nothing of relay traffic (TLS to Supabase); LAN path unchanged |
| Plaintext PIN window (design §6 of CONNECT_DESIGN.md — "the main v1 hole") | **Eliminated for the account path**: no PIN at all |
| Guessing channel topic | 2⁵⁶ secret + uid — infeasible |
| Another Supabase user probing topics | Can't read `channel_secret` (RLS) → can't form the topic |
| Stolen phone / signed-out device | Revoke = delete its `devices` row (and/or sign out) → `bye` + rejected rejoin |
| Supabase as a trusted party | They could read frames (metadata/commands/lyrics — no audio, no file paths, `sourceUrl` stripped as today). Acceptable: same trust as existing `tracks`/`playlists` sync |

**Unchanged rules:** no audio bytes, no local file paths, no credentials in frames;
`stripLocalSourceUrl` (connect_protocol.dart:811) applies to relay patches too.

---

## 7. DB changes (SQL run once in the Supabase dashboard — repo has no migrations dir)

```sql
-- 1) extend the existing (unused-in-app) devices table
alter table public.devices
  add column if not exists device_id     text unique,   -- stable 32-hex connectDeviceId
  add column if not exists channel_secret text,          -- per-account secret (same value on all rows)
  add column if not exists is_linked      boolean default true;
alter table public.devices enable row level security;
drop policy if exists "own devices" on public.devices;
create policy "own devices" on public.devices
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- 2) (upgrade path, see §6) private-channel policies on realtime.messages —
--    verify syntax against current docs before running.
```

- **Channel secret bootstrapping:** first linked device generates it and writes it into its own
  row; later devices read it from any row of the account (RLS guarantees only the owner sees it).
  Rotation = "relink all devices" button (writes a new secret → old topics die).
- Existing helpers to **extend, not rewrite**: `registerDevice` (upsert keyed by `device_id`,
  currently hardcodes `platform:'android'` — fix), `fetchDevices`
  (supabase_service.dart:494-536). `updatePlaybackState` (:539) stays unused — presence covers
  live state; DB playback columns are optional offline "last played" polish (deferred).

---

## 8. Free-tier budget (why this fits)

| Metric | Free limit | Our worst case (3 devices active) | Headroom |
|---|---|---|---|
| Concurrent connections | 200 | 1 per open app | ~200× |
| **Events/sec** (fan-out counts) | 100 | patches ≤2/s ×2 peers + ticks 1/s ×2 + cmds ~1 + presence ~0.05 ≈ **~8** | ~12× |
| **Broadcast payload** | 256 KB | biggest `state.patch` = track (~3 KB) + queue summary ≤100 items (~12 KB) + lyrics (typical 5–30 KB) ≈ **<50 KB** | ~5× |
| Channels/connection | 100 | 1 | 100× |
| Presence msgs/sec | 20 | 1 track per 60 s/device + joins | ~20× |
| Presence keys/object | **10** | ≤5 devices/account | note: cap = 10 devices |
| Channel joins/sec | 100 | reconnect ≤1/s | 100× |

**Defensive rules:** lyrics frame >200 KB → drop lyrics from the frame (phone shows "No lyrics"
and a `lyrics.push` retry is skipped); queue already truncated to 100 (`kConnectQueueItemLimit`);
patch coalescing ≥500 ms already enforced (`kConnectPatchCoalesce`).

---

## 9. UI/UX

**Settings → Connect (connect_screen.dart) — new top section "Your devices":**
- Rows: platform icon + `name` ("DESKTOP-RIG", "Pixel 7 (…)"), online dot (presence), one-line
  now-playing ("▶ Never Gonna Give You Up" from that device's last patch), badge "this device".
- Row tap → **Control** (sets `targetDevice`, pushes remote screen) or menu: *Rename*, *Unlink*.
- Header button: **Link this device** (registers row + fetches/joins channel with secret).
- Existing "Direct LAN pairing (no account)" section stays beneath, for signed-out use.

**Remote screen (connect_player_screen.dart) — generalized:**
- Parameterize today's single-peer model (`ConnectProvider.remoteState`) as
  `stateFor(targetDeviceId)` + `command(action, to: targetDeviceId)`; default target = last used.
- "Playing on DESKTOP-RIG" chip → tap → device sheet (switch control target live).

**Laptop side:** same "Your devices" section (it's the same binary) — laptop can now open a
remote view of the phone: **laptop controls phone** (the missing half of the matrix), reusing
the identical remote screen (desktop layout will get the same controls; the widget already
uses responsive/full-screen patterns).

**Badge/status:** `ConnectStatus` gains relay meaning — `online` if LAN *or* relay peer present;
offline only when neither. Settings Connect section header subtitle reflects
"account linked · 2 devices".

---

## 10. File-by-file implementation plan

**New files (4):**

| # | File | Description |
|---|---|---|
| 1 | `lib/services/connect_relay.dart` | Supabase channel wrapper: join/leave `connect:<uid>:<secret>`, send wrapper (`from/to/frame`), inbound demux (`to` filter), presence track/sync → online map, auth-state lifecycle (join on signedIn, leave on signedOut), reconnect hooks. No Flutter imports beyond `debugPrint`. |
| 2 | `lib/services/connect_session.dart` | Transport-agnostic request/response lifted from ConnectClient: `_pending` map, `_nextId`, `request(frame, {to, timeout})`, `failPending(reason)` — used by LAN client and relay. Also `ConnectCommandTarget` (apply `cmd` → `PlayerProvider`, memo of recent cmd ids) and `ConnectStateBuilder` (listener + coalesce + tick + per-sender seq) — both extracted from ConnectServer. |
| 3 | `lib/services/connect_cover_cache.dart` | `ensureUploaded(track) → Future<url?>`: `buildCoverKey` memo in prefs (JSON map cap 100), `CloudinaryService.uploadCover` for local/ID3 bytes, folder `spotilark/connect`; immediate patch with `coverUrl:null` then follow-up patch when upload lands. |
| 4 | `test/connect_relay_test.dart` | Pure tests: wrapper encode/decode, routing filter, session req/resp over fake transport, cmd idempotency memo, seq-dedupe per sender, cover memo cap, transport-selection matrix. |

**Modified files (8):**

| # | File | Change |
|---|---|---|
| 5 | `lib/services/connect_client.dart` | Extract session/heartbeat pieces to ConnectSession (LAN behavior byte-identical); expose `deviceId` via SettingsService helper; `ytSearch/ytResolve` gain relay fallback when WS down |
| 6 | `lib/services/connect_server.dart` | Extract command dispatch + state builder into ConnectSession (server keeps calling them — pure refactor); cover URL: if account-linked → Cloudinary URL else existing `/c/` URL |
| 7 | `lib/providers/connect_provider.dart` | New state: `targetDevice`, `accountDevices`, `accountOnline`, `relayStatus`; methods `linkAccount/unlinkDevice/switchTarget/setDeviceName`; wires ConnectRelay to ConnectSession; status = LAN ∥ relay |
| 8 | `lib/services/settings_service.dart` | `getOrCreateDeviceId()` (moves lazy gen out of ConnectClient), `connectChannelSecret` cache (mirror of DB value), `connectTargetDeviceId` |
| 9 | `lib/services/supabase_service.dart` | Fix/extend `registerDevice` (upsert by `device_id`, real platform, `channel_secret` bootstrap), `fetchDevices` returns linked rows, `unlinkDevice`, `rotateChannelSecret` |
| 10 | `lib/services/youtube_service.dart` | Branch order: cache → LAN `yt.search` → **relay `yt.search`** → Render → Edge (any failure falls through — "Connect can never make search worse" preserved) |
| 11 | `lib/screens/connect_screen.dart` | "Your devices" section (§9) above LAN pairing |
| 12 | `lib/screens/connect_player_screen.dart` | Parameterize target device (state + command routing); device switcher on the "Playing on" chip |

**Not modified (deliberately):** `player_provider.dart`, `audio_handler.dart`, `pubspec.yaml`
(verify `realtime_client 2.7.3` supports `RealtimeChannelConfig(private:…)` only if doing the §6
upgrade; otherwise untouched), LAN protocol semantics, `connect_protocol.dart` (gains zero
breaking fields — wrapper is outside the envelope).

**Refactor safety:** steps R1 (§11) is a *pure extraction* — LAN Connect must stay green
(135/135 protocol tests + manual pair test) before any relay code lands.

---

## 11. Implementation order

- **R1 — Extract (no behavior change):** `ConnectSession` + `ConnectCommandTarget` +
  `ConnectStateBuilder` out of client/server; existing tests still pass; LAN E2E unchanged.
- **R2 — Relay core:** `ConnectRelay` + provider wiring + SQL run once → two signed-in devices
  exchange `state.patch`/`cmd` on one account over the internet.
- **R3 — Registry + UI:** devices table helpers, "Your devices" section, target parameterization
  of the remote screen → laptop⇄phone control matrix complete.
- **R4 — Remote assets:** Cloudinary cover publishing + `yt.search` relay fallback.
- **R5 — Polish:** presence lifecycle (app resume → force rejoin; `connectivity_plus` reuse),
  rename/unlink/rotate-secret, degraded status copy, soak test.

---

## 12. Edge cases

| Case | Behavior |
|---|---|
| Signed out | Relay never starts; today's LAN PIN flow only; registry hidden behind a "Sign in to control devices anywhere" hint |
| Sign-out mid-session | leave channel + `bye` to peers; remote screens flip to offline; LAN pairing survives |
| Different accounts on two devices | Different topics — no cross-talk (plus RLS/secret) |
| Android app backgrounded | OS may suspend the socket → presence `leave` marks it offline; on resume, `rejoin` + re-`track()` (hook `didChangeAppLifecycleState` + `connectivity_plus`, mirroring SyncService) |
| Both pipes live to the same peer | Duplicate patches deduped by `(from, seq)`; commands sent once, on the preferred pipe |
| Relay command timeout (sender) | Retry once on same pipe only (idempotency memo guards double-apply); never auto-failover to the other pipe for `cmd` (avoid double-send) |
| Supabase down | Relay degrades (status chip); LAN path unaffected; search falls to Render/Edge |
| Device rename/unlink from other device | Registry row updates; unlink pushes `bye` → target cleared on peers |
| Phone controls laptop while laptop plays local file | Works anywhere — cover via Cloudinary, lyrics via `lyrics.push`, audio stays on the laptop |
| >10 presence keys (free cap) | 11th device's `track()` rejected — surface "unlink old devices" in UI (cap documented) |
| Queue >500 | Existing truncation (first 100 + `total`) reused |
| Cover upload fails | Patch ships with `coverUrl:null` → placeholder; retried on next patch (memo only written on success) |

---

## 13. Test plan

**Automated (no network):**
1. `connect_relay_test.dart` — §10 #4 list (wrapper, routing, session, idempotency, dedupe, cover memo, transport matrix).
2. Existing suites must stay green: connect_protocol + groq etc. (135/135, 148/148 as of R1 baseline), full `flutter test` at the 922/66 baseline; `dart analyze` at 9 errors/77 warnings.

**Manual E2E (two devices, DIFFERENT networks — phone on mobile data):**
1. **Link:** laptop + phone signed into the same account → both show "Your devices" with green dots.
2. **Matrix:** phone pauses/seeks/laptop's local file (cover + lyrics appear remotely via Cloudinary/`lyrics.push`); laptop opens phone's remote view and skips the phone's queue; both remotes stay in sync.
3. **Search proxy:** yt.search from phone while LAN is OFF → laptop console logs the spawn → results render; kill laptop → Render/Edge fallback timing ≈ today.
4. **Lifecycle:** background the phone 30 s → laptop sees offline dot → resume → online ≤5 s; kill/relaunch either side; toggle Wi-Fi↔mobile data mid-song.
5. **Security:** second account on a 3rd device cannot list devices or join the topic; unlink a device → immediate `bye`; rotate secret → old topic dead.
6. **Regression:** sign out entirely → LAN PIN pairing + all non-Connect flows byte-identical.

**Soak:** 30 min remote session — watch free-tier "Realtime Events" report stays ≪ 100/s, no
duplicate cmd application, no presence flapping, no timer leaks.

---

## 14. Deferred

1. **Tailscale** (from CONNECT_DESIGN §9) — still valid as the *LAN* off-network path (and for a
   future local-file **audio** streaming v2, where a direct WireGuard link beats any relay);
   adjacent small fix worth doing independently: derive the LAN cover URL's host per-client from
   the upgrade request's Host header (connect_server.dart:1268 embeds the LAN IP today).
2. **Phone as LAN server** (phone binds a port → direct LAN without Supabase at all).
3. **Offline "last played" from `devices` playback columns** (updatePlaybackState) as device-picker polish.
4. **QR / invite links** for linking (needs `qr` package — still zero-dep constrained).
5. **Private-channel flip** (§6 upgrade) once plan availability is confirmed.
6. **Audio across the internet for local files** — would need upload (Cloudinary 100 MB cap) or
   a NAT-traversing file server; explicitly out of scope (audio never crosses in v1/v2 relay).

---

## 15. Risks / unknowns

1. **realtime_client 2.7.3 API details** (Dart `channel()`, broadcast `send`, presence `track`
   shapes, `private:` config availability) — verify against the installed package's source during
   R2; the public API has been stable across 2.x but exact method names must be confirmed, not assumed.
2. **Channel-secret bootstrap ordering** — two devices linking simultaneously could generate two
   secrets; resolve with "lowest device_id wins" + re-read, or a single `account` row keyed by uid
   (prefer a `connect_secrets(user_id PK, secret)` row — cleaner than per-device rows; fold into §7 SQL).
3. **Presence leave latency** on hard-killed sockets (offline dot lag up to ~30 s worst case) —
   presence is server-driven but TCP death isn't instant; mitigate with the 60 s re-`track()`.
4. **Cloudinary sign edge fn dependency** — cover upload for relay depends on
   `cloudinary-sign` (existing, but it's a live function; failure mode = placeholder covers).
5. **Free-tier monthly volume** — trivial for control traffic; watch the payload report if lyrics
   frames ever grow (§8 defensive rule).
