-- Connect relay — composite index for session-bound membership checks.
--
-- After 20261117130000, connect_relay_is_member() and
-- connect_relay_topic_allowed() filter on:
--
--   channel_id = ?, user_id = auth.uid(), status = 'active',
--   session_id = auth.jwt() ->> 'session_id'
--
-- The v2 index connect_relay_members_status_idx covers (channel_id, status)
-- only, and connect_relay_members_user_idx covers (user_id) only. This
-- composite index lets the RLS helper resolve membership with a single index
-- probe on every relay table read/write and every Realtime topic check.
--
-- Additive and safe to apply on top of 20261117130000_connect_session_binding.

create index if not exists connect_relay_members_session_idx
  on public.connect_relay_members (channel_id, user_id, status, session_id);
