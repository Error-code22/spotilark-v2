-- Live rooms online: 43-char base64url invite codes, guest cap (8),
-- failed-attempt rate limiting, and public-room browse for "Live now".
-- Applied after 20261217120000_live_rooms.sql.
--
-- Actual live_room_guests schema: (room_id, user_id, joined_at, role)
--   role in ('host', 'guest'); there is no separate status column.
-- Host freshness for browse = the host's live_room_guests.joined_at, which
-- live_room_heartbeat() refreshes every ~15s while the host app is open.

-- ── Invite codes: 32 random bytes, base64url without padding (43 chars) ────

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

  v_code := rtrim(
    translate(encode(gen_random_bytes(32), 'base64'), '+/', '-_'),
    '='
  );

  insert into public.live_rooms (code, host_user_id, name, is_private)
  values (v_code, auth.uid(), coalesce(p_name, ''), coalesce(p_is_private, false))
  returning id into v_room_id;

  -- Host is automatically a member (participant) in their own room.
  insert into public.live_room_guests (room_id, user_id, role)
  values (v_room_id, auth.uid(), 'host')
  on conflict (room_id, user_id) do nothing;

  return v_room_id;
end;
$$;

-- ── Active guest count (hosts are not counted against the guest cap) ───────

create or replace function public.live_room_guest_count(p_room_id uuid)
returns integer
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select count(*)::integer
  from public.live_room_guests
  where room_id = p_room_id
    and role = 'guest';
$$;

-- ── Join by invite code: rate limit (5 failures / 10 min), cap 8 guests ────
-- Signature unchanged: live_room_join(p_code text, p_device_id text) -> uuid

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
  v_attempt_count integer;
  v_guest_count integer;
  v_now timestamptz := now();
  v_actor text;
  v_already_member boolean;
begin
  if auth.uid() is null then
    raise exception 'live_room_join: not signed in';
  end if;
  if p_code is null or length(trim(p_code)) = 0 then
    raise exception 'live_room_join: invite code required';
  end if;

  -- Rate-limit bucket: client IP when PostgREST forwards one, otherwise the
  -- signed-in user id, so shared lab NATs do not lock each other out.
  v_actor := coalesce(
    nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'ip', ''),
    'user:' || auth.uid()::text
  );

  select id into v_room_id
  from public.live_rooms
  where code = trim(p_code) and ended_at is null;

  if v_room_id is null then
    select count(*) into v_attempt_count
    from public.live_room_attempts
    where room_id is null
      and ip = v_actor
      and not success
      and attempt_at > v_now - interval '10 minutes';
    if v_attempt_count < 5 then
      insert into public.live_room_attempts (room_id, ip, success)
      values (null, v_actor, false);
    end if;
    raise exception 'live_room_join: unknown or ended room';
  end if;

  select count(*) into v_attempt_count
  from public.live_room_attempts
  where room_id = v_room_id
    and ip = v_actor
    and not success
    and attempt_at > v_now - interval '10 minutes';
  if v_attempt_count >= 5 then
    raise exception 'live_room_join: too many attempts, try again later';
  end if;

  -- Re-joining an existing membership does not consume a guest slot.
  select exists (
    select 1 from public.live_room_guests
    where room_id = v_room_id and user_id = auth.uid()
  ) into v_already_member;

  if not v_already_member then
    v_guest_count := public.live_room_guest_count(v_room_id);
    if v_guest_count >= 8 then
      insert into public.live_room_attempts (room_id, ip, success)
      values (v_room_id, v_actor, false);
      raise exception 'live_room_join: room full';
    end if;
  end if;

  insert into public.live_room_attempts (room_id, ip, success)
  values (v_room_id, v_actor, true);

  insert into public.live_room_guests (room_id, user_id, role)
  values (v_room_id, auth.uid(), 'guest')
  on conflict (room_id, user_id) do update
    set role = case
          when live_room_guests.role = 'host' then 'host'
          else 'guest'
        end,
        joined_at = now();

  return v_room_id;
end;
$$;

-- ── Browse open public rooms for "Live now" ────────────────────────────────
-- Signed-in only. Returns rooms whose host heartbeat is fresh (< 60s),
-- not ended, and not private. Never exposes member-only private rooms.

create or replace function public.live_room_browse_typed()
returns table (
  room_id uuid,
  code text,
  name text,
  host_user_id uuid,
  created_at timestamptz,
  host_name text,
  guest_count integer
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    r.id as room_id,
    r.code,
    r.name,
    r.host_user_id,
    r.created_at,
    coalesce(
      nullif(u.raw_user_meta_data ->> 'display_name', ''),
      r.name
    ) as host_name,
    public.live_room_guest_count(r.id) as guest_count
  from public.live_rooms r
  join auth.users u on u.id = r.host_user_id
  where r.ended_at is null
    and r.is_private = false
    and exists (
      select 1
      from public.live_room_guests g
      where g.room_id = r.id
        and g.user_id = r.host_user_id
        and g.role = 'host'
        and g.joined_at > now() - interval '60 seconds'
    )
  order by r.created_at desc
  limit 50;
$$;

-- ── Grants ─────────────────────────────────────────────────────────────────

revoke all on function public.live_room_create(text, boolean) from public, anon;
revoke all on function public.live_room_guest_count(uuid) from public, anon;
revoke all on function public.live_room_join(text, text) from public, anon;
grant execute on function public.live_room_create(text, boolean) to authenticated;
grant execute on function public.live_room_guest_count(uuid) to authenticated;
grant execute on function public.live_room_join(text, text) to authenticated;

revoke all on function public.live_room_browse_typed() from public, anon;
grant execute on function public.live_room_browse_typed() to authenticated;
