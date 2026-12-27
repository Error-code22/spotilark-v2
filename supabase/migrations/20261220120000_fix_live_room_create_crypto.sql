-- Fix live_room_create: pgcrypto lives in the `extensions` schema on Supabase,
-- while the function pins `search_path = public, pg_temp`. The unqualified
-- gen_random_bytes() call therefore failed at runtime with
-- "function gen_random_bytes(integer) does not exist", surfacing in the app as
-- "Online room unavailable. LAN room still works."
--
-- Re-create the function with the schema-qualified call (same signature, so
-- existing grants are preserved), mirroring connect_accounts.sql.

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
    translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/', '-_'),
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

revoke all on function public.live_room_create(text, boolean) from public, anon;
grant execute on function public.live_room_create(text, boolean) to authenticated;
