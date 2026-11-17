-- Connect relay — remote control over Supabase Realtime.
--
-- A "channel" is one PC (host) plus the phones allowed to control it. The
-- channel secret is a 256-bit capability handed to the phone as a QR code; it
-- is the only credential needed to join, so pairing does not require sharing
-- an account. Once joined, every read and write is enforced by RLS through
-- channel membership — the secret is never the authorisation, only the key.
--
--   connect_relay_channels  one row per PC host (owner + secret)
--   connect_relay_members   who may talk on a channel (host + phones)
--   connect_relay_commands  durable command queue, phone -> host
--   connect_relay_state     latest playback snapshot, host -> phones
--
-- The Realtime topic is `connect:<channel_id>`. Private Broadcast needs RLS on
-- realtime.messages; Postgres Changes needs the tables in the publication.
-- Both are set up below. LAN transport stays preferred; this is the fallback.

-- ── Tables ────────────────────────────────────────────────────────────────

create table if not exists public.connect_relay_channels (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid references auth.users (id) on delete cascade,
  secret text not null unique,
  label text not null default '',
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);

create table if not exists public.connect_relay_members (
  channel_id uuid not null references public.connect_relay_channels (id)
    on delete cascade,
  device_id text not null,
  user_id uuid references auth.users (id) on delete set null,
  role text not null default 'client' check (role in ('host', 'client')),
  display_name text not null default '',
  platform text not null default '',
  is_active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  primary key (channel_id, device_id)
);

create table if not exists public.connect_relay_commands (
  id bigint generated always as identity primary key,
  channel_id uuid not null references public.connect_relay_channels (id)
    on delete cascade,
  from_device_id text not null,
  to_device_id text not null,
  frame jsonb not null,
  created_at timestamptz not null default now(),
  consumed_at timestamptz
);

create table if not exists public.connect_relay_state (
  channel_id uuid not null references public.connect_relay_channels (id)
    on delete cascade,
  device_id text not null,
  seq bigint not null default 0,
  snapshot jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (channel_id, device_id)
);

create index if not exists connect_relay_channels_owner_idx
  on public.connect_relay_channels (owner_user_id);
create index if not exists connect_relay_members_user_idx
  on public.connect_relay_members (user_id);
create index if not exists connect_relay_commands_pending_idx
  on public.connect_relay_commands (channel_id, to_device_id, id)
  where consumed_at is null;
create index if not exists connect_relay_commands_created_idx
  on public.connect_relay_commands (channel_id, created_at desc);

drop trigger if exists set_connect_relay_state_updated_at
  on public.connect_relay_state;
create trigger set_connect_relay_state_updated_at
  before update on public.connect_relay_state
  for each row execute function public.handle_updated_at();

-- ── Helpers (SECURITY DEFINER so policies do not recurse) ─────────────────

-- Is the signed-in user an active member of this channel?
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
      and m.is_active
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
      and m.is_active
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

-- channels
drop policy if exists "read own relay channels" on public.connect_relay_channels;
create policy "read own relay channels" on public.connect_relay_channels
  for select
  using (
    owner_user_id = auth.uid()
    or public.connect_relay_is_member(id)
  );

drop policy if exists "create own relay channels" on public.connect_relay_channels;
create policy "create own relay channels" on public.connect_relay_channels
  for insert
  with check (owner_user_id = auth.uid());

drop policy if exists "update own relay channels" on public.connect_relay_channels;
create policy "update own relay channels" on public.connect_relay_channels
  for update
  using (owner_user_id = auth.uid())
  with check (owner_user_id = auth.uid());

drop policy if exists "delete own relay channels" on public.connect_relay_channels;
create policy "delete own relay channels" on public.connect_relay_channels
  for delete
  using (owner_user_id = auth.uid());

-- members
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

drop policy if exists "add own relay memberships" on public.connect_relay_members;
create policy "add own relay memberships" on public.connect_relay_members
  for insert
  with check (user_id = auth.uid());

drop policy if exists "update own relay memberships" on public.connect_relay_members;
create policy "update own relay memberships" on public.connect_relay_members
  for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "delete own relay memberships" on public.connect_relay_members;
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

-- commands
drop policy if exists "read relay commands" on public.connect_relay_commands;
create policy "read relay commands" on public.connect_relay_commands
  for select
  using (public.connect_relay_is_member(channel_id));

drop policy if exists "send relay commands" on public.connect_relay_commands;
create policy "send relay commands" on public.connect_relay_commands
  for insert
  with check (public.connect_relay_is_member(channel_id));

drop policy if exists "update relay commands" on public.connect_relay_commands;
create policy "update relay commands" on public.connect_relay_commands
  for update
  using (public.connect_relay_is_member(channel_id))
  with check (public.connect_relay_is_member(channel_id));

drop policy if exists "delete relay commands" on public.connect_relay_commands;
create policy "delete relay commands" on public.connect_relay_commands
  for delete
  using (public.connect_relay_is_member(channel_id));

-- state
drop policy if exists "read relay state" on public.connect_relay_state;
create policy "read relay state" on public.connect_relay_state
  for select
  using (public.connect_relay_is_member(channel_id));

drop policy if exists "write relay state" on public.connect_relay_state;
create policy "write relay state" on public.connect_relay_state
  for insert
  with check (public.connect_relay_is_member(channel_id));

drop policy if exists "update relay state" on public.connect_relay_state;
create policy "update relay state" on public.connect_relay_state
  for update
  using (public.connect_relay_is_member(channel_id))
  with check (public.connect_relay_is_member(channel_id));

-- ── Pairing entry points ──────────────────────────────────────────────────

-- The PC creates its channel and registers itself as the host.
create or replace function public.connect_relay_create_channel(
  p_secret text,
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
  v_channel_id uuid;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'connect_relay_create_channel: not signed in';
  end if;
  if p_secret is null or length(p_secret) < 43 then
    raise exception 'connect_relay_create_channel: secret must be >= 43 chars';
  end if;
  if p_device_id is null or length(p_device_id) < 8 then
    raise exception 'connect_relay_create_channel: device id is required';
  end if;

  select count(*) into v_count
  from public.connect_relay_channels
  where owner_user_id = auth.uid() and revoked_at is null;
  if v_count >= 5 then
    raise exception 'connect_relay_create_channel: channel limit reached';
  end if;

  insert into public.connect_relay_channels (owner_user_id, secret)
  values (auth.uid(), p_secret)
  returning id into v_channel_id;

  insert into public.connect_relay_members
    (channel_id, device_id, user_id, role, display_name, platform)
  values
    (v_channel_id, p_device_id, auth.uid(), 'host',
     coalesce(p_display_name, ''), coalesce(p_platform, ''))
  on conflict (channel_id, device_id) do update
    set user_id = excluded.user_id,
        role = 'host',
        display_name = excluded.display_name,
        platform = excluded.platform,
        is_active = true,
        last_seen_at = now();

  return v_channel_id;
end;
$$;

-- A phone joins with the secret it scanned. The secret is the capability;
-- membership (and therefore RLS) is granted here.
create or replace function public.connect_relay_join_channel(
  p_secret text,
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
  v_channel_id uuid;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'connect_relay_join_channel: not signed in';
  end if;
  if p_secret is null or length(p_secret) < 43 then
    raise exception 'connect_relay_join_channel: bad secret';
  end if;
  if p_device_id is null or length(p_device_id) < 8 then
    raise exception 'connect_relay_join_channel: device id is required';
  end if;

  select id into v_channel_id
  from public.connect_relay_channels
  where secret = p_secret and revoked_at is null;

  if v_channel_id is null then
    raise exception 'connect_relay_join_channel: unknown channel';
  end if;

  select count(*) into v_count
  from public.connect_relay_members
  where channel_id = v_channel_id and is_active;
  if v_count >= 10 and not exists (
    select 1
    from public.connect_relay_members
    where channel_id = v_channel_id and device_id = p_device_id
  ) then
    raise exception 'connect_relay_join_channel: channel is full';
  end if;

  insert into public.connect_relay_members
    (channel_id, device_id, user_id, role, display_name, platform)
  values
    (v_channel_id, p_device_id, auth.uid(), 'client',
     coalesce(p_display_name, ''), coalesce(p_platform, ''))
  on conflict (channel_id, device_id) do update
    set user_id = excluded.user_id,
        display_name = excluded.display_name,
        platform = excluded.platform,
        is_active = true,
        last_seen_at = now();

  return v_channel_id;
end;
$$;

-- ── Realtime wiring ──────────────────────────────────────────────────────

-- Private Broadcast: only channel members may read or send on the topic.
drop policy if exists "relay topic read" on realtime.messages;
create policy "relay topic read" on realtime.messages
  for select
  using (public.connect_relay_topic_allowed(realtime.topic()));

drop policy if exists "relay topic send" on realtime.messages;
create policy "relay topic send" on realtime.messages
  for insert
  with check (public.connect_relay_topic_allowed(realtime.topic()));

-- Postgres Changes: deliver command/state rows to subscribed members.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'connect_relay_commands'
  ) then
    alter publication supabase_realtime add table public.connect_relay_commands;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'connect_relay_state'
  ) then
    alter publication supabase_realtime add table public.connect_relay_state;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'connect_relay_members'
  ) then
    alter publication supabase_realtime add table public.connect_relay_members;
  end if;
end;
$$;

-- ── Grants ───────────────────────────────────────────────────────────────

grant select, insert, update, delete
  on public.connect_relay_channels to anon, authenticated;
grant select, insert, update, delete
  on public.connect_relay_members to anon, authenticated;
grant select, insert, update, delete
  on public.connect_relay_commands to anon, authenticated;
grant select, insert, update, delete
  on public.connect_relay_state to anon, authenticated;
grant usage, select on sequence public.connect_relay_commands_id_seq
  to anon, authenticated;

grant execute on function public.connect_relay_is_member(uuid)
  to anon, authenticated;
grant execute on function public.connect_relay_topic_allowed(text)
  to anon, authenticated;
grant execute on function public.connect_relay_create_channel(text, text, text, text)
  to anon, authenticated;
grant execute on function public.connect_relay_join_channel(text, text, text, text)
  to anon, authenticated;
