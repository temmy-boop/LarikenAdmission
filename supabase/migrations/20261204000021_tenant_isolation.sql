-- 0021 — tenant isolation: per-school state + scoped application access

-- ─── Slugs (for public entry points) ────────────────────────────────────────
alter table public.schools add column if not exists slug text;
update public.schools
   set slug = lower(regexp_replace(name, '[^a-zA-Z0-9]+', '-', 'g'))
 where slug is null;
create unique index if not exists schools_slug_key on public.schools (lower(slug));

-- ─── Per-school portal state ────────────────────────────────────────────────
create table if not exists public.school_state (
  school_id          uuid primary key references public.schools (id) on delete cascade,
  current_session_id uuid references public.sessions (id),
  admissions_open    boolean not null default false,
  updated_at         timestamptz not null default now()
);

insert into public.school_state (school_id, current_session_id, admissions_open)
select sc.id, ps.current_session_id, ps.admissions_open
  from public.schools sc
 cross join public.portal_state ps
 where ps.id = 1
on conflict (school_id) do nothing;

alter table public.school_state enable row level security;

drop policy if exists school_state_read on public.school_state;
create policy school_state_read on public.school_state
  for select to anon, authenticated using (true);

revoke all on public.school_state from anon, authenticated;
grant select on public.school_state to anon, authenticated;

-- ─── Admissions gate uses the school's own switch ──────────────────────────
create or replace function public.session_is_open(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
      select 1
        from public.sessions s
        join public.school_state st on st.school_id = s.school_id
       where s.id = p_session
         and s.status = 'OPEN'
         and st.admissions_open
         and public.school_can_operate(s.school_id)
    )
    and not coalesce(
      (select pm.maintenance_mode from public.platform_settings pm where pm.id = 1),
      false
    );
$$;

grant execute on function public.session_is_open(uuid) to authenticated, anon;

-- ─── Staff act on their own school only ────────────────────────────────────
create or replace function public.admin_set_admissions_open(p_open boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_school uuid := public.my_school_id();
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if v_school is null then
    raise exception 'This account is not linked to a school.';
  end if;

  insert into public.school_state (school_id, admissions_open)
  values (v_school, coalesce(p_open, false))
  on conflict (school_id) do update
    set admissions_open = excluded.admissions_open, updated_at = now();
end;
$$;

create or replace function public.admin_set_current_session(p_session uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare v_school uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  select school_id into v_school from public.sessions where id = p_session;
  if v_school is null then
    raise exception 'Session not found.';
  end if;

  if public.my_school_id() is not null and public.my_school_id() <> v_school then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  insert into public.school_state (school_id, current_session_id)
  values (v_school, p_session)
  on conflict (school_id) do update
    set current_session_id = excluded.current_session_id, updated_at = now();
end;
$$;

-- New sessions belong to the creator's school.
create or replace function public.admin_save_session(p jsonb)
returns public.sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.sessions;
  v_school uuid := coalesce(nullif(p ->> 'school_id', '')::uuid, public.my_school_id());
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if nullif(p ->> 'id', '') is not null then
    update public.sessions set
      name            = coalesce(nullif(p ->> 'name', ''), name),
      status          = coalesce((p ->> 'status')::public.session_status, status),
      application_fee = coalesce((p ->> 'application_fee')::numeric, application_fee),
      pin_price       = coalesce((p ->> 'pin_price')::numeric, pin_price),
      pin_required    = coalesce((p ->> 'pin_required')::boolean, pin_required),
      form_prefix     = coalesce(nullif(p ->> 'form_prefix', ''), form_prefix),
      opens_at        = coalesce((p ->> 'opens_at')::timestamptz, opens_at),
      closes_at       = coalesce((p ->> 'closes_at')::timestamptz, closes_at),
      exam_date       = coalesce((p ->> 'exam_date')::date, exam_date)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.sessions (
      name, status, application_fee, pin_price, pin_required, form_prefix,
      opens_at, closes_at, exam_date, school_id
    ) values (
      nullif(p ->> 'name', ''),
      coalesce((p ->> 'status')::public.session_status, 'DRAFT'),
      coalesce((p ->> 'application_fee')::numeric, 0),
      coalesce((p ->> 'pin_price')::numeric, 0),
      coalesce((p ->> 'pin_required')::boolean, true),
      coalesce(nullif(p ->> 'form_prefix', ''), 'LAR'),
      (p ->> 'opens_at')::timestamptz,
      (p ->> 'closes_at')::timestamptz,
      (p ->> 'exam_date')::date,
      v_school
    )
    returning * into v;
  end if;

  return v;
end;
$$;

-- ─── Applications: staff only see their own school ─────────────────────────
drop policy if exists applications_read on public.applications;
create policy applications_read on public.applications
  for select to authenticated
  using (
    profile_id = auth.uid()
    or (
      public.has_role('SUPER_ADMIN')
    )
    or (
      public.has_role('ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
      and school_id = public.my_school_id()
    )
  );

-- ─── Public context: branding + current session for the default school ─────
create or replace function public.school_context(p_slug text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_school public.schools;
  v_state  public.school_state;
  v_session public.sessions;
begin
  if p_slug is not null then
    select * into v_school from public.schools where lower(slug) = lower(p_slug) limit 1;
  end if;

  if v_school.id is null then
    select * into v_school from public.schools where status = 'ACTIVE' order by created_at limit 1;
  end if;

  if v_school.id is null then
    return null;
  end if;

  select * into v_state from public.school_state where school_id = v_school.id;
  if v_state.current_session_id is not null then
    select * into v_session from public.sessions where id = v_state.current_session_id;
  end if;

  return jsonb_build_object(
    'school_id', v_school.id,
    'slug', v_school.slug,
    'name', v_school.name,
    'tagline', v_school.tagline,
    'logo_url', v_school.logo_url,
    'primary_color', v_school.primary_color,
    'accent_color', v_school.accent_color,
    'address', v_school.address,
    'phone', v_school.phone,
    'email', v_school.email,
    'status', v_school.status,
    'admissions_open', coalesce(v_state.admissions_open, false),
    'session', case when v_session.id is null then null else jsonb_build_object(
      'id', v_session.id,
      'name', v_session.name,
      'status', v_session.status,
      'application_fee', v_session.application_fee,
      'pin_price', v_session.pin_price,
      'pin_required', v_session.pin_required,
      'exam_date', v_session.exam_date
    ) end
  );
end;
$$;

revoke all on function public.school_context(text) from public, anon, authenticated;
grant execute on function public.school_context(text) to anon, authenticated;
