-- 0036 — admin controls
-- • Admission (acceptance) fee on sessions
-- • PIN lifecycle: active / used / inactive, configurable uses per card
-- • Tenant-scoped PIN visibility
-- • Admin RPCs for PIN analytics + management and school profile editing

-- ─── Session fees ──────────────────────────────────────────────────────────
alter table public.sessions
  add column if not exists admission_fee numeric(12, 2) not null default 0;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'sessions_admission_fee_check'
  ) then
    alter table public.sessions
      add constraint sessions_admission_fee_check check (admission_fee >= 0);
  end if;
end;
$$;

-- ─── PIN lifecycle ─────────────────────────────────────────────────────────
alter table public.pins
  add column if not exists max_uses integer not null default 1,
  add column if not exists use_count integer not null default 0;

-- Older rows were single-use.
update public.pins
   set use_count = 1
 where used_at is not null
   and use_count = 0;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'pins_max_uses_check') then
    alter table public.pins add constraint pins_max_uses_check check (max_uses >= 1);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'pins_use_count_check') then
    alter table public.pins add constraint pins_use_count_check check (use_count >= 0);
  end if;
end;
$$;

create index if not exists pins_session_status_idx
  on public.pins (session_id, revoked_at, use_count, max_uses);

-- Staff only ever see cards belonging to their own school.
drop policy if exists pins_staff_read on public.pins;
create policy pins_staff_read on public.pins
  for select to authenticated
  using (
    public.has_role('SUPER_ADMIN')
    or (
      public.has_role('ADMIN', 'REGISTRAR')
      and exists (
        select 1
          from public.sessions s
         where s.id = pins.session_id
           and s.school_id = public.my_school_id()
      )
    )
  );

drop policy if exists pin_orders_staff_read on public.pin_orders;
create policy pin_orders_staff_read on public.pin_orders
  for select to authenticated
  using (
    public.has_role('SUPER_ADMIN')
    or (
      public.has_role('ADMIN', 'REGISTRAR', 'FINANCE')
      and school_id = public.my_school_id()
    )
  );

-- ─── Sessions: create/edit, including all three fees ───────────────────────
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
    if not exists (
      select 1
        from public.sessions s
       where s.id = (p ->> 'id')::uuid
         and (
           public.has_role('SUPER_ADMIN')
           or s.school_id = public.my_school_id()
         )
    ) then
      raise exception 'not authorised' using errcode = '42501';
    end if;

    update public.sessions set
      name            = coalesce(nullif(btrim(p ->> 'name'), ''), name),
      status          = coalesce((nullif(p ->> 'status', ''))::public.session_status, status),
      application_fee = coalesce((nullif(p ->> 'application_fee', ''))::numeric, application_fee),
      admission_fee   = coalesce((nullif(p ->> 'admission_fee', ''))::numeric, admission_fee),
      pin_price       = coalesce((nullif(p ->> 'pin_price', ''))::numeric, pin_price),
      pin_required    = coalesce((nullif(p ->> 'pin_required', ''))::boolean, pin_required),
      form_prefix     = coalesce(nullif(btrim(p ->> 'form_prefix'), ''), form_prefix),
      opens_at        = coalesce((nullif(p ->> 'opens_at', ''))::timestamptz, opens_at),
      closes_at       = coalesce((nullif(p ->> 'closes_at', ''))::timestamptz, closes_at),
      exam_date       = coalesce((nullif(p ->> 'exam_date', ''))::date, exam_date),
      updated_at      = now()
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    if v_school is null then
      raise exception 'This account is not linked to a school.';
    end if;

    insert into public.sessions (
      name, status, application_fee, admission_fee, pin_price, pin_required,
      form_prefix, opens_at, closes_at, exam_date, school_id
    ) values (
      nullif(btrim(p ->> 'name'), ''),
      coalesce((nullif(p ->> 'status', ''))::public.session_status, 'DRAFT'),
      coalesce((nullif(p ->> 'application_fee', ''))::numeric, 0),
      coalesce((nullif(p ->> 'admission_fee', ''))::numeric, 0),
      coalesce((nullif(p ->> 'pin_price', ''))::numeric, 0),
      coalesce((nullif(p ->> 'pin_required', ''))::boolean, true),
      coalesce(nullif(btrim(p ->> 'form_prefix'), ''), 'LAR'),
      (nullif(p ->> 'opens_at', ''))::timestamptz,
      (nullif(p ->> 'closes_at', ''))::timestamptz,
      (nullif(p ->> 'exam_date', ''))::date,
      v_school
    )
    returning * into v;
  end if;

  return v;
end;
$$;

revoke all on function public.admin_save_session(jsonb) from public, anon, authenticated;
grant execute on function public.admin_save_session(jsonb) to authenticated;

-- ─── School profile: admins can keep contact/address details current ──────
create or replace function public.admin_save_school_profile(p jsonb)
returns public.schools
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.schools;
  v_school uuid := coalesce(nullif(p ->> 'school_id', '')::uuid, public.my_school_id());
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if v_school is null then
    raise exception 'This account is not linked to a school.';
  end if;
  if public.my_school_id() is not null and v_school <> public.my_school_id() then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  update public.schools set
    name     = coalesce(nullif(btrim(p ->> 'name'), ''), name),
    address  = case when p ? 'address'  then nullif(btrim(p ->> 'address'), '')  else address  end,
    phone    = case when p ? 'phone'    then nullif(btrim(p ->> 'phone'), '')    else phone    end,
    email    = case when p ? 'email'    then nullif(btrim(p ->> 'email'), '')    else email    end,
    tagline  = case when p ? 'tagline'  then nullif(btrim(p ->> 'tagline'), '')  else tagline  end
  where id = v_school
  returning * into v;

  return v;
end;
$$;

revoke all on function public.admin_save_school_profile(jsonb) from public, anon, authenticated;
grant execute on function public.admin_save_school_profile(jsonb) to authenticated;

-- ─── PIN batches with configurable uses per card ───────────────────────────
drop function if exists public.admin_create_pin_batch(integer);

create or replace function public.admin_create_pin_batch(
  p_count integer default 50,
  p_max_uses integer default 1
)
returns table (code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_school  uuid := public.my_school_id();
  v_session uuid;
  v_batch   uuid := gen_random_uuid();
  v_code    text;
  v_hash    text;
  v_uses    integer := least(greatest(coalesce(p_max_uses, 1), 1), 100);
  i         integer;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  if v_school is not null then
    select current_session_id into v_session
      from public.school_state where school_id = v_school;
  else
    select current_session_id into v_session
      from public.portal_state where id = 1;
  end if;

  if v_session is null then
    raise exception 'Set a current admission session first.';
  end if;

  for i in 1..least(greatest(coalesce(p_count, 1), 1), 500) loop
    v_code := 'LAR' || (
      select string_agg(
        substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (1 + floor(random() * 32))::int, 1),
        ''
      )
      from generate_series(1, 5)
    );
    v_hash := encode(extensions.digest(v_code || 'LARIKEN_PIN_V1', 'sha256'), 'hex');

    insert into public.pins (
      session_id, code_hash, code_hint, batch_id, created_by, max_uses
    ) values (
      v_session, v_hash, right(v_code, 4), v_batch, auth.uid(), v_uses
    );

    code := v_code;
    return next;
  end loop;
end;
$$;

revoke all on function public.admin_create_pin_batch(integer, integer) from public, anon, authenticated;
grant execute on function public.admin_create_pin_batch(integer, integer) to authenticated;

-- ─── PIN analytics + management ────────────────────────────────────────────
create or replace function public.admin_pin_stats(p_session uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_school  uuid := public.my_school_id();
  v_session uuid := p_session;
  v_cards   jsonb;
  v_money   jsonb;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  if v_session is null and v_school is not null then
    select current_session_id into v_session
      from public.school_state where school_id = v_school;
  end if;

  select jsonb_build_object(
           'session_id', v_session,
           'generated', count(*),
           'active', count(*) filter (
             where p.revoked_at is null and p.use_count < p.max_uses
           ),
           'used', count(*) filter (
             where p.revoked_at is null and p.use_count >= p.max_uses
           ),
           'inactive', count(*) filter (where p.revoked_at is not null),
           'uses', coalesce(sum(p.use_count), 0),
           'batches', count(distinct p.batch_id)
         )
    into v_cards
    from public.pins p
    join public.sessions s on s.id = p.session_id
   where (v_session is null or p.session_id = v_session)
     and (v_school is null or s.school_id = v_school);

  select jsonb_build_object(
           'sold', count(*),
           'revenue', coalesce(sum(o.amount), 0)
         )
    into v_money
    from public.pin_orders o
    join public.sessions s on s.id = o.session_id
   where o.status = 'PAID'
     and (v_session is null or o.session_id = v_session)
     and (v_school is null or s.school_id = v_school);

  return coalesce(v_cards, '{}'::jsonb) || coalesce(v_money, '{}'::jsonb);
end;
$$;

revoke all on function public.admin_pin_stats(uuid) from public, anon, authenticated;
grant execute on function public.admin_pin_stats(uuid) to authenticated;

create or replace function public.admin_list_pins(
  p_session uuid default null,
  p_status text default null,
  p_search text default null,
  p_limit integer default 200,
  p_offset integer default 0
)
returns table (
  id uuid,
  session_id uuid,
  batch_id uuid,
  code_hint text,
  status text,
  use_count integer,
  max_uses integer,
  assigned_to uuid,
  assigned_email text,
  created_at timestamptz,
  used_at timestamptz,
  revoked_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_school  uuid := public.my_school_id();
  v_session uuid := p_session;
  v_status  text := upper(nullif(btrim(p_status), ''));
  v_search  text := nullif(btrim(p_search), '');
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  if v_session is null and v_school is not null then
    select current_session_id into v_session
      from public.school_state where school_id = v_school;
  end if;

  return query
  select
    p.id,
    p.session_id,
    p.batch_id,
    p.code_hint,
    case
      when p.revoked_at is not null then 'INACTIVE'
      when p.use_count >= p.max_uses then 'USED'
      else 'ACTIVE'
    end as status,
    p.use_count,
    p.max_uses,
    p.assigned_to,
    u.email::text as assigned_email,
    p.created_at,
    p.used_at,
    p.revoked_at
  from public.pins p
  join public.sessions s on s.id = p.session_id
  left join auth.users u on u.id = p.assigned_to
  where (v_session is null or p.session_id = v_session)
    and (v_school is null or s.school_id = v_school)
    and (
      v_status is null
      or v_status = ''
      or (
        case
          when p.revoked_at is not null then 'INACTIVE'
          when p.use_count >= p.max_uses then 'USED'
          else 'ACTIVE'
        end
      ) = v_status
    )
    and (
      v_search is null
      or p.code_hint ilike '%' || v_search || '%'
      or u.email ilike '%' || v_search || '%'
      or p.batch_id::text = v_search
    )
  order by p.created_at desc
  limit least(greatest(coalesce(p_limit, 200), 1), 500)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

revoke all on function public.admin_list_pins(uuid, text, text, integer, integer)
  from public, anon, authenticated;
grant execute on function public.admin_list_pins(uuid, text, text, integer, integer)
  to authenticated;

create or replace function public.admin_update_pin(
  p_pin uuid,
  p_max_uses integer default null,
  p_active boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.pins;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  select p.* into v
    from public.pins p
    join public.sessions s on s.id = p.session_id
   where p.id = p_pin
     and (
       public.has_role('SUPER_ADMIN')
       or s.school_id = public.my_school_id()
     );

  if v.id is null then
    raise exception 'Card not found.' using errcode = 'P0002';
  end if;

  update public.pins set
    max_uses = case
      when p_max_uses is null then max_uses
      else least(greatest(p_max_uses, use_count, 1), 100)
    end,
    revoked_at = case
      when p_active is null then revoked_at
      when p_active then null
      else coalesce(revoked_at, now())
    end
  where id = v.id
  returning * into v;

  return jsonb_build_object(
    'id', v.id,
    'use_count', v.use_count,
    'max_uses', v.max_uses,
    'revoked_at', v.revoked_at
  );
end;
$$;

revoke all on function public.admin_update_pin(uuid, integer, boolean)
  from public, anon, authenticated;
grant execute on function public.admin_update_pin(uuid, integer, boolean)
  to authenticated;

-- ─── Applicant-side checks honour multi-use cards ─────────────────────────
create or replace function public.check_pin(p_code text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v public.pins;
begin
  if auth.uid() is null then
    return false;
  end if;

  select * into v
    from public.pins
   where code_hash = encode(
           extensions.digest(upper(btrim(p_code)) || 'LARIKEN_PIN_V1', 'sha256'), 'hex')
     and revoked_at is null
     and use_count < max_uses
   limit 1;

  if v.id is null then
    return false;
  end if;
  if v.assigned_to is not null and v.assigned_to <> auth.uid() then
    return false;
  end if;
  return true;
end;
$$;

create or replace function public.my_pin_status()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'has_unused_pin', exists (
      select 1
        from public.pins p
       where p.assigned_to = auth.uid()
         and p.revoked_at is null
         and p.use_count < p.max_uses
    )
  );
$$;

revoke all on function public.my_pin_status() from public, anon, authenticated;
grant execute on function public.my_pin_status() to authenticated;

-- ─── submit_application: consume one use, not the whole card ───────────────
create or replace function public.submit_application(
  p_code text,
  p jsonb,
  p_school_slug text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pin      public.pins;
  v_session  public.sessions;
  v_school   uuid;
  v_state    public.school_state;
  v_app_no   text;
  v_exam_no  text;
  v_app_id   uuid := gen_random_uuid();
  v_email    text;
  v_rating   text;
begin
  if auth.uid() is null then
    raise exception 'Please sign in before submitting.' using errcode = '28000';
  end if;

  if nullif(btrim(p_school_slug), '') is not null then
    select id into v_school from public.schools
     where lower(slug) = lower(btrim(p_school_slug)) limit 1;
  else
    select id into v_school from public.schools
     where status = 'ACTIVE' order by created_at limit 1;
  end if;

  if v_school is null then
    raise exception 'No school is configured for this portal.';
  end if;

  select * into v_state from public.school_state where school_id = v_school;
  select * into v_session from public.sessions where id = v_state.current_session_id;

  if v_session.id is null then
    raise exception 'No admission session is open.';
  end if;
  if not public.session_is_open(v_session.id) then
    raise exception 'Admissions are closed.';
  end if;

  select * into v_pin
    from public.pins
   where code_hash = encode(
           extensions.digest(upper(btrim(p_code)) || 'LARIKEN_PIN_V1', 'sha256'), 'hex')
     and session_id = v_session.id
     and revoked_at is null
     and use_count < max_uses
   limit 1;

  if v_pin.id is null then
    raise exception 'That registration PIN is not valid.';
  end if;
  if v_pin.assigned_to is not null and v_pin.assigned_to <> auth.uid() then
    raise exception 'That PIN is already in use by another applicant.';
  end if;

  select email into v_email from auth.users where id = auth.uid();

  v_rating := nullif(p ->> 'academic_rating', '');
  if v_rating is not null and v_rating not in ('Very Good', 'Good', 'Average', 'Barely Average') then
    v_rating := null;
  end if;

  v_app_no  := public.next_admission_no(v_session.id, 'application');
  v_exam_no := public.next_admission_no(v_session.id, 'exam');

  insert into public.applications (
    id, session_id, profile_id, application_no, exam_no, pin_id, status, school_id,
    surname, first_name, middle_name, gender, phone, email, date_of_birth,
    place_of_birth, nationality, religion, state_of_origin, lga, address,
    sibling_in_college, languages, previous_schools, principal_contact,
    proposed_class, mother_title, mother_name, mother_phone, mother_email,
    mother_occupation, mother_employer, father_title, father_name, father_phone,
    father_email, father_occupation, father_employer, sponsor, sponsor_other,
    awards, favourite_subject, academic_rating, suspension_details,
    declaration_name, declaration_signed_at, guardian_name, guardian_phone,
    guardian_email, guardian_relationship, passport_path, exam_centre
  ) values (
    v_app_id, v_session.id, auth.uid(), v_app_no, v_exam_no, v_pin.id, 'SUBMITTED', v_school,
    nullif(p ->> 'surname', ''), nullif(p ->> 'first_name', ''),
    nullif(p ->> 'middle_name', ''), nullif(p ->> 'gender', ''),
    coalesce(nullif(p ->> 'phone', ''), ''),
    coalesce(v_email, p ->> 'email'),
    (p ->> 'date_of_birth')::date,
    nullif(p ->> 'place_of_birth', ''), coalesce(p ->> 'nationality', 'Nigerian'),
    nullif(p ->> 'religion', ''), nullif(p ->> 'state_of_origin', ''),
    nullif(p ->> 'lga', ''), nullif(p ->> 'address', ''),
    nullif(p ->> 'sibling_in_college', ''),
    coalesce((p -> 'languages')::jsonb, '[]'::jsonb),
    coalesce((p -> 'previous_schools')::jsonb, '[]'::jsonb),
    nullif(p ->> 'principal_contact', ''),
    coalesce(nullif(p ->> 'proposed_class', ''), 'JSS 1'),
    nullif(p ->> 'mother_title', ''), nullif(p ->> 'mother_name', ''),
    nullif(p ->> 'mother_phone', ''), nullif(p ->> 'mother_email', ''),
    nullif(p ->> 'mother_occupation', ''), nullif(p ->> 'mother_employer', ''),
    nullif(p ->> 'father_title', ''), nullif(p ->> 'father_name', ''),
    nullif(p ->> 'father_phone', ''), nullif(p ->> 'father_email', ''),
    nullif(p ->> 'father_occupation', ''), nullif(p ->> 'father_employer', ''),
    nullif(p ->> 'sponsor', ''), nullif(p ->> 'sponsor_other', ''),
    nullif(p ->> 'awards', ''), nullif(p ->> 'favourite_subject', ''),
    v_rating, nullif(p ->> 'suspension_details', ''),
    nullif(p ->> 'declaration_name', ''), now(),
    nullif(p ->> 'guardian_name', ''), nullif(p ->> 'guardian_phone', ''),
    nullif(p ->> 'guardian_email', ''), nullif(p ->> 'guardian_relationship', ''),
    nullif(p ->> 'passport_path', ''), nullif(p ->> 'exam_centre', '')
  );

  update public.pins
     set use_count = use_count + 1,
         used_at = now(),
         assigned_to = case
           when max_uses <= 1 then coalesce(assigned_to, auth.uid())
           else assigned_to
         end
   where id = v_pin.id;

  insert into public.notifications (profile_id, title, body, link)
  values (
    auth.uid(),
    'Application received',
    'Your application ' || v_app_no || ' has been received. Your examination number is ' || v_exam_no || '.',
    '/progress'
  );

  return jsonb_build_object(
    'application_id', v_app_id,
    'application_no', v_app_no,
    'exam_no', v_exam_no,
    'school_id', v_school
  );
end;
$$;

revoke all on function public.submit_application(text, jsonb, text)
  from public, anon, authenticated;
grant execute on function public.submit_application(text, jsonb, text)
  to authenticated;

-- ─── Public context exposes the admission fee ─────────────────────────────
create or replace function public.school_context(p_slug text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_school  public.schools;
  v_state   public.school_state;
  v_session public.sessions;
begin
  if p_slug is not null then
    select * into v_school from public.schools
     where lower(slug) = lower(p_slug) limit 1;
  end if;

  if v_school.id is null then
    select * into v_school from public.schools
     where status = 'ACTIVE' order by created_at limit 1;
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
      'admission_fee', v_session.admission_fee,
      'pin_price', v_session.pin_price,
      'pin_required', v_session.pin_required,
      'exam_date', v_session.exam_date
    ) end
  );
end;
$$;

revoke all on function public.school_context(text) from public, anon, authenticated;
grant execute on function public.school_context(text) to anon, authenticated;
