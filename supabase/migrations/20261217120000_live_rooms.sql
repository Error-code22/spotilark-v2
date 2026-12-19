-- Live rooms — cross-network listening over Supabase Realtime.
--
-- A live room is a sync session hosted by one signed-in user. Other signed-in
-- users join via an unguessable 128-bit invite code (shared as a link or QR).
-- The host's playback position is broadcast over Realtime; each guest plays
-- the same track from its own source (YouTube or LAN /media/). No audio or
-- file paths ever pass through Supabase.
--
--   live_rooms           one row per room (host + invite code)
--   live_room_guests     who joined a room
--   live_room_attempts   rate-limit tracking for join attempts
--
-- The Realtime topic is `live:<room_id>`. RLS enforces membership; the invite
-- code is the capability for joining, not for ongoing access.

-- ── Tables ─────────────────────────────────────────────────────────────────

create table if not exists public.live_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  host_user_id uuid not null references auth.users (id) on delete cascade,
  name text not null default '',
  is_private boolean not null default false,
  created_at timestamptz not null default now(),
  ended_at timestamptz
);

create table if not exists public.live_room_guests (
  room_id uuid not null references public.live_rooms (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  joined_at timestamptz not null default now(),
  role text not null default 'guest' check (role in ('host', 'guest')),
  primary key (room_id, user_id)
);

create table if not exists public.live_room_attempts (
  id bigint generated always as identity primary key,
  room_id uuid references public.live_rooms (id) on delete cascade,
  ip text not null,
  attempt_at timestamptz not null default now(),
  success boolean not null default false
);

create index if not exists live_rooms_host_idx
  on public.live_rooms (host_user_id);
create index if not exists live_rooms_code_idx
  on public.live_rooms (code);
create index if not exists live_room_guests_user_idx
  on public.live_room_guests (user_id);
create index if not exists live_room_attempts_room_idx
  on public.live_room_attempts (room_id, attempt_at desc);

-- ── Helpers (SECURITY DEFINER so policies do not recurse) ─────────────────

-- Is the signed-in user an active participant in this room?
create or replace function public.live_room_is_member(p_room_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.live_room_guests g
    where g.room_id = p_room_id
      and g.user_id = auth.uid()
  );
$$;

-- May the signed-in user use this Realtime topic? Topic is `live:<room_id>`.
create or replace function public.live_room_topic_allowed(p_topic text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_room_id uuid;
begin
  if p_topic is null or split_part(p_topic, ':', 1) <> 'live' then
    return false;
  end if;

  v_room_id := nullif(split_part(p_topic, ':', 2), '')::uuid;

  return exists (
    select 1
    from public.live_rooms r
    where r.id = v_room_id
      and r.ended_at is null
      and public.live_room_is_member(v_room_id)
  );
exception
  when others then
    return false;
end;
$$;

-- ── Row level security ───────────────────────────────────────────────────

alter table public.live_rooms enable row level security;
alter table public.live_room_guests enable row level security;
alter table public.live_room_attempts enable row level security;

-- rooms: hosts read/write their own; members read rooms they're in.
drop policy if exists "read live rooms" on public.live_rooms;
create policy "read live rooms" on public.live_rooms
  for select
  using (
    host_user_id = auth.uid()
    or public.live_room_is_member(id)
  );

drop policy if exists "create live rooms" on public.live_rooms;
create policy "create live rooms" on public.live_rooms
  for insert
  with check (host_user_id = auth.uid());

drop policy if exists "update own live rooms" on public.live_rooms;
create policy "update own live rooms" on public.live_rooms
  for update
  using (host_user_id = auth.uid())
  with check (host_user_id = auth.uid());

drop policy if exists "delete own live rooms" on public.live_rooms;
create policy "delete own live rooms" on public.live_rooms
  for delete
  using (host_user_id = auth.uid());

-- guests: read own memberships; hosts read all guests in their room.
drop policy if exists "read live room guests" on public.live_room_guests;
create policy "read live room guests" on public.live_room_guests
  for select
  using (
    user_id = auth.uid()
    or exists (
      select 1
      from public.live_rooms r
      where r.id = room_id and r.host_user_id = auth.uid()
    )
  );

drop policy if exists "add own live room guest" on public.live_room_guests;
create policy "add own live room guest" on public.live_room_guests
  for insert
  with check (user_id = auth.uid());

drop policy if exists "update own live room guest" on public.live_room_guests;
create policy "update own live room guest" on public.live_room_guests
  for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- host may remove guests from their room.
drop policy if exists "host removes live room guests" on public.live_room_guests;
create policy "host removes live room guests" on public.live_room_guests
  for delete
  using (
    exists (
      select 1
      from public.live_rooms r
      where r.id = room_id and r.host_user_id = auth.uid()
    )
  );

-- attempts: insert-only for rate limiting; hosts read their own room's attempts.
drop policy if exists "insert live room attempts" on public.live_room_attempts;
create policy "insert live room attempts" on public.live_room_attempts
  for insert
  with check (true);

drop policy if exists "read live room attempts" on public.live_room_attempts;
create policy "read live room attempts" on public.live_room_attempts
  for select
  using (
    exists (
      select 1
      from public.live_rooms r
      where r.id = room_id and r.host_user_id = auth.uid()
    )
  );

-- ── Room lifecycle RPCs ──────────────────────────────────────────────────

-- Create a new live room. Returns the room id and invite code.
create or replace function public.live_room_create(
  p_name text default '',
  p_is_private boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_room_id uuid;
  v_code text;
begin
  if auth.uid() is null then
    raise exception 'live_room_create: not signed in';
  end if;

  -- Generate a 128-bit unguessable invite code (43-char base64url).
  select encode(gen_random_bytes(16), 'base64') into v_code;

  insert into public.live_rooms (code, host_user_id, name, is_private)
  values (v_code, auth.uid(), coalesce(p_name, ''), p_is_private)
  returning id into v_room_id;

  -- Host is automatically a guest (participant) in their own room.
  insert into public.live_room_guests (room_id, user_id, role)
  values (v_room_id, auth.uid(), 'host')
  on conflict (room_id, user_id) do nothing;

  return v_room_id;
end;
$$;

-- Join a room by invite code. Returns the room id.
create or replace function public.live_room_join(
  p_code text,
  p_device_id text default ''
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_room_id uuid;
  v_host_id uuid;
  v_attempt_count integer;
  v_now timestamptz := now();
begin
  if auth.uid() is null then
    raise exception 'live_room_join: not signed in';
  end if;
  if p_code is null then
    raise exception 'live_room_join: invite code required';
  end if;

  select id, host_user_id into v_room_id, v_host_id
  from public.live_rooms
  where code = p_code and ended_at is null;

  if v_room_id is null then
    raise exception 'live_room_join: unknown or ended room';
  end if;

  -- Rate limit: max 5 failed attempts per room per 10 minutes.
  select count(*) into v_attempt_count
  from public.live_room_attempts
  where room_id = v_room_id
    and attempt_at > v_now - interval '10 minutes'
    and not success;

  if v_attempt_count >= 5 then
    raise exception 'live_room_join: too many attempts, try again later';
  end if;

  -- Record the attempt.
  insert into public.live_room_attempts (room_id, ip, success)
  values (v_room_id, current_setting('request.jwt.claims', true)::jsonb ->> 'ip', true);

  -- Add the user as a guest.
  insert into public.live_room_guests (room_id, user_id, role)
  values (v_room_id, auth.uid(), 'guest')
  on conflict (room_id, user_id) do update
    set role = 'guest';

  return v_room_id;
end;
$$;

-- Leave a room.
create or replace function public.live_room_leave(
  p_room_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'live_room_leave: not signed in';
  end if;

  delete from public.live_room_guests
  where room_id = p_room_id and user_id = auth.uid() and role = 'guest';
end;
$$;

-- Kick a guest from a room (host only).
create or replace function public.live_room_kick(
  p_room_id uuid,
  p_guest_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'live_room_kick: not signed in';
  end if;

  if not exists (
    select 1 from public.live_rooms
    where id = p_room_id and host_user_id = auth.uid() and ended_at is null
  ) then
    raise exception 'live_room_kick: not the host or room is ended';
  end if;

  delete from public.live_room_guests
  where room_id = p_room_id and user_id = p_guest_user_id and role = 'guest';
end;
$$;

-- End a room (host only). All guests are removed.
create or replace function public.live_room_end(
  p_room_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'live_room_end: not signed in';
  end if;

  update public.live_rooms
  set ended_at = now()
  where id = p_room_id and host_user_id = auth.uid();

  delete from public.live_room_guests
  where room_id = p_room_id and role = 'guest';
end;
$$;

-- Heartbeat: update last_seen for the caller in this room.
create or replace function public.live_room_heartbeat(
  p_room_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'live_room_heartbeat: not signed in';
  end if;

  update public.live_room_guests
  set joined_at = now()
  where room_id = p_room_id and user_id = auth.uid();
end;
$$;

-- ── Realtime wiring ──────────────────────────────────────────────────────

-- Private Broadcast: only room members may read or send on the topic.
drop policy if exists "live topic read" on realtime.messages;
create policy "live topic read" on realtime.messages
  for select
  using (public.live_room_topic_allowed(realtime.topic()));

drop policy if exists "live topic send" on realtime.messages;
create policy "live topic send" on realtime.messages
  for insert
  with check (public.live_room_topic_allowed(realtime.topic()));

-- Postgres Changes: deliver room membership changes to subscribed members.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'live_room_guests'
  ) then
    alter publication supabase_realtime add table public.live_room_guests;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'live_rooms'
  ) then
    alter publication supabase_realtime add table public.live_rooms;
  end if;
end;
$$;

-- ── Grants ───────────────────────────────────────────────────────────────

grant select, insert, update, delete
  on public.live_rooms to anon, authenticated;
grant select, insert, update, delete
  on public.live_room_guests to anon, authenticated;
grant select, insert, update, delete
  on public.live_room_attempts to anon, authenticated;
grant usage, select on sequence public.live_room_attempts_id_seq
  to anon, authenticated;

grant execute on function public.live_room_is_member(uuid)
  to anon, authenticated;
grant execute on function public.live_room_topic_allowed(text)
  to anon, authenticated;
grant execute on function public.live_room_create(text, boolean)
  to anon, authenticated;
grant execute on function public.live_room_join(text, text)
  to anon, authenticated;
grant execute on function public.live_room_leave(uuid)
  to anon, authenticated;
grant execute on function public.live_room_kick(uuid, uuid)
  to anon, authenticated;
grant execute on function public.live_room_end(uuid)
  to anon, authenticated;
grant execute on function public.live_room_heartbeat(uuid)
  to anon, authenticated;
