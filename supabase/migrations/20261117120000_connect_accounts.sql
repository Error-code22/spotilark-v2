-- Connect accounts — account-owned relay channels, single-use pairing tokens,
-- and PC-approved phone membership.
--
-- Replaces the anonymous-user + long-lived channel-secret model from
-- 20261116121500_connect_relay.sql.
--
--   connect_relay_channels  one live channel per (owner, host device)
--   connect_relay_members   host + phones; only status = 'active' may talk
--   connect_relay_pairings  short-lived, single-use sha256 token hashes
--
-- Pairing is two-step: the signed-in PC mints a 10-minute token, the signed-in
-- phone redeems it into a `pending` membership, and the PC approves it. The
-- Realtime topic stays `connect:<channel_id>`; the existing realtime.messages
-- policies call connect_relay_topic_allowed(), which now requires `active`.
--
-- No production relay rows existed when this migration was written; secret and
-- is_active are therefore removed rather than backfilled.

-- ── Channels ──────────────────────────────────────────────────────────────

-- Refuse to drop the old credential if this database unexpectedly has relay
-- rows. Guarded on the column so a re-run after the drop is still a no-op.
do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'connect_relay_channels'
      and column_name = 'secret'
  ) and exists (
    select 1 from public.connect_relay_channels
  ) then
    raise exception
      'connect_relay_channels is not empty; refusing to drop secret';
  end if;
end;
$$;

alter table public.connect_relay_channels
  add column if not exists host_device_id text not null default '';

alter table public.connect_relay_channels
  drop column if exists secret;

-- One live channel per owner + PC device. Revoked channels are kept for audit
-- and do not block a replacement.
create unique index if not exists connect_relay_channels_owner_host_uidx
  on public.connect_relay_channels (owner_user_id, host_device_id)
  where revoked_at is null and host_device_id <> '';

-- ── Members ───────────────────────────────────────────────────────────────

alter table public.connect_relay_members
  add column if not exists status text not null default 'active',
  add column if not exists email text not null default '',
  add column if not exists approved_at timestamptz;

-- Preserve the old boolean meaning if a row somehow exists, then remove the
-- obsolete column. (No rows existed in production.)
do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'connect_relay_members'
      and column_name = 'is_active'
  ) then
    execute $sql$
      update public.connect_relay_members
      set status = 'blocked'
      where status <> 'blocked' and not is_active
    $sql$;
    execute 'alter table public.connect_relay_members drop column is_active';
  end if;
end;
$$;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'connect_relay_members_status_check'
      and conrelid = 'public.connect_relay_members'::regclass
  ) then
    alter table public.connect_relay_members
      add constraint connect_relay_members_status_check
      check (status in ('pending', 'active', 'blocked'));
  end if;
end;
$$;

create index if not exists connect_relay_members_status_idx
  on public.connect_relay_members (channel_id, status);

-- ── Pairings ──────────────────────────────────────────────────────────────

create table if not exists public.connect_relay_pairings (
  id uuid primary key default gen_random_uuid(),
  channel_id uuid not null
    references public.connect_relay_channels (id) on delete cascade,
  token_hash text not null unique,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists connect_relay_pairings_channel_idx
  on public.connect_relay_pairings (channel_id, expires_at);

alter table public.connect_relay_pairings enable row level security;
-- Deliberately no policies: only the SECURITY DEFINER RPCs touch pairings.

-- ── Helpers ───────────────────────────────────────────────────────────────

-- Only active members pass. Pending and blocked rows do not.
create or replace function public.connect_relay_is_member(p_channel_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.connect_relay_members m
    where m.channel_id = p_channel_id
      and m.user_id = auth.uid()
      and m.status = 'active'
  );
$$;

-- May the signed-in user use this Realtime topic? Topic is
-- `connect:<channel_id>`; anything else is refused.
create or replace function public.connect_relay_topic_allowed(p_topic text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_channel_id uuid;
begin
  if p_topic is null or split_part(p_topic, ':', 1) <> 'connect' then
    return false;
  end if;

  v_channel_id := nullif(split_part(p_topic, ':', 2), '')::uuid;

  return exists (
    select 1
    from public.connect_relay_members m
    join public.connect_relay_channels c on c.id = m.channel_id
    where m.channel_id = v_channel_id
      and m.user_id = auth.uid()
      and m.status = 'active'
      and c.revoked_at is null
  );
exception
  when others then
    return false;
end;
$$;

-- ── Row level security ───────────────────────────────────────────────────

alter table public.connect_relay_channels enable row level security;
alter table public.connect_relay_members enable row level security;
alter table public.connect_relay_commands enable row level security;
alter table public.connect_relay_state enable row level security;
alter table public.connect_relay_pairings enable row level security;

-- channels: owner-only. Inserts go through connect_relay_create_channel().
drop policy if exists "read own relay channels"
  on public.connect_relay_channels;
create policy "read own relay channels" on public.connect_relay_channels
  for select
  using (owner_user_id = auth.uid());

drop policy if exists "create own relay channels"
  on public.connect_relay_channels;

drop policy if exists "update own relay channels"
  on public.connect_relay_channels;
create policy "update own relay channels" on public.connect_relay_channels
  for update
  using (owner_user_id = auth.uid())
  with check (owner_user_id = auth.uid());

drop policy if exists "delete own relay channels"
  on public.connect_relay_channels;
create policy "delete own relay channels" on public.connect_relay_channels
  for delete
  using (owner_user_id = auth.uid());

-- members: read own row or any row in a channel you own; delete the same.
-- No direct insert/update: only the RPCs may change membership.
drop policy if exists "read relay memberships" on public.connect_relay_members;
create policy "read relay memberships" on public.connect_relay_members
  for select
  using (
    user_id = auth.uid()
    or exists (
      select 1
      from public.connect_relay_channels c
      where c.id = channel_id and c.owner_user_id = auth.uid()
    )
  );

drop policy if exists "add own relay memberships"
  on public.connect_relay_members;
drop policy if exists "update own relay memberships"
  on public.connect_relay_members;

drop policy if exists "delete own relay memberships"
  on public.connect_relay_members;
create policy "delete own relay memberships" on public.connect_relay_members
  for delete
  using (user_id = auth.uid());

drop policy if exists "owner removes relay memberships"
  on public.connect_relay_members;
create policy "owner removes relay memberships" on public.connect_relay_members
  for delete
  using (
    exists (
      select 1
      from public.connect_relay_channels c
      where c.id = channel_id and c.owner_user_id = auth.uid()
    )
  );

-- commands/state policies remain as created by 20261116121500; they call
-- connect_relay_is_member(), which now requires status = 'active'.

-- ── RPCs ──────────────────────────────────────────────────────────────────

-- The signed-in PC creates or reuses its channel and registers as host.
create or replace function public.connect_relay_create_channel(
  p_device_id text,
  p_display_name text default '',
  p_platform text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_device_id text := btrim(coalesce(p_device_id, ''));
  v_channel_id uuid;
  v_count integer;
  v_email text := coalesce(auth.jwt() ->> 'email', '');
begin
  if auth.uid() is null then
    raise exception 'connect_relay_create_channel: not signed in';
  end if;
  if v_device_id = '' then
    raise exception 'connect_relay_create_channel: device id is required';
  end if;

  select id into v_channel_id
  from public.connect_relay_channels
  where owner_user_id = auth.uid()
    and host_device_id = v_device_id
    and revoked_at is null
  limit 1;

  if v_channel_id is null then
    select count(*) into v_count
    from public.connect_relay_channels
    where owner_user_id = auth.uid() and revoked_at is null;
    if v_count >= 5 then
      raise exception 'connect_relay_create_channel: channel limit reached';
    end if;

    begin
      insert into public.connect_relay_channels
        (owner_user_id, host_device_id)
      values
        (auth.uid(), v_device_id)
      returning id into v_channel_id;
    exception
      when unique_violation then
        -- A concurrent call created it first; reuse that channel.
        select id into v_channel_id
        from public.connect_relay_channels
        where owner_user_id = auth.uid()
          and host_device_id = v_device_id
          and revoked_at is null
        limit 1;
    end;
  end if;

  insert into public.connect_relay_members
    (channel_id, device_id, user_id, role, display_name, platform,
     status, email, approved_at, last_seen_at)
  values
    (v_channel_id, v_device_id, auth.uid(), 'host',
     coalesce(p_display_name, ''), coalesce(p_platform, ''),
     'active', v_email, now(), now())
  on conflict (channel_id, device_id) do update
    set user_id = excluded.user_id,
        role = 'host',
        display_name = excluded.display_name,
        platform = excluded.platform,
        status = 'active',
        email = excluded.email,
        approved_at = now(),
        last_seen_at = now();

  return v_channel_id;
end;
$$;

-- Repair/refresh the host row for an existing channel.
create or replace function public.connect_relay_ensure_host_member(
  p_channel_id uuid,
  p_device_id text,
  p_display_name text default '',
  p_platform text default ''
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_device_id text := btrim(coalesce(p_device_id, ''));
  v_email text := coalesce(auth.jwt() ->> 'email', '');
begin
  if auth.uid() is null then
    raise exception 'connect_relay_ensure_host_member: not signed in';
  end if;
  if v_device_id = '' then
    raise exception 'connect_relay_ensure_host_member: device id is required';
  end if;
  if not exists (
    select 1
    from public.connect_relay_channels
    where id = p_channel_id
      and owner_user_id = auth.uid()
      and revoked_at is null
  ) then
    raise exception 'connect_relay_ensure_host_member: not owner';
  end if;

  insert into public.connect_relay_members
    (channel_id, device_id, user_id, role, display_name, platform,
     status, email, approved_at, last_seen_at)
  values
    (p_channel_id, v_device_id, auth.uid(), 'host',
     coalesce(p_display_name, ''), coalesce(p_platform, ''),
     'active', v_email, now(), now())
  on conflict (channel_id, device_id) do update
    set user_id = excluded.user_id,
        role = 'host',
        display_name = excluded.display_name,
        platform = excluded.platform,
        status = 'active',
        email = excluded.email,
        approved_at = now(),
        last_seen_at = now();
end;
$$;

-- Mint a 10-minute, single-use token. Only the hash is stored.
create or replace function public.connect_relay_create_pairing(
  p_channel_id uuid
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_token text;
  v_hash text;
begin
  if auth.uid() is null then
    raise exception 'connect_relay_create_pairing: not signed in';
  end if;
  if not exists (
    select 1
    from public.connect_relay_channels
    where id = p_channel_id
      and owner_user_id = auth.uid()
      and revoked_at is null
  ) then
    raise exception 'connect_relay_create_pairing: not owner';
  end if;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_hash := encode(pg_catalog.sha256(convert_to(v_token, 'UTF8')), 'hex');

  -- Rotating the QR invalidates every earlier unused token for this channel.
  update public.connect_relay_pairings
  set used_at = now()
  where channel_id = p_channel_id and used_at is null;

  insert into public.connect_relay_pairings
    (channel_id, token_hash, expires_at)
  values
    (p_channel_id, v_hash, now() + interval '10 minutes');

  return v_token;
end;
$$;

-- Phone redeems the QR token into a pending membership. The same account that
-- owns the channel is required; the PC must then approve.
create or replace function public.connect_relay_redeem_pairing(
  p_token text,
  p_device_id text,
  p_display_name text default '',
  p_platform text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_device_id text := btrim(coalesce(p_device_id, ''));
  v_hash text;
  v_pairing_id uuid;
  v_channel_id uuid;
  v_owner_user_id uuid;
  v_existing_status text;
  v_count integer;
  v_email text := coalesce(auth.jwt() ->> 'email', '');
begin
  if auth.uid() is null then
    raise exception 'connect_relay_redeem_pairing: not signed in';
  end if;
  if p_token is null or p_token !~ '^[a-f0-9]{64}$' then
    raise exception 'connect_relay_redeem_pairing: invalid or expired token';
  end if;
  if v_device_id = '' then
    raise exception 'connect_relay_redeem_pairing: device id is required';
  end if;

  v_hash := encode(pg_catalog.sha256(convert_to(p_token, 'UTF8')), 'hex');

  select p.id, p.channel_id, c.owner_user_id
  into v_pairing_id, v_channel_id, v_owner_user_id
  from public.connect_relay_pairings p
  join public.connect_relay_channels c on c.id = p.channel_id
  where p.token_hash = v_hash
    and p.used_at is null
    and p.expires_at > now()
    and c.revoked_at is null;

  if v_pairing_id is null then
    raise exception 'connect_relay_redeem_pairing: invalid or expired token';
  end if;

  if v_owner_user_id is distinct from auth.uid() then
    raise exception 'connect_relay_redeem_pairing: different account';
  end if;

  update public.connect_relay_pairings
  set used_at = now()
  where id = v_pairing_id and used_at is null;

  if not found then
    raise exception 'connect_relay_redeem_pairing: invalid or expired token';
  end if;

  select status into v_existing_status
  from public.connect_relay_members
  where channel_id = v_channel_id and device_id = v_device_id;

  if v_existing_status = 'active' then
    return v_channel_id;
  end if;
  if v_existing_status = 'blocked' then
    raise exception 'connect_relay_redeem_pairing: membership blocked';
  end if;

  if v_existing_status is null then
    select count(*) into v_count
    from public.connect_relay_members
    where channel_id = v_channel_id
      and status in ('pending', 'active');
    if v_count >= 10 then
      raise exception 'connect_relay_redeem_pairing: channel is full';
    end if;

    insert into public.connect_relay_members
      (channel_id, device_id, user_id, role, display_name, platform,
       status, email, approved_at, last_seen_at)
    values
      (v_channel_id, v_device_id, auth.uid(), 'client',
       coalesce(p_display_name, ''), coalesce(p_platform, ''),
       'pending', v_email, null, now());
  else
    update public.connect_relay_members
    set user_id = auth.uid(),
        display_name = coalesce(p_display_name, ''),
        platform = coalesce(p_platform, ''),
        status = 'pending',
        email = v_email,
        approved_at = null,
        last_seen_at = now()
    where channel_id = v_channel_id and device_id = v_device_id;
  end if;

  return v_channel_id;
end;
$$;

-- PC approves or denies a pending phone.
create or replace function public.connect_relay_approve_member(
  p_channel_id uuid,
  p_device_id text,
  p_allow boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_device_id text := btrim(coalesce(p_device_id, ''));
  v_role text;
begin
  if auth.uid() is null then
    raise exception 'connect_relay_approve_member: not signed in';
  end if;
  if p_allow is null then
    raise exception 'connect_relay_approve_member: allow is required';
  end if;
  if v_device_id = '' then
    raise exception 'connect_relay_approve_member: device id is required';
  end if;
  if not exists (
    select 1
    from public.connect_relay_channels
    where id = p_channel_id
      and owner_user_id = auth.uid()
      and revoked_at is null
  ) then
    raise exception 'connect_relay_approve_member: not owner';
  end if;

  select role into v_role
  from public.connect_relay_members
  where channel_id = p_channel_id and device_id = v_device_id;

  if not found then
    raise exception 'connect_relay_approve_member: member not found';
  end if;
  if v_role = 'host' and not p_allow then
    raise exception 'connect_relay_approve_member: cannot deny the host';
  end if;

  update public.connect_relay_members
  set status = case when p_allow then 'active' else 'blocked' end,
      approved_at = now()
  where channel_id = p_channel_id and device_id = v_device_id;
end;
$$;

-- Remove the secret-based entry points.
drop function if exists public.connect_relay_create_channel(
  text, text, text, text
);
drop function if exists public.connect_relay_join_channel(
  text, text, text, text
);

-- ── Realtime wiring ──────────────────────────────────────────────────────
-- The topic policies from 20261116121500 call connect_relay_topic_allowed()
-- and need no change; their behaviour now follows `status = 'active'`.

-- ── Grants ───────────────────────────────────────────────────────────────

revoke all on table public.connect_relay_channels from anon, authenticated;
revoke all on table public.connect_relay_members from anon, authenticated;
revoke all on table public.connect_relay_commands from anon, authenticated;
revoke all on table public.connect_relay_state from anon, authenticated;
revoke all on table public.connect_relay_pairings from anon, authenticated;
revoke all on sequence public.connect_relay_commands_id_seq
  from anon, authenticated;

grant select, update, delete on table public.connect_relay_channels
  to authenticated;
grant select, delete on table public.connect_relay_members
  to authenticated;
grant select, insert, update, delete on table public.connect_relay_commands
  to authenticated;
grant select, insert, update, delete on table public.connect_relay_state
  to authenticated;
grant usage, select on sequence public.connect_relay_commands_id_seq
  to authenticated;

revoke all on function public.connect_relay_is_member(uuid)
  from public, anon, authenticated;
revoke all on function public.connect_relay_topic_allowed(text)
  from public, anon, authenticated;
revoke all on function public.connect_relay_create_channel(text, text, text)
  from public, anon, authenticated;
revoke all on function public.connect_relay_ensure_host_member(
  uuid, text, text, text
) from public, anon, authenticated;
revoke all on function public.connect_relay_create_pairing(uuid)
  from public, anon, authenticated;
revoke all on function public.connect_relay_redeem_pairing(
  text, text, text, text
) from public, anon, authenticated;
revoke all on function public.connect_relay_approve_member(
  uuid, text, boolean
) from public, anon, authenticated;

grant execute on function public.connect_relay_is_member(uuid)
  to authenticated;
grant execute on function public.connect_relay_topic_allowed(text)
  to authenticated;
grant execute on function public.connect_relay_create_channel(
  text, text, text
) to authenticated;
grant execute on function public.connect_relay_ensure_host_member(
  uuid, text, text, text
) to authenticated;
grant execute on function public.connect_relay_create_pairing(uuid)
  to authenticated;
grant execute on function public.connect_relay_redeem_pairing(
  text, text, text, text
) to authenticated;
grant execute on function public.connect_relay_approve_member(
  uuid, text, boolean
) to authenticated;

-- Pairings remain RPC-only: no grants, no policies.
