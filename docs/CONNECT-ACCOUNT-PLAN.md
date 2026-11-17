# Connect accounts — implementation plan (2026-11-17)

This is the approved pivot from the anonymous + channel-secret relay to a
real-account relay. It is the contract for the parallel workstreams. Read this
before touching code.

## Status (2026-11-17 — implemented)

Everything in this plan is implemented, applied and tested.

- **DB v2** — `supabase/migrations/20261117120000_connect_accounts.sql`:
  account-owned channels, hashed 10-minute single-use pairing tokens,
  `pending`/`active`/`blocked` memberships, approval RPCs, active-only RLS,
  anon access revoked. Applied through the Management API and ledger-recorded;
  19/19 role-simulation checks passed, six email users preserved.
- **DB v3 (session binding)** —
  `supabase/migrations/20261117130000_connect_session_binding.sql`: members
  carry the auth `session_id`; the topic/member helpers require an `active`
  row for the current session, so a new sign-in session needs a fresh QR and a
  new PC approval. Applied and ledger-recorded; 18/18 checks passed.
- **App** — `lib/core/auth/*` (pure-Dart Supabase email/password auth),
  `lib/features/connect/data/connect_relay.dart` (`ConnectRelayApi`),
  `lib/features/connect/data/relay_connect_transport.dart` (client/host
  transports + composite LAN+relay host), the host/client controllers, the
  Connect screen and the reusable sign-in card.
- **Project settings** — anonymous sign-ins disabled
  (`external_anonymous_users_enabled = false`), `mailer_autoconfirm` left on.
- **Tests** — 95 account/Connect tests (15 auth, 17 QR, 16 store, 9 sign-in, 29
  service, 9 screen); the full suite is 368 passing tests.
- **Still open** — the on-device round trip: restart the Windows and Android
  `flutter run` instances and verify the QR scan, sign-in, PC approval and
  remote control. Cross-account invites, LAN encryption and Send-to-PC
  downloads are later slices.
- **Deliberate divergences from the plan text** — `is_active` was dropped
  outright instead of being kept as a generated compatibility column; the v3
  session-binding migration was added on top of v2; `AccountController.build`
  does not auto-restore (the Connect screen calls `restore()` once), so tests
  stay deterministic; and the pure-Dart gateway supplies a small in-memory PKCE
  storage because `supabase_flutter` is not used.

## Decisions (approved by the user)

1. **LAN Connect stays account-free.** Offline v1, local playback and LAN
   pairing must work signed out. Only the relay (remote) path requires an
   account.
2. **Same account on PC and phone for v1.** A different account cannot control
   the PC. Family/friend invites are a later slice.
3. **The PC approves every new phone.** Redeeming a pairing code creates a
   `pending` membership; the PC shows Allow/Deny. Only `active` members can
   subscribe or send.
4. **Reusable sign-in UI inside Connect now**, app-wide account shell later.
5. The QR carries a **short-lived, single-use pairing token**, never a
   long-lived secret. A leaked QR + PC approval is what grants access; the
   account session alone is not enough to join silently.
6. The account is the authority. Device ids are labels, not credentials.
7. LAN is preferred. The phone probes the LAN address first and falls back to
   the relay. The UI says Local or Relay.

## Non-goals for this slice

- Cross-account invites / shared PCs.
- App-wide profiles, avatars or account settings outside Connect.
- Using `supabase_flutter` (adds native plugins). Use the existing pure-Dart
  `supabase` package.
- Changing the LAN wire protocol or LAN pairing code.

## Security model

- PC signs in as account A, creates/reuses one channel per PC device:
  `connect_relay_channels(owner_user_id = A, host_device_id = PC)`.
- Phone signs in as account A, redeems a pairing token. The database checks
  `auth.uid() = channel.owner_user_id`, creates a `pending` member with
  `user_id = A`, and returns the channel id. A different account is rejected.
- The PC lists pending members, then calls approve/deny. Approve sets
  `status = 'active'`. Only active members pass the Realtime topic policy.
- The phone polls its own membership row while waiting. Once active, it
  subscribes to the private topic and sends frames. No secret is needed: RLS
  already proved membership.
- PC unpair = delete membership + kick the live peer. A phone that re-pairs
  needs a fresh QR token and PC approval again.
- Phone unpair = delete its own membership (best effort) + clear the local
  pairing. LAN token, if any, is dropped with the pairing.
- Anonymous sign-ins are disabled and `anon` grants are revoked.

## Free-tier budget

Realtime messages are the scarce free-tier resource. The host currently sends
a state frame every second. For relay peers, throttle state to
`connectRelayStateInterval = Duration(seconds: 4)`. LAN peers keep 1 s. Commands
force an immediate state push. The phone may interpolate the progress bar
locally; correctness never depends on it.

The host polls pending members over REST every 2 s while the relay runs (not
Realtime). Pairing polls are short-lived.

## Database (migration v2)

New file: `supabase/migrations/20261117120000_connect_accounts.sql`.
Apply remotely through the Management API using the existing helper
(`%LOCALAPPDATA%\Temp\opencode\sb.ps1`), then record the ledger row exactly as
the earlier relay migration did. Never print the PAT or service-role key.

### Tables

`connect_relay_channels`
- keep `id`, `owner_user_id`, `created_at`, `revoked_at`.
- add `host_device_id text not null default ''`.
- drop `secret` (unused; no production rows).
- partial unique index on `(owner_user_id, host_device_id)` where
  `revoked_at is null and host_device_id <> ''`.

`connect_relay_members`
- add `status text not null default 'active'`
  check in (`pending`, `active`, `blocked`).
- add `email text not null default ''`, `approved_at timestamptz`.
- replace `is_active` with `status` (no production rows). If convenient keep
  `is_active` as a generated `status = 'active'` column for old readers, but
  new code must use `status`.
- keep `(channel_id, device_id)` unique.

`connect_relay_pairings` (new)
- `id uuid primary key default gen_random_uuid()`
- `channel_id uuid not null references channels on delete cascade`
- `token_hash text not null unique` (sha256 hex of the raw token)
- `expires_at timestamptz not null`
- `used_at timestamptz`
- `created_at timestamptz not null default now()`
- RLS enabled, **no direct policies**; only RPCs touch it.

### Helpers / policies

- `connect_relay_is_member(channel_id)` requires an `active` row for
  `auth.uid()`.
- `connect_relay_topic_allowed(topic)` requires an active membership.
- channels: select/update/delete only `owner_user_id = auth.uid()`. Inserts go
  through the create RPC.
- members: select own row (`user_id = auth.uid()`) or channel owner.
  delete own row or channel owner. No direct insert/update; RPC only.
- commands/state: active member only.
- pairings: no direct access.

### RPCs (security definer, search_path = public, pg_temp)

- `connect_relay_create_channel(p_device_id, p_display_name, p_platform)`
  returns uuid. Owner check via `auth.uid()`. One channel per
  `(owner, host_device_id)`; reuses if present.
- `connect_relay_ensure_host_member(p_channel_id, p_device_id, p_display_name,
  p_platform)` returns void. Owner check; upserts the host member `active`.
- `connect_relay_create_pairing(p_channel_id)` returns text. Owner check.
  Generates 32 random bytes as 64 hex chars, stores sha256 hash, expires in
  10 minutes, invalidates older unused tokens for the channel. Returns raw
  token (only the QR sees it).
- `connect_relay_redeem_pairing(p_token, p_device_id, p_display_name,
  p_platform)` returns uuid. Signed in; token hash exists, unused, unexpired;
  channel not revoked; `owner_user_id = auth.uid()`; member limit 10.
  Marks the token used; inserts/updates the phone member `pending` with the
  JWT email. Existing `active` row returns the id. Existing `blocked` row
  raises.
- `connect_relay_approve_member(p_channel_id, p_device_id, p_allow)` returns
  void. Owner check; sets `active`/`blocked`, `approved_at = now()`.
- Phone status polling uses a normal select of its own member row.
- Phone unpair uses a normal delete of its own member row.
- Host unpair uses a normal delete of the member row (owner policy).

### Grants

- `revoke all ... from anon` on every relay table and RPC.
- `authenticated`: select/update/delete on channels (owner RLS), select/delete
  on members, select/insert/update/delete on commands/state, execute on new
  RPCs.
- No direct grants on pairings.

### Project settings

- Disable anonymous sign-ins (`external_anonymous_users_enabled=false`).
- Clean up anonymous users and any relay test rows.
- Keep the six email users.
- Verify email-confirmation setting and report it (do not change it).

### SQL verification

Simulate roles with `set local role authenticated` and
`set local request.jwt.claims = '{"sub":"<uuid>","email":"..."}'::text`
(the earlier relay audit did this). Prove:
1. Owner A can create a channel and a pairing token.
2. Owner A on a second device redeems -> pending; topic policy false.
3. Approve -> active; topic policy true.
4. Account B cannot redeem and cannot read the channel/members/topic.
5. Unpair -> topic policy false.
6. Anon has no table/RPC access.
Record the results in the final report (counts, no secrets).

## Account layer (new, `lib/core/auth/`)

Public API (names fixed so other workstreams can compile against it):

```dart
class AccountUser { final String id; final String email; }

class AccountException implements Exception {
  final String message;
  const AccountException(this.message);
}

abstract interface class AccountGateway {
  bool get isConfigured;
  AccountUser? get currentUser;
  Stream<AccountUser?> get changes;
  Future<AccountUser?> restore();
  Future<AccountUser> signIn({required String email, required String password});
  Future<AccountUser?> signUp({required String email, required String password});
  Future<void> signOut();
  Future<SupabaseClient> client(); // throws AccountException when signed out
  void dispose();
}
```

- `SupabaseAccountGateway` uses `SupabaseClient(url, anonKey,
  authOptions: AuthClientOptions(autoRefreshToken: true))`.
- Persist `auth.refresh`, `auth.user.id`, `auth.user.email` through
  `AppSettingsStore`. Restore with `setSession(refreshToken)`; on 400/401/403
  clear and return null; on network failure rethrow a friendly
  `AccountException` but keep the refresh token.
- `signUp` returns `null` when Supabase requires email confirmation; the UI
  then says "check your email".
- Never log tokens or passwords.
- Providers: `accountGatewayProvider` (nullable when dotenv has no config) and
  `accountControllerProvider` with
  `AccountState { AccountUser? user; bool busy; String? error; }`.
- Tests override `accountGatewayProvider` with a fake. No network in tests.

## Relay models (pure Dart)

`connect_relay_models.dart`
- `ConnectRelayChannel { channelId, ownerId?, hostDeviceId? }`; no secret.
  `topic` and `isValid` stay.
- `ConnectRelayPairing { channel, token }`; token is 64 lowercase hex;
  `isValid`; JSON.
- `ConnectRelayMember { deviceId, userId?, email, displayName, platform, role,
  status }`; `isActive`, `isPending`, `isBlocked`, `isHost`.
- Constants: `connectRelayPairingTokenPattern =
  RegExp(r'^[a-f0-9]{64}$')`, `connectRelayPairingTtl = 10 min`.

`connect_models.dart`
- `ConnectClientPairing` gains `accountId` (String?) for account scoping.
- `ConnectPairedDevice` gains `viaRelay` (bool, default false) and loses
  `relayToken` (no per-device relay secret anymore).
- JSON backwards compatible where cheap.

`connect_qr.dart`
- fields: `relay` (channel), `relayToken`, `hostId`; encode `relay=<uuid>`,
  `rtoken=<64 hex>`, `hid=<device id>`.
- `relay` and `rtoken` must arrive together and validate, otherwise reject the
  whole payload. Do not accept the old `rsecret` as a downgrade path.
- Legacy LAN-only QR still parses.

`connect_store.dart`
- remove anonymous refresh-token helpers.
- relay host channel JSON now includes `channelId`, `ownerId`,
  `hostDeviceId`.
- relay-only client pairings are valid when `relay.isValid` (empty LAN token
  allowed).
- paired devices persist `viaRelay`.

## Transport interfaces (`connect_transport.dart`)

Add:

```dart
abstract interface class ConnectTrustedPeer implements ConnectPeer {
  /// Relay membership already proved this device; the host can skip the LAN
  /// token handshake for this peer.
  String get trustedDeviceId;
}

abstract interface class ConnectRelayHostInfo {
  ConnectRelayChannel? get relayChannel;
  String? get relayError;
  bool get relayStarting;
  String? get pairingToken;
  List<ConnectRelayMember> get pendingMembers;
  Stream<void> get relayChanges;
  Future<void> refreshPairingToken();
  Future<void> approveMember(String deviceId);
  Future<void> denyMember(String deviceId);
  Future<void> kick(String deviceId);
  Future<void> removeMember(String deviceId);
  Future<void> restartRelay();
}
```

`ConnectRelayClientTransportFactory` stays
`ConnectClientTransport Function(ConnectRelayChannel)`.
`ConnectLanProbe` stays.

## Relay service (`connect_relay.dart`)

Public interface (so tests can fake it without Supabase):

```dart
abstract interface class ConnectRelayApi {
  bool get isConfigured;
  Future<String> deviceId();
  Future<ConnectRelayChannel> ensureHostChannel({
    required String deviceId,
    required String displayName,
  });
  Future<String> createPairingToken(ConnectRelayChannel channel);
  Future<ConnectRelayChannel> redeemPairing({
    required String token,
    required String deviceId,
    required String displayName,
  });
  Future<String?> memberStatus(ConnectRelayChannel channel, String deviceId);
  Future<List<ConnectRelayMember>> listMembers(ConnectRelayChannel channel);
  Future<void> approveMember(ConnectRelayChannel channel, String deviceId);
  Future<void> denyMember(ConnectRelayChannel channel, String deviceId);
  Future<void> removeMember(ConnectRelayChannel channel, String deviceId);
  Future<void> leaveChannel(ConnectRelayChannel channel, String deviceId);
  void dispose();
}
```

`ConnectRelay implements ConnectRelayApi`.
- Constructor takes `AccountGateway account`, `ConnectStore store`, `platform`;
  no URL/key/anonymous auth.
- `ensureHostChannel(deviceId, displayName)` reuses the stored channel only
  when `ownerId` matches the current account; otherwise creates one.
- Friendly error mapping: not signed in, different account, expired token,
  denied, channel full, removed.
- `dispose` releases only its own resources; the `AccountGateway` owns the
  Supabase client.

## Relay transports (`relay_connect_transport.dart`)

Client:
- `connect` calls `memberStatus`; refuses unless `active`.
- subscribes private, sends/receives the same envelopes, handles kick and
  liveness.
- close removes the Realtime channel only; membership stays.

Host:
- `start` ensures the host channel/member, lists members, subscribes private,
  starts a 2 s REST member poll, creates a pairing token.
- Every `RelayHostPeer` implements `ConnectTrustedPeer` with the member's
  device id. No relay token/hello secret.
- Writes/refreshes `ConnectPairedDevice(viaRelay: true, token: '')` rows for
  active members.
- `pendingMembers` exposes pending rows; `relayChanges` fires on member/token,
  start/stop/error changes.
- `approveMember`/`denyMember` call the RPCs, refresh, regenerate the pairing
  token after approval.
- `kick` broadcasts the kick and closes the peer.
- `restartRelay` lives on the composite; it recreates the relay transport
  after sign-in/out without touching LAN.

Composite:
- takes `lan` plus `createRelay` factory; starts LAN immediately, starts relay
  in the background (so offline/LAN never waits), forwards relay info, and
  emits `relayChanges`.
- relay failure sets `relayError`; LAN remains healthy.

## Controllers

Host:
- state adds `relay`, `relayToken`, `relayError`, `relayStarting`,
  `relayPending`, `hostId` (already).
- subscribes `relayChanges`; trusted peers are authenticated on arrival.
- `_onHello` with no token on a trusted session sends welcome, does not ask
  for a LAN code.
- `refreshPairingCode` also refreshes the relay pairing token.
- approve/deny methods update state and reload paired devices.
- `unpairDevice` deletes relay membership (if any), kicks the live relay peer,
  removes the paired-device row.
- account sign-in/out while listening calls `restartRelay`, never restarts
  LAN.
- relay state frames throttled to 4 s; commands force an immediate push.

Client:
- state adds `route` (`local`/`relay`), `relay`, `needsSignIn`, and
  `waitingForApproval` status. Keep LAN behavior unchanged for LAN-only
  pairings.
- provider seams for tests: `connectHandshakeTimeoutProvider` (default 15 s),
  `connectApprovalPollIntervalProvider` (default 2 s),
  `connectApprovalTimeoutProvider` (default 10 min).
- `connectSaved` / `restore`: LAN when a LAN token exists and the probe
  succeeds; otherwise relay when the pairing has a channel and the account is
  signed in; otherwise `needsSignIn` (relay-only pairing) or the normal LAN
  error.
- QR flow, concrete:
  1. Parse the QR. If it has `relay` + `rtoken`, try the LAN probe first when
     the payload has a code.
  2. LAN reachable: pair over LAN with the code (account-free). If the account
     is signed in, redeem the relay token too and attach the relay channel to
     the saved pairing; the host shows a pending approval. If the account is
     not signed in or redeem fails, keep the LAN pairing and continue.
  3. LAN unreachable: if signed out -> `needsSignIn`, stash the payload; after
     sign-in resume. If signed in -> redeem the token, show
     `waitingForApproval`, poll `memberStatus` every 2 s until active/blocked/
     timeout. On active -> open the relay transport and save a relay-only
     pairing on welcome.
  4. If the QR has relay but the account is a different account, redeem fails;
     LAN still works. Without LAN, show the account error.
  5. A relay pairing with a pending membership (e.g. paired over LAN earlier)
     shows `waitingForApproval` on `connectSaved` instead of a generic error.
- verify `hid` from the QR on welcome; reject the wrong PC.
- 15 s handshake timeout.
- denied/removed/expired errors are explicit. Pending cancel deletes the
  pending membership; active disconnect keeps it.
- sign-out closes a relay session; LAN pairing is kept. On sign-in while
  `needsSignIn`, resume the stashed QR automatically.
- unpair leaves relay membership best-effort, clears the pairing.
- route-specific error messages and a Local/Relay label.

## UI

- Account strip on Connect: signed-in email + sign out, or sign in.
- Reusable sign-in card/sheet: email, password, sign in, create account,
  "use LAN only", errors, busy state, "check your email" state.
- Host relay card: ready (account email + remote on), starting, unavailable
  (reason), signed out (sign-in CTA), pending approvals with Allow/Deny.
- QR includes `relay` + `rtoken` + `hid`; regenerated when the code rotates.
- Client: scan while signed out -> sign-in prompt then resume; waiting card
  with cancel; connected chip Local/Relay; security note updated.
- Never show a token or secret.

## Workstreams / file ownership

> **Completed 2026-11-17.** The workstreams below were executed in parallel and
> are merged into one change set. The "never commit / do not run project-wide
> analyze or test" rule applied while the tree was mid-refactor; the
> coordinator ran the final `dart format`, `flutter analyze` and full
> `flutter test` afterwards (368 tests pass; `flutter analyze` reports no
> errors or warnings, only the repository-wide `package:flutter/material.dart`
> deprecation infos).

Do not edit files owned by another workstream. Do not run project-wide
`flutter analyze`/`flutter test` while the tree is mid-refactor; format only
your files and report cross-file errors instead of fixing them. Never commit.

1. **DB** — `supabase/migrations/20261117120000_connect_accounts.sql`, remote
   apply + verification. No `lib/` edits.
2. **Auth** — `lib/core/auth/*` (new), `test/account_gateway_test.dart`.
3. **Foundation** — `connect_relay_models.dart`, `connect_models.dart`,
   `connect_qr.dart`, `connect_store.dart`; their three existing tests.
4. **Sign-in UI** — `lib/features/connect/presentation/connect_sign_in.dart`
   (new), `test/connect_sign_in_test.dart`. Callback-driven, no providers.
5. **Relay** — `connect_relay.dart`, `relay_connect_transport.dart`.
6. **Host controller** — `connect_host_controller.dart`.
7. **Client controller** — `connect_client_controller.dart`.
8. **Screen** — `connect_screen.dart`, `connect_qr_scanner.dart` if needed,
   `test/connect_screen_test.dart`.
9. **Integration** — `connect_providers.dart`, `connect_transport.dart`,
   `connect_service_test.dart`, full format/analyze/test, docs.

Workstreams 5, 6, 7 can run in parallel after 1-3 land. 8 runs after 5-7.
9 is the coordinator (me).
