-- Feedback reports (Settings -> Feedback): bug reports and feature requests.
--
-- The app works without an account: it uses the public anon key and writes
-- to a local Drift outbox first, then uploads screenshots + row when online.
-- The developer reads and triages reports from the Supabase dashboard (or the
-- service role). The anon/authenticated roles may INSERT only:
--
--   public.feedback_reports   one row per report; client_id is idempotency key
--   storage bucket feedback-images (private)   up to 4 images per report
--
-- RLS has no SELECT/UPDATE/DELETE policy for anon/authenticated, so users can
-- never read other people's reports or screenshots.

-- ── Table ────────────────────────────────────────────────────────────────────

create table if not exists public.feedback_reports (
  id uuid primary key default gen_random_uuid(),
  client_id text not null unique check (char_length(client_id) between 16 and 64),
  kind text not null check (kind in ('bug', 'feature')),
  title text not null default '' check (char_length(title) <= 120),
  details text not null check (char_length(details) between 1 and 4000),
  contact text,
  app_version text not null default '',
  build_number text not null default '',
  platform text not null default '',
  image_paths jsonb not null default '[]'::jsonb
    check (
      jsonb_typeof(image_paths) = 'array'
      and jsonb_array_length(image_paths) <= 4
    ),
  -- Triage state, maintained by the developer in the dashboard.
  status text not null default 'new'
    check (status in ('new', 'triaged', 'in_progress', 'fixed', 'closed', 'wontfix')),
  developer_notes text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists feedback_reports_created_idx
  on public.feedback_reports (created_at desc);
create index if not exists feedback_reports_kind_status_idx
  on public.feedback_reports (kind, status);
create index if not exists feedback_reports_status_idx
  on public.feedback_reports (status)
  where status = 'new';

drop trigger if exists set_feedback_reports_updated_at
  on public.feedback_reports;
create trigger set_feedback_reports_updated_at
  before update on public.feedback_reports
  for each row execute function public.handle_updated_at();

-- ── Row level security: insert-only for app clients ─────────────────────────

alter table public.feedback_reports enable row level security;

drop policy if exists "submit feedback" on public.feedback_reports;
create policy "submit feedback" on public.feedback_reports
  for insert
  to anon, authenticated
  with check (
    status = 'new'
    and developer_notes = ''
    and char_length(details) between 1 and 4000
    and char_length(title) <= 120
    and jsonb_typeof(image_paths) = 'array'
    and jsonb_array_length(image_paths) <= 4
  );

-- No SELECT / UPDATE / DELETE policies on purpose: app clients cannot read,
-- edit or erase feedback. The developer uses the dashboard / service role,
-- which bypasses RLS.

-- ── Grants ───────────────────────────────────────────────────────────────────

revoke all on table public.feedback_reports from public, anon, authenticated;
grant insert on table public.feedback_reports to anon, authenticated;
grant select, insert, update, delete on table public.feedback_reports to service_role;

-- ── Private Storage bucket for screenshots ───────────────────────────────────

insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'feedback-images',
  'feedback-images',
  false,
  10485760,
  array['image/png', 'image/jpeg', 'image/webp', 'image/gif']
)
on conflict (id) do nothing;

-- Upload only. Objects are stored under `<client_id>/<index>.<ext>`; the
-- bucket is private, so viewing them requires the dashboard / service role.
drop policy if exists "feedback images upload" on storage.objects;
create policy "feedback images upload" on storage.objects
  for insert
  to anon, authenticated
  with check (
    bucket_id = 'feedback-images'
    and (storage.foldername(name))[1] is not null
  );

-- No SELECT / UPDATE / DELETE policy for anon/authenticated on storage.objects
-- for this bucket: users cannot list or read anyone's screenshots.
