-- 0023 — school-aware application submission
-- p_school_slug picks the school; falls back to the first active school.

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
    select id into v_school from public.schools where lower(slug) = lower(btrim(p_school_slug)) limit 1;
  else
    select id into v_school from public.schools where status = 'ACTIVE' order by created_at limit 1;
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
    'exam_no', v_exam_no,
    'school_id', v_school
  );
end;
$$;

revoke all on function public.submit_application(text, jsonb, text) from public, anon, authenticated;
grant execute on function public.submit_application(text, jsonb, text) to authenticated;
