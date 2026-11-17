-- Connect accounts v3 — bind relay membership to the Supabase auth session.
--
-- v2 authorised relay access by (user_id, status). Because the PC and phone
-- share the same account, the PC's active host row also authorised the phone
-- while that phone was still pending. Membership is now additionally keyed by
-- the JWT `session_id`, which is stable for one Supabase auth session and
-- differs between the PC and phone sessions.
--
-- A new sign-in session (or a different device) gets its own session_id and
-- must be approved again. Token refresh keeps the same session_id. If an
-- access token has no session_id claim, relay helpers fail closed.
--
-- This migration only changes membership/helper functions. Owner RPC checks,
-- approve/deny, table policies and grants are unchanged.

alter table public.connect_relay_members
  add column if not exists session_id text not null default '';

-- The signed-in PC creates or reuses its channel and registers as host for the
-- current auth session.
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
  v_session_id text := coalesce(auth.jwt() ->> 'session_id', '');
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
     status, email, session_id, approved_at, last_seen_at)
  values
    (v_channel_id, v_device_id, auth.uid(), 'host',
     coalesce(p_display_name, ''), coalesce(p_platform, ''),
     'active', v_email, v_session_id, now(), now())
  on conflict (channel_id, device_id) do update
    set user_id = excluded.user_id,
        role = 'host',
        display_name = excluded.display_name,
        platform = excluded.platform,
        status = 'active',
        email = excluded.email,
        session_id = excluded.session_id,
        approved_at = now(),
        last_seen_at = now();

  return v_channel_id;
end;
$$;

-- Repair/refresh the host row for an existing channel and current session.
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
  v_session_id text := coalesce(auth.jwt() ->> 'session_id', '');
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
     status, email, session_id, approved_at, last_seen_at)
  values
    (p_channel_id, v_device_id, auth.uid(), 'host',
     coalesce(p_display_name, ''), coalesce(p_platform, ''),
     'active', v_email, v_session_id, now(), now())
  on conflict (channel_id, device_id) do update
    set user_id = excluded.user_id,
        role = 'host',
        display_name = excluded.display_name,
        platform = excluded.platform,
        status = 'active',
        email = excluded.email,
        session_id = excluded.session_id,
        approved_at = now(),
        last_seen_at = now();
end;
$$;

-- Phone redeems the QR token into a pending membership for the current auth
-- session. A different session on the same device must be re-approved.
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
  v_session_id text := coalesce(auth.jwt() ->> 'session_id', '');
  v_hash text;
  v_pairing_id uuid;
  v_channel_id uuid;
  v_owner_user_id uuid;
  v_existing_status text;
  v_existing_session_id text;
  v_count integer;
  v_email text := coalesce(auth.jwt() ->> 'email', '');
begin
  if auth.uid() is null then
    raise exception 'connect_relay_redeem_pairing: not signed in';
  end if;
  if v_session_id = '' then
    raise exception 'connect_relay_redeem_pairing: session is required';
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

  select status, session_id
  into v_existing_status, v_existing_session_id
  from public.connect_relay_members
  where channel_id = v_channel_id and device_id = v_device_id;

  -- Same session retrying while already approved: idempotent success.
  if v_existing_status = 'active'
     and v_existing_session_id = v_session_id then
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
       status, email, session_id, approved_at, last_seen_at)
    values
      (v_channel_id, v_device_id, auth.uid(), 'client',
       coalesce(p_display_name, ''), coalesce(p_platform, ''),
       'pending', v_email, v_session_id, null, now());
  else
    -- Pending retry, or an active row from a different sign-in session:
    -- require PC approval for this session.
    update public.connect_relay_members
    set user_id = auth.uid(),
        display_name = coalesce(p_display_name, ''),
        platform = coalesce(p_platform, ''),
        status = 'pending',
        email = v_email,
        session_id = v_session_id,
        approved_at = null,
        last_seen_at = now()
    where channel_id = v_channel_id and device_id = v_device_id;
  end if;

  return v_channel_id;
end;
$$;

-- Only an active row for this exact auth session is a member.
create or replace function public.connect_relay_is_member(p_channel_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(auth.jwt() ->> 'session_id', '') <> ''
     and exists (
       select 1
       from public.connect_relay_members m
       where m.channel_id = p_channel_id
         and m.user_id = auth.uid()
         and m.status = 'active'
         and m.session_id = coalesce(auth.jwt() ->> 'session_id', '')
     );
$$;

-- Realtime topic access also requires an active row for this exact session.
create or replace function public.connect_relay_topic_allowed(p_topic text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_channel_id uuid;
  v_session_id text := coalesce(auth.jwt() ->> 'session_id', '');
begin
  if p_topic is null or split_part(p_topic, ':', 1) <> 'connect' then
    return false;
  end if;
  if v_session_id = '' then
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
      and m.session_id = v_session_id
      and c.revoked_at is null
  );
exception
  when others then
    return false;
end;
$$;
