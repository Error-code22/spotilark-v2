# M13 — Live rooms (listen together, friends on any device)

**Status: PLANNED (design locked 2026-12-17).** Nothing built yet. Build from
this file; it is meant to be skimmed, not re-discussed.

---

## 0. TL;DR

A **Live** destination: you open a room, friends join with a 6-character code
(or a LAN discovery tap / QR) and everyone hears the same song at the same
time. Control rides the existing Connect frame protocol (LAN WebSocket, or the
Supabase Realtime relay for remote friends) as a new room layer on the Connect
host. Audio is never sent through Supabase:

- **Online track (YouTube):** every device streams the same
  `youtube:<videoId>` itself. The room syncs identity and clock only.
- **Host's local file, same Wi-Fi:** guests stream it from the host's existing
  `/media/<grant>/<trackId>` endpoint (M12, `Range` mandatory).
- **Host's local file, relay guest:** not streamable in v1. The guest sees
  "Join the same Wi-Fi to hear this track." and the host sees a hint that
  friends outside the Wi-Fi cannot hear local files.

Sync: the host is the clock. `roomState` frames carry `playing`,
`positionMs`, `serverTimeMs` and a monotonic `seq`; a guest computes
`target = positionMs + (serverNow - serverTimeMs)` while playing and seeks
when drift exceeds 750 ms.

Build order: **L1 LAN room core -> L2 local files over LAN + polish -> L3
relay rooms.**

---

## 1. What it is / is not

**Is:** private, code-gated listening rooms. One host plus N guests. The
host's player is the room player; guests' devices follow play, pause, seek and
track changes. Live listener list; host can kick, rotate the code or end the
room. LAN rooms work signed out; relay rooms work across networks with an
account. Works with either device as host (PC or phone — both host roles ship).

**Is not:** voice or text chat. Not public room discovery. Not video sync
(rooms are audio: if the host plays a video, the room stays silent). Not a
general remote control — a room guest is scoped to the room and cannot control
the host's device. Not a streaming relay, not sync, not backup.

---

## 2. Locked decisions

| # | Decision | Why |
|---|---|---|
| 1 | **Room layer on Connect, no second server.** New capability `live-room` (kebab-case, like the rest). Reuse `LanConnectHostTransport` (:8787, `/connect`, `/media/`), the relay transport, `MediaTokenStore`, and `ConnectPlaybackBridge`. Do **not** bump `connectProtocolVersion` (stays `1`). | The host, the `/media/` range server and the relay already exist. Unknown frame types already decode to `ConnectUnknown`, so additive frames cannot crash an older peer. |
| 2 | **Host is the single source of truth for playback.** Guests receive state; they send no transport commands in v1. | Half the sync problem disappears if there is one playhead. Guest control is a reserved future frame (`roomCommand`), not L1. |
| 3 | **Two transports, one code UX.** LAN room: host listens on 8787, room code + UDP discovery on 8788 gives the live list and code-to-address lookup; join opens the WS and sends `roomJoin`. Relay room: host creates a `live_rooms` row; any signed-in account can join by code; frames travel on the private topic `live:<roomId>`. When a host offers both, LAN is preferred (same rule as Connect: phone probes LAN first). | Same room semantics on both; LAN stays account-free and low-latency, relay is the remote fallback. |
| 4 | **Join codes are 6 characters** from a 31-character unambiguous alphabet (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`, no 0/O/1/I/L), displayed as `K7M 2QX`. Entry is case-insensitive and auto-uppercases. One active room per host; **Rotate code** invalidates the old code immediately. Failed joins are rate-limited: 5 wrong codes per minute per device, then a 30 s lockout. | Typeable, shareable, not a dictionary word. 31^6 is about 887 M combinations, so rate limiting makes guessing pointless. |
| 5 | **Room guests are a restricted role, not paired devices.** A successful LAN `roomJoin` promotes that socket to a room-guest session with: receive `roomWelcome`/`roomState`/`roomClosed`, a scoped `mediaGrant`, and nothing else. It cannot send `command`, `playTrack`, `libraryPage`, `recognize`, `resolve` or `openTrack`. On relay, membership is a `live_room_guests` row scoped to the `live:<roomId>` topic. | A room code must never become a way to control the host's device or browse its library. |
| 6 | **Audio is never relayed through Supabase.** Online track -> every guest resolves and streams the same `videoId` itself. Host local track -> LAN `/media/` only. Relay + local -> guest is silent with an honest banner; host sees a hint that remote guests cannot hear local files. No transcoding, no upload, no relay bytes. | Supabase Realtime is a free-tier control channel, not a CDN. M12 already decided `/media/` is LAN-only; that decision holds. |
| 7 | **Guest playback uses the existing single audio engine.** On join the guest's own queue/index/position/shuffle/repeat are saved in memory; the room drives playback through the existing `AudioEngine`. On leave the room playback stops and the guest's own queue is restored, paused. | One audio engine only (PLAN §3 rule 5). The guest keeps their place. |
| 8 | **Room lifetime.** LAN room ends when the host taps **End room**, Connect listening stops, or the app dies. Relay room sets `closed_at`; `expires_at` is created + 6 h; host refreshes `last_seen_at` on every state frame. A guest declares the room ended after 15 s (relay) or a closed socket (LAN) and stops playback. Leaving the Live screen does not end the room while audio plays. | Rooms should not be zombies, and should not survive the party. |
| 9 | **No local DB schema change.** Rooms live in memory; identity/settings reuse `ConnectStore`. Supabase gets one migration only in L3. | There is nothing to remember across app restarts: a room the host is not hosting no longer exists. |
| 10 | **Live is a destination, not a library tab.** Mobile: a broadcast icon action in the Library header pushes `/live`. Desktop: a `Live` item in the sidebar pushes the same route. | Matches how `/identify` and `/search` are pushed screens; identical on both platforms. |

---

## 3. Topology

```
LAN (same Wi-Fi)

 Phone B (guest)                              PC or phone A (host)
   Live tab -> enter code K7M 2QX               Live tab -> Open your room
   UDP 8788 "who has K7M2QX?"  ───────────►     host answers hostIp:8787
   WS /connect  hello (capabilities)  ────►     LAN host transport
   roomJoin {code}  ─────────────────────►      role = roomGuest
   ◄────────────  roomWelcome {roomId, state, listeners}
   ◄────────────  mediaGrant {token, expiresAtMs}   (scoped to room queue)
   ◄────────────  roomState {seq, serverTimeMs, playing, positionMs, track}   1 s
   GET /media/<token>/<trackId> (Range) ──►     :8787 /media/...   (local track only)
   ping / pong {sentAtMs, serverTimeMs} ◄─────►  clock offset estimate

   Online track: guest resolves youtube:<videoId> itself; nothing audio crosses LAN.

Realtime relay (friends anywhere)

 Guest (any account)                         Host (signed in)
   live_room_join(code) -> RPC -> roomId        live_room_create(code, ...) -> roomId
   subscribe private topic live:<roomId>  ◄──►  subscribe private topic live:<roomId>
   ◄────────────  roomState frame broadcast {from, frame}   4 s + on change
   live_room_leave / live_room_kick / live_room_end RPCs
   Audio: online track only, each device streams the same videoId itself.
```

The LAN room's frames are the same JSON `{v,type,payload}` envelopes Connect
already uses. Relay rooms wrap them in the existing broadcast envelope:
`{from, to?, frame}` with `from` = host device id so guests drop their own
echoes.

---

## 4. Protocol additions (`connect_protocol.dart`)

### 4.1 Capability

```dart
static const liveRoom = 'live-room';
```

Add `liveRoom` to `ConnectCapabilities.all`; **not** to `legacy` (the v1 trio
fallback for a peer that omits `capabilities`). No protocol version bump.

### 4.2 Frames (v1 envelope: `{v,type,payload}`)

```json
{"type":"roomJoin","payload":{"code":"K7M2QX","displayName":"Sam"}}

{"type":"roomWelcome","payload":{
  "roomId":"7f0c...","code":"K7M2QX","hostName":"Droner's PC","role":"guest",
  "listeners":[{"id":"dev_a","name":"Droner","isHost":true},
               {"id":"dev_b","name":"Sam","isHost":false}],
  "state":{"roomId":"7f0c...","seq":1,"serverTimeMs":1795000000000,
           "playing":false,"positionMs":0,"durationMs":214000,
           "track":null,"listeners":[]}}}

{"type":"roomState","payload":{
  "roomId":"7f0c...","seq":42,"serverTimeMs":1795000000000,
  "playing":true,"positionMs":41230,"durationMs":214000,
  "track":{"source":"local","id":"8123","title":"...","artist":"...",
           "durationMs":214000,"artUrl":null},
  "listeners":[{"id":"dev_a","name":"Droner","isHost":true},
               {"id":"dev_b","name":"Sam","isHost":false}]}}

{"type":"roomClosed","payload":{"reason":"ended"}}
```

- `RoomTrack.source` is `local` or `youtube` in v1. `local.id` is the host
  library track id (decimal string). `youtube.id` is the videoId. Never a file
  path. `artUrl` is sent only when it is a public URL (YouTube still); local
  covers use the placeholder in v1 (no `/art/` endpoint yet, M12 §15).
- `roomClosed.reason` values: `ended`, `kicked`, `expired`, `hostLeft`.
- `seq` is monotonic per room. Clients drop any state with `seq` <= the last
  applied one (the same rule as `ConnectState.stateSeq`).
- `serverTimeMs` is the host wall clock when the frame was built; `positionMs`
  is the playhead at that instant. While `playing`, guest target position at
  guest local time `t` is `positionMs + ((t + clockOffset) - serverTimeMs)`.
- `ConnectPong` gains an optional `serverTimeMs` field (host clock when the
  pong was sent). Old peers ignore it. Guests estimate `clockOffset` from
  ping/pong at most every 5 s and keep the lowest-RTT sample of the last 5.
- `roomCommand` is **reserved, not sent** in v1 (see §15).
- Relay kick event: `live_kick` on the `live:<roomId>` topic with
  `{to: guestDeviceId}` (mirrors `connect_kick`), sent together with marking
  the guest row removed.

### 4.3 Limits

| Check | Value | Failure |
|---|---|---|
| Code format | `^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$`, case-insensitive on entry | `badCode` |
| Join attempts | 5 wrong codes / min / device, then 30 s lockout | `rateLimited` |
| LAN listeners | 16 guests + host | `roomFull` |
| Relay guests | 8 (free-tier fan-out) | `roomFull` |
| `displayName` | 32 chars, trimmed, fallback "Listener" | truncated |
| `roomState` broadcast | LAN 1 s (reuse `connectStateTick`); relay 4 s (reuse `connectRelayStateInterval`); immediately on play/pause/seek/track/listener change (300 ms debounce) | — |
| State frame size | under 4 KB without listeners; listeners capped at 17 names | drop extra fields |
| Room lifetime | relay `expires_at` = created + 6 h; guest dead after 15 s silence (relay) | `expired` |
| Clock ping | every 5 s while in a room | keep last offset |

---

## 5. Sync and playback rules

### 5.1 Host

- The host keeps playing normally, from anywhere: library, search, queue,
  online. A `LiveRoomHostController` (Riverpod `Notifier`) owns the room and
  builds `roomState` from the host playback snapshot every tick and on every
  change. It does not touch the audio engine.
- Opening a room starts the LAN Connect host automatically if it is not
  listening (the tap is the consent). Relay hosting starts only when
  **Allow remote friends** is on and the account is signed in.
- Existing `_HostSession` gains `role: paired | roomGuest`. Outbound
  `roomState` goes to every room-guest session; paired peers ignore it.
  Inbound frames from a room guest are accepted only for `roomJoin`, `ping`,
  `pong`, `roomLeave`; anything else is dropped (and counted).
- Host advances queue/track ends as usual: the next `roomState` carries the
  new `track`, `seq`, `serverTimeMs`, `positionMs`.

### 5.2 Guest

A `RoomGuestController` holds the connection and applies snapshots:

1. `roomWelcome` -> store `roomId`, `listeners`, first snapshot.
2. Snapshot with a new track -> stop current playback, build the source:
   - `youtube`: resolve and play `youtube:<videoId>` with the existing
     resolver/engine path.
   - `local`: only over LAN. Build
     `http://<host>:8787/media/<mediaGrant.token>/<trackId>`.
   A relay-only guest with a local track stays silent and shows the banner.
3. Apply transport: if `playing`, ensure playing; if paused, pause.
4. Align: seek when `|actual - target| > 750 ms` and at least 1.5 s since the
   last seek (never seek-thrash). While paused, align only when off by
   > 250 ms. Seek to the live target, not the stale snapshot value.
5. Show a small "Syncing" chip while a correction is in flight.
6. Track end / next track comes from the host's next state, never from the
   guest's own auto-advance. Guest queue UI is read-only with the host's
   queue when supplied; transport buttons are disabled with the copy in §9.
7. On leave/`roomClosed`: disconnect, stop playback, restore the saved own
   queue + index + position, paused.
8. On background/resume (Android): audio_service keeps playing. The socket
   or Realtime subscription may pause; on resume re-send `roomJoin` (LAN) or
   re-subscribe (relay) and apply the latest state. 20 s without recovery
   leaves the room with the "lost connection" copy.

### 5.3 Clock and drift

- `clockOffset = serverTime - (t0 + rtt / 2)` from `ping`/`pong`; keep the
  sample with the lowest RTT in the window; re-estimate every 5 s.
- LAN drift is dominated by output latency (Bluetooth adds roughly
  150-300 ms on the guest). 750 ms correction is the visible-sync threshold;
  the first track change should land within about a second.
- `serverTimeMs` is host wall clock, not monotonic. Do not assume monotonic
  across host sleep; `seq` handles reordering.

---

## 6. Host side details

- **Discovery (UDP 8788).** Host binds `RawDatagramSocket` on
  `InternetAddress.anyIPv4` port 8788 (`reuseAddress`) while a room is open.
  Plain ASCII probes/responses, no JSON needed:
  - `SPOTILARK_ROOM?K7M2QX` -> `SPOTILARK_ROOM!K7M2QX:<ip>:8787:<hostName>:<nowPlaying>`
  - `SPOTILARK_ROOM?*` -> same line for the active room (one room per host).
  The Live tab probes `255.255.255.255` (plus each interface's broadcast
  address) every 2 s while visible; responders not heard for 10 s disappear
  from the list. Some routers/AP isolation block broadcast: the host sheet
  always shows the LAN address, and the join field accepts `code@ip:port` as
  the manual fallback.
- **Live side of the connect state.** `connectHostProvider` exposes whether
  listening is on; the Live controller reads it rather than starting a
  second server.
- **Notes for the host UI.** A remote friend joining while a local file
  plays sees `roomState` but cannot hear audio; the host sheet shows
  "Friends outside your Wi-Fi can't hear local files." whenever a relay guest
  is in the room and the current track is local.

---

## 7. Relay rooms (L3)

One new Supabase migration `supabase/migrations/20261217HHMMSS_live_rooms.sql`
(applied and recorded the same way as the earlier relay migrations).

### 7.1 Tables

`live_rooms`
- `id uuid primary key default gen_random_uuid()`
- `code text not null` — checked against the 6-char alphabet
- `host_user_id uuid not null references auth.users (id) on delete cascade`
- `host_channel_id uuid references connect_relay_channels (id) on delete set null`
- `host_device_id text not null`, `host_name text not null default ''`
- `created_at timestamptz not null default now()`
- `last_seen_at timestamptz not null default now()`
- `expires_at timestamptz not null default now() + interval '6 hours'`
- `closed_at timestamptz`
- partial unique index on `(code)` where `closed_at is null and expires_at > now()`
- partial unique index on `(host_user_id, host_device_id)` where `closed_at is null`

`live_room_guests`
- `room_id uuid not null references live_rooms (id) on delete cascade`
- `user_id uuid not null references auth.users (id) on delete cascade`
- `device_id text not null`, `display_name text not null default ''`
- `status text not null default 'active' check (status in ('active', 'removed'))`
- `joined_at timestamptz not null default now()`
- primary key `(room_id, device_id)`

`live_room_attempts` (rate limit)
- `device_id text not null`, `user_id uuid`, `attempted_at timestamptz not null default now()`
- no client access; pruned by the join RPC.

### 7.2 RPCs (all `security definer`, validated inputs, friendly error codes)

- `live_room_create(p_code, p_host_device_id, p_host_name)` -> row. Host account
  from `auth.uid()`; generates a free code if the desired one collides;
  fails with `alreadyHosting` when an open room exists for
  `(auth.uid(), p_host_device_id)`.
- `live_room_lookup(p_code)` -> `(room_id, host_name, created_at)` or null.
  Read-only, rate-limited with `live_room_attempts`.
- `live_room_join(p_code, p_device_id, p_display_name)` -> `(room_id, host_name)`.
  Rejects `closed`/`expired`/`roomFull` (8 active guests); re-join from the
  same device updates the existing row (used by reconnect); increments
  attempts on failure.
- `live_room_leave(p_room_id, p_device_id)` -> guest marks own row removed.
- `live_room_kick(p_room_id, p_device_id)` -> host sets guest row removed.
- `live_room_end(p_room_id)` -> host sets `closed_at` and removes guests.
- `live_room_heartbeat(p_room_id, p_now_playing?)` -> host updates
  `last_seen_at` (and optional now-playing title for lookup/discovery).

### 7.3 RLS and Realtime

- `live_rooms`: select/update/delete for `host_user_id = auth.uid()` only.
  Guests never read the table directly; they go through the RPCs.
- `live_room_guests`: host selects rows for own rooms; guest selects own
  rows; all writes via RPCs.
- `live_room_topic_allowed(p_topic text)` (security definer): accepts only
  `live:<uuid>`; allows the host while their room is open and not expired,
  or a guest with an `active` row for that room. Add `live topic read` and
  `live topic send` policies on `realtime.messages`, beside the existing
  `relay topic read/send` policies.
- After kick/end the guest row is removed / room closed, so RLS stops
  authorizing the topic; the host also sends `live_kick` so the guest's
  client tears down immediately instead of waiting for a timeout.

### 7.4 Relay transport

- `RelayConnectClientTransport`/host transport are not reused for guests
  (they are bound to the host's Connect channel and account). A small
  `RelayLiveGuestTransport` subscribes to `live:<roomId>` with the same
  `RealtimeChannelConfig(private: true)` and broadcast envelope
  (`from`/`to`/`frame`). Host side is a matching `RelayLiveHostTransport`
  created by the Live host controller when the relay room starts.
- `ConnectRelayApi` gains the room methods behind a new interface
  (`LiveRoomRelayApi`) so existing fakes stay untouched.

---

## 8. UI flow

Entry: mobile — broadcast icon in the Library header; desktop — `Live` in the
sidebar. Both push `/live` (`/live?code=...` opens the join sheet prefilled,
used by QR codes).

```
Live home
  empty:  "No rooms are live right now"
          "Open a room for friends to listen with you, or enter a code if someone invited you."
          [+ Open your room]   [Enter code]
  list:   LAN rooms heard on this Wi-Fi (host, now playing, listener count, Join)
  join:   6-char code field (auto-uppercase, grouped "K7M 2QX")   [Join]

Hosting
  code chip (K7M 2QX) | copy | QR | LAN address
  listeners list (host marked; kick on long-press / overflow)
  [Rotate code]  [Allow remote friends]  [End room]
  "You're live" in the Live tab; mini pill gains a Live badge

Guest in room
  now playing card (cover, title, artist, "Live in <host>'s room")
  listeners strip, small "Syncing" chip while correcting
  [Leave room]  (transport disabled; volume still works)
  banner when silent: "Join the same Wi-Fi to hear this track."
```

- QR payload is the 6-char code (the built-in scanner routes to
  `/live?code=...`); invite text is `Join my Spotilark room: K7M 2QX`.
- Hosting and joining are mutually exclusive on one device (opening a room
  while in a room asks to leave first; starting a second room is an error).
- The live mini pill badge is a small accent dot + `Live`, using the runtime
  accent colour (PLAN §3 rule 6), never a literal.
- Design polish follows the existing dark pill surfaces; no new package.

---

## 9. Error copy (exact strings)

| Situation | Copy |
|---|---|
| Empty Live tab | "No rooms are live right now" / "Open a room for friends to listen with you, or enter a code if someone invited you." |
| Unknown code | "No live room with that code." |
| Wrong-code lockout | "Too many tries. Wait a moment and try again." |
| Room ended | "This room has ended." |
| Host ended it | "The host ended the room." |
| Room full | "This room is full." |
| Kicked | "The host removed you from the room." |
| Relay guest + local track | "Join the same Wi-Fi to hear this track." |
| Host hint (relay guest + local track) | "Friends outside your Wi-Fi can't hear local files." |
| Signed out trying remote | "Sign in to join rooms from anywhere." |
| Guest taps transport | "Only the host can change what's playing." |
| Connection lost | "Lost the connection to the room. Reconnecting..." |
| Reconnect failed | "Couldn't reconnect to the room." |
| Discovery blocked | "Can't find rooms on your Wi-Fi? Ask the host for the code or scan their QR." |
| Starting a room while in one | "Leave your current room first." |
| Update required | "Update Spotilark on the other device to join live rooms." |

---

## 10. Settings

**Live**
- Allow remote friends (relay rooms) — **off by default**, requires sign-in.
- Show Live badge on the player — on by default.
- Max listeners shown read-only (LAN 16, relay 8).

No audio-relay setting exists in v1.

---

## 11. Security and privacy

- **The code is a capability.** 6 chars, rate-limited, rotatable, revocable
  by ending the room. Never logged; diagnostics show the room id, not the
  code.
- **Guests are scoped.** LAN room-guest sessions may only send `roomJoin`,
  `ping`, `pong`, `roomLeave`; `command`, `playTrack` (all trackRef kinds),
  `libraryPage`, `recognize`, `resolve`, `openTrack` are refused for that
  session role. Host gating is by session `role`, not by capabilities.
- **Media grants are scoped to the room.** `MediaGrant` gains a scope:
  `full` (M12 paired peer, unchanged) or `room(roomId, allowedTrackIds)`.
  A room guest's `/media/` request succeeds only for track ids currently in
  the room's queue/now playing; anything else is 403/404. The allowed set is
  updated as the host's queue changes; tokens are revoked on leave/kick/end.
- **No library browsing via rooms.** `libraryPage` stays paired-only; local
  room state carries only the current track's metadata.
- **Relay:** RLS-only, as with accounts; guests never see the host's Connect
  channel, other rooms, or other guests' emails. Display names are
  user-entered, 32 chars max. Code lookup/join are RPC-only (no direct table
  select by code), so REST cannot enumerate live codes.
- **No telemetry, no audio bytes to Supabase,** no file paths in room frames.
- **Kick/leave is immediate:** LAN closes the guest socket and revokes its
  grants; relay removes the guest row, emits `live_kick`, and the host drops
  the guest from the next state.

---

## 12. Testing

| Test | Covers |
|---|---|
| `room_code_test` | alphabet has no ambiguous chars, length 6, case-insensitive parse, grouping, rate-limit counter |
| `room_protocol_test` | round-trip of the four frames, lenient decoding, unknown fields, relay envelope `from`/`to` |
| `room_sync_test` | target position math, drift thresholds (750/250 ms), no seek-thrash under 1.5 s, stale `seq` dropped, clock-offset lowest-RTT sample |
| `live_host_controller_test` | open/end, rotate code, kick, listener list, role gating (roomGuest cannot command/browse), room ends when host stops listening |
| `live_guest_controller_test` | apply snapshot, track change, reconnect/rejoin, restore own queue on leave, relay+local -> silent banner |
| `lan_room_discovery_test` | UDP probe/response over loopback, wildcard list probe, manual `code@ip:port` |
| `media_room_scope_test` | room-scoped grant allows only queue ids, revoke on leave/kick, full grant unchanged |
| `live_rooms_rpc_test` (SQL role-simulation) | create/lookup/join/leave/kick/end, cross-account join, rate limit, expiry, RLS on tables and `live:` topic |
| `live_screen_test` (widget) | every state in §8 and every string in §9 |
| Manual | phone + PC + phone on one Wi-Fi; remote relay room with an online track; local track over relay -> banner; kick/leave/end; Wi-Fi drop mid-track; host rotates code |

---

## 13. Build order

| Slice | What lands | Demo |
|---|---|---|
| **L1** | `live-room` capability, room frames, host room mode + guest role gating, UDP discovery, guest controller + clock sync, `/live` route with Live home, join-by-code, host sheet, guest room; **online (YouTube) tracks sync** | Two devices on the same Wi-Fi hear the same YouTube track in sync through a room code |
| **L2** | Room-scoped `mediaGrant` + `/media/` for room guests over LAN, local host tracks in rooms, QR/share, Rotate code, Live badge on the mini pill, restore-own-queue on leave, reconnect/resume, desktop parity | Host plays a local file; guests on the same Wi-Fi stream it and scrub; leave restores their own queue |
| **L3** | `live_rooms` migration + RPCs + RLS + `live:<roomId>` topic, relay live transports, **Allow remote friends** toggle, liveness/expiry/rate limits, remote copy | A friend on another network joins by code and hears a YouTube track in sync; local track shows the honest banner |
| **L4** (future) | `roomCommand` guest requests / open controls, public rooms list, remote local-file audio relay | — |

Each slice is independently committable and leaves the app working.

---

## 14. Out of scope (do not drift into these)

- Voice chat, text chat, reactions, or a room chat UI.
- Public room discovery, recommendations, followers or badges.
- Audio through Supabase or any hosted relay; transcoding; uploads.
- Guests controlling host playback in v1 (skip, queue, seek) — reserved
  `roomCommand` only.
- Video sync, multiple rooms per device, hosting while in a room, room
  history/persistence across app restarts.
- Join by account friend list (code only in v1).

---

## 15. Future

- `roomCommand`: guest skip/queue requests, or an "everyone can control"
  room toggle. The frame name is reserved now so no protocol bump is needed.
- Public rooms ("Live now") on the relay, if real demand exists.
- Remote local audio: an opt-in room relay/tunnel or R2 share (only if the
  licensing story is clean).
- Artwork endpoint `/art/<token>/<albumId>` (M12 §15) so guests see local
  covers.
- Co-host / host handoff.

---

## 16. Verify on device before trusting

1. UDP broadcast 8788 between two Android phones and a Windows PC on the same
   router, plus a guest Wi-Fi with AP isolation (discovery fails -> manual
   `code@ip:port` works).
2. Phone backgrounded under `audio_service` while in a room: does the WS
   survive, does playback stay aligned, does rejoin on resume work?
3. Real drift on LAN vs relay (10 minutes): is 750 ms right, or too tight/loose
   with Bluetooth output latency? Watch target vs actual on two devices.
4. `just_audio` seek latency on HTTP `/media/` with `Range`: how long until a
   track change lands within a second?
5. YouTube track on two devices: same videoId resolves to comparable streams;
   what happens if one device gets a different rendition or a format error?
6. Realtime free-tier budget: 4 s state + presence for 3 guests over 30 min.
7. Kick on relay: after the guest row is removed, does the subscriber stop
   receiving immediately, or does `live_kick` have to do all the work?
8. Room-scoped media grant: confirm a guest gets 403/404 for a track id not
   in the room queue.
9. Rate limit: 5 wrong codes lock out a device without annoying a normal typo.

## Implementation note - prefer LAN over relay for same-Wi-Fi guests (2026-12-20)

- Host LAN discovery responses include optional `onlineRoomId`; the Live home screen hides any "Live now" relay row whose host is already discovered under "Rooms nearby" (matched by online room id, then host name for UDP/older hosts). Guests on the host's Wi-Fi therefore join the LAN room and can hear host-local files; remote guests still see and use "Live now".
- A guest who manually joins by the long online invite code is still on the relay transport; the local-file banner now explains that the file is only streamable by guests on the host's Wi-Fi and points same-Wi-Fi users to "Rooms nearby".
