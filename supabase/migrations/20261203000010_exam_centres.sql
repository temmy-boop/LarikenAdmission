-- 0010 — exam centres managed by the school
create table if not exists public.exam_centres (
  id         uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.sessions (id) on delete cascade,
  name       text not null,
  address    text,
  capacity   integer check (capacity is null or capacity > 0),
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  unique (session_id, name)
);

create index if not exists exam_centres_session_idx on public.exam_centres (session_id, is_active);

alter table public.exam_centres enable row level security;

drop policy if exists exam_centres_read on public.exam_centres;
create policy exam_centres_read on public.exam_centres
  for select to authenticated
  using (
    is_active
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER')
  );

-- ─── Admin CRUD ─────────────────────────────────────────────────────────────
create or replace function public.admin_save_exam_centre(p jsonb)
returns public.exam_centres
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.exam_centres;
  v_session uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER');

  v_session := coalesce(
    nullif(p ->> 'session_id', '')::uuid,
    (select current_session_id from public.portal_state where id = 1)
  );

  if nullif(p ->> 'id', '') is not null then
    update public.exam_centres set
      name      = coalesce(nullif(p ->> 'name', ''), name),
      address   = coalesce(p ->> 'address', address),
      capacity  = coalesce((p ->> 'capacity')::integer, capacity),
      is_active = coalesce((p ->> 'is_active')::boolean, is_active)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.exam_centres (session_id, name, address, capacity)
    values (v_session, nullif(p ->> 'name', ''), nullif(p ->> 'address', ''), (p ->> 'capacity')::integer)
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.admin_delete_exam_centre(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');
  delete from public.exam_centres where id = p_id;
end;
$$;

revoke all on function public.admin_save_exam_centre(jsonb) from public, anon, authenticated;
revoke all on function public.admin_delete_exam_centre(uuid) from public, anon, authenticated;
grant execute on function public.admin_save_exam_centre(jsonb) to authenticated;
grant execute on function public.admin_delete_exam_centre(uuid) to authenticated;

grant select on public.exam_centres to authenticated;

-- Applications track when the emailed copy was sent, so a retry cannot spam.
alter table public.applications add column if not exists copy_sent_at timestamptz;
