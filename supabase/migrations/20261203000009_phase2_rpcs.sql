-- 0009 — Phase 2 RPCs: sessions, PINs, application submission
-- All writes are server-side. The client only calls these functions.

-- ─── Staff guard ────────────────────────────────────────────────────────────
create or replace function public.require_staff(variadic roles text[])
returns void
language plpgsql
stable
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;
  if not public.has_role(variadic roles) then
    raise exception 'not authorised' using errcode = '42501';
  end if;
end;
$$;

-- ─── Sessions ───────────────────────────────────────────────────────────────
create or replace function public.admin_save_session(p jsonb)
returns public.sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.sessions;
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
      opens_at, closes_at, exam_date
    ) values (
      nullif(p ->> 'name', ''),
      coalesce((p ->> 'status')::public.session_status, 'DRAFT'),
      coalesce((p ->> 'application_fee')::numeric, 0),
      coalesce((p ->> 'pin_price')::numeric, 0),
      coalesce((p ->> 'pin_required')::boolean, true),
      coalesce(nullif(p ->> 'form_prefix', ''), 'LAR'),
      (p ->> 'opens_at')::timestamptz,
      (p ->> 'closes_at')::timestamptz,
      (p ->> 'exam_date')::date
    )
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.admin_set_current_session(p_session uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');
  update public.portal_state set current_session_id = p_session where id = 1;
end;
$$;

create or replace function public.admin_set_admissions_open(p_open boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');
  update public.portal_state set admissions_open = p_open where id = 1;
end;
$$;

-- ─── PIN batches ────────────────────────────────────────────────────────────
-- Codes are returned once, in plaintext, for printing. Only the hash is stored.
create or replace function public.admin_create_pin_batch(p_count integer default 50)
returns table (code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session uuid;
  v_batch   uuid := gen_random_uuid();
  v_code    text;
  v_hash    text;
  i         integer;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  select current_session_id into v_session from public.portal_state where id = 1;
  if v_session is null then
    raise exception 'Set a current admission session first.';
  end if;

  for i in 1..least(greatest(p_count, 1), 500) loop
    v_code := 'LAR' || (
      select string_agg(
        substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (1 + floor(random() * 32))::int, 1),
        ''
      )
      from generate_series(1, 5)
    );
    v_hash := encode(extensions.digest(v_code || 'LARIKEN_PIN_V1', 'sha256'), 'hex');

    insert into public.pins (session_id, code_hash, code_hint, batch_id, created_by)
    values (v_session, v_hash, right(v_code, 4), v_batch, auth.uid());

    code := v_code;
    return next;
  end loop;
end;
$$;

-- ─── Applicant: check a PIN without consuming it ────────────────────────────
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
     and used_at is null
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

-- ─── Applicant: submit the application ──────────────────────────────────────
create or replace function public.submit_application(p_code text, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pin      public.pins;
  v_session  public.sessions;
  v_app_no   text;
  v_exam_no  text;
  v_app_id   uuid := gen_random_uuid();
  v_email    text;
  v_rating   text;
begin
  if auth.uid() is null then
    raise exception 'Please sign in before submitting.' using errcode = '28000';
  end if;

  select s.* into v_session
    from public.portal_state ps
    join public.sessions s on s.id = ps.current_session_id
   where ps.id = 1;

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
     and used_at is null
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
    id, session_id, profile_id, application_no, exam_no, pin_id, status,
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
    v_app_id, v_session.id, auth.uid(), v_app_no, v_exam_no, v_pin.id, 'SUBMITTED',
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
     set used_at = now(), assigned_to = auth.uid()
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
    'exam_no', v_exam_no
  );
end;
$$;

-- ─── Staff: move an application through review ──────────────────────────────
create or replace function public.admin_set_application_status(p_id uuid, p_status public.app_status)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  update public.applications
     set status = p_status,
         admitted_at = case when p_status = 'ADMITTED' then now() else admitted_at end
   where id = p_id;

  insert into public.notifications (profile_id, title, body, link)
  select a.profile_id,
         'Application update',
         'Your application ' || a.application_no || ' is now ' || p_status || '.',
         '/progress'
    from public.applications a
   where a.id = p_id;
end;
$$;

-- ─── Privileges ─────────────────────────────────────────────────────────────
revoke all on function public.require_staff(text[]) from public, anon, authenticated;
revoke all on function public.admin_save_session(jsonb) from public, anon, authenticated;
revoke all on function public.admin_set_current_session(uuid) from public, anon, authenticated;
revoke all on function public.admin_set_admissions_open(boolean) from public, anon, authenticated;
revoke all on function public.admin_create_pin_batch(integer) from public, anon, authenticated;
revoke all on function public.admin_set_application_status(uuid, public.app_status) from public, anon, authenticated;
revoke all on function public.submit_application(text, jsonb) from public, anon, authenticated;
revoke all on function public.check_pin(text) from public, anon, authenticated;

grant execute on function public.admin_save_session(jsonb) to authenticated;
grant execute on function public.admin_set_current_session(uuid) to authenticated;
grant execute on function public.admin_set_admissions_open(boolean) to authenticated;
grant execute on function public.admin_create_pin_batch(integer) to authenticated;
grant execute on function public.admin_set_application_status(uuid, public.app_status) to authenticated;
grant execute on function public.submit_application(text, jsonb) to authenticated;
grant execute on function public.check_pin(text) to authenticated;
