-- Handle_updated_at trigger helper — required by 20261116121500_connect_relay.sql:74-78

create or replace function public.handle_updated_at()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- Ensure the trigger from the first migration works (idempotent)
drop trigger if exists set_connect_relay_state_updated_at
  on public.connect_relay_state;
create trigger set_connect_relay_state_updated_at
  before update on public.connect_relay_state
  for each row execute function public.handle_updated_at();