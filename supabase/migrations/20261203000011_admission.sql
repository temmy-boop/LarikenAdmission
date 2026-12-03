-- 0011 — admission: student record + role promotion
-- Admitting is the only way a STUDENT role is granted.

-- 1. Admission numbers share the per-session sequence.
create or replace function public.next_admission_no(p_session uuid, p_kind text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_seq    integer;
  v_year   text;
  v_prefix text;
begin
  if p_kind not in ('application', 'exam', 'admission') then
    raise exception 'invalid sequence kind: %', p_kind;
  end if;

  insert into public.admission_sequences (session_id, kind, next_value)
  values (p_session, p_kind, 2)
  on conflict (session_id, kind) do update
    set next_value = public.admission_sequences.next_value + 1
  returning next_value - 1 into v_seq;

  select to_char(now(), 'YYYY'), form_prefix
    into v_year, v_prefix
    from public.sessions
   where id = p_session;

  if v_prefix is null then
    raise exception 'unknown session: %', p_session;
  end if;

  if p_kind = 'exam' then
    return format('EX/%s/%s', v_year, lpad(v_seq::text, 5, '0'));
  end if;

  if p_kind = 'admission' then
    return format('%s/ADM/%s/%s', upper(v_prefix), v_year, lpad(v_seq::text, 4, '0'));
  end if;

  return format('%s/%s/%s', upper(v_prefix), v_year, lpad(v_seq::text, 4, '0'));
end;
$$;

revoke all on function public.next_admission_no(uuid, text) from public, anon, authenticated;

-- 2. Admit: create the student, mark the application, upgrade the account.
create or replace function public.admin_admit_application(p_id uuid, p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app     public.applications;
  v_no      text;
  v_class   text;
  v_student uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  select * into v_app from public.applications where id = p_id;
  if v_app.id is null then
    raise exception 'Application not found.';
  end if;

  if v_app.status = 'ADMITTED' then
    return jsonb_build_object(
      'already', true,
      'admission_no', (select admission_no from public.students where application_id = p_id)
    );
  end if;

  if v_app.status in ('REJECTED', 'NOT_ADMITTED') then
    raise exception 'This application was marked not successful.';
  end if;

  v_class := coalesce(nullif(p ->> 'class', ''), v_app.proposed_class, 'JSS 1');
  v_no := coalesce(
    nullif(p ->> 'admission_no', ''),
    public.next_admission_no(v_app.session_id, 'admission')
  );

  insert into public.students (profile_id, application_id, admission_no, class, status, admitted_on)
  values (v_app.profile_id, v_app.id, v_no, v_class, 'Active', current_date)
  on conflict (application_id) do update
    set admission_no = excluded.admission_no,
        class = excluded.class,
        status = 'Active'
  returning id into v_student;

  update public.applications
     set status = 'ADMITTED',
         admitted_at = now(),
         class_admitted = v_class
   where id = p_id;

  -- Role changes are server-owned: this is the only path to STUDENT.
  update auth.users
     set raw_app_meta_data =
           coalesce(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', 'STUDENT')
   where id = v_app.profile_id;

  insert into public.notifications (profile_id, title, body, link)
  values (
    v_app.profile_id,
    'You have been admitted',
    'Congratulations! Your admission number is ' || v_no || '.',
    '/dashboard'
  );

  return jsonb_build_object(
    'admission_no', v_no,
    'student_id', v_student,
    'class', v_class
  );
end;
$$;

revoke all on function public.admin_admit_application(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.admin_admit_application(uuid, jsonb) to authenticated;
