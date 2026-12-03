-- 0015 — notification bookkeeping
alter table public.applications
  add column if not exists admission_notice_sent_at timestamptz;

create index if not exists message_log_created_idx on public.message_log (created_at desc);
