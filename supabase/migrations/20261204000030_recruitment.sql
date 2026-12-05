-- 0030 — Recruitment: vacancies, invited candidates and recruitment CBT
-- HR creates a vacancy, invites candidates by email, and attaches a CBT paper.
-- Candidates sign in with the invited email; their job application is linked
-- automatically, and they see only recruitment tests on the candidate dashboard.

-- ─── Vacancies ──────────────────────────────────────────────────────────────
create table if not exists public.job_openings (
  id              uuid primary key default gen_random_uuid(),
  school_id       uuid not null references public.schools (id) on delete cascade,
  title           text not null,
  department      text,
  employment_type text not null default 'Teaching',
  description     text,
  requirements    text,
  closes_at       date,
  status          text not null default 'Draft' check (status in ('Draft', 'Open', 'Closed')),
  created_by      uuid references public.profiles (id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create index if not exists job_openings_school_idx on public.job_openings (school_id, status);

-- ─── Candidates invited to a vacancy ────────────────────────────────────────
create table if not exists public.job_applications (
  id             uuid primary key default gen_random_uuid(),
  job_opening_id uuid not null references public.job_openings (id) on delete cascade,
  profile_id     uuid references public.profiles (id) on delete set null,
  full_name      text not null,
  email          text not null,
  phone          text,
  cv_path        text,
  status         text not null default 'INVITED'
    check (status in ('INVITED', 'TESTED', 'SHORTLISTED', 'INTERVIEW', 'OFFERED', 'HIRED', 'REJECTED')),
  notes          text,
  created_by     uuid references public.profiles (id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create unique index if not exists job_applications_email_idx
  on public.job_applications (job_opening_id, lower(email));
create index if not exists job_applications_profile_idx on public.job_applications (profile_id);

alter table public.job_openings enable row level security;
alter table public.job_applications enable row level security;

drop policy if exists job_openings_read on public.job_openings;
create policy job_openings_read on public.job_openings
  for select to authenticated
  using (public.has_role('SUPER_ADMIN') or school_id = public.my_school_id());

drop policy if exists job_applications_read on public.job_applications;
create policy job_applications_read on public.job_applications
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.has_role('SUPER_ADMIN')
    or (
      public.has_role('ADMIN', 'REGISTRAR')
      and exists (
        select 1 from public.job_openings j
         where j.id = public.job_applications.job_opening_id
           and j.school_id = public.my_school_id()
      )
    )
  );

revoke all on public.job_openings, public.job_applications from anon, authenticated;
grant select on public.job_openings, public.job_applications to authenticated;

-- ─── Link invited candidates when they first sign in ────────────────────────
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role public.user_role;
begin
  select r
    into v_role
    from unnest(enum_range(null::public.user_role)) r
   where r::text = (new.raw_app_meta_data ->> 'role');

  insert into public.profiles (id, full_name, phone, role)
  values (
    new.id,
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      split_part(coalesce(new.email, ''), '@', 1)
    ),
    nullif(new.raw_user_meta_data ->> 'phone', ''),
    coalesce(v_role, 'APPLICANT')
  )
  on conflict (id) do nothing;

  update public.job_applications
     set profile_id = new.id, updated_at = now()
   where profile_id is null
     and lower(email) = lower(coalesce(new.email, ''));

  return new;
end;
$$;

-- ─── Exams can be admission papers or recruitment papers ────────────────────
alter table public.exams
  add column if not exists purpose text not null default 'ADMISSION',
  add column if not exists job_opening_id uuid references public.job_openings (id) on delete cascade;

alter table public.exams drop constraint if exists exams_purpose_check;
alter table public.exams add constraint exams_purpose_check
  check (purpose in ('ADMISSION', 'RECRUITMENT'));

alter table public.exams drop constraint if exists exams_purpose_target_check;
alter table public.exams add constraint exams_purpose_target_check
  check (
    (purpose = 'ADMISSION' and job_opening_id is null)
    or (purpose = 'RECRUITMENT' and job_opening_id is not null)
  );

create index if not exists exams_job_idx on public.exams (job_opening_id);

-- ─── Attempts can belong to an admission or a job application ───────────────
alter table public.exam_attempts alter column application_id drop not null;
alter table public.exam_attempts
  add column if not exists job_application_id uuid references public.job_applications (id) on delete cascade;

alter table public.exam_attempts drop constraint if exists exam_attempts_one_candidate;
alter table public.exam_attempts add constraint exam_attempts_one_candidate
  check (
    (application_id is not null and job_application_id is null)
    or (application_id is null and job_application_id is not null)
  );

create unique index if not exists exam_attempts_job_idx
  on public.exam_attempts (exam_id, job_application_id)
  where job_application_id is not null;

-- ─── Visibility for recruitment exams and their attempts ────────────────────
drop policy if exists exams_read on public.exams;
create policy exams_read on public.exams
  for select to authenticated
  using (
    public.has_role('SUPER_ADMIN')
    or exists (
      select 1 from public.sessions s
       where s.id = public.exams.session_id
         and s.school_id = public.my_school_id()
    )
    or exists (
      select 1 from public.job_openings j
       where j.id = public.exams.job_opening_id
         and j.school_id = public.my_school_id()
    )
  );

drop policy if exists exam_attempts_read on public.exam_attempts;
create policy exam_attempts_read on public.exam_attempts
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.has_role('SUPER_ADMIN')
    or (
      public.has_role('ADMIN', 'REGISTRAR', 'EXAM_OFFICER')
      and exists (
        select 1 from public.exams e
        left join public.sessions s on s.id = e.session_id
        left join public.job_openings j on j.id = e.job_opening_id
         where e.id = public.exam_attempts.exam_id
           and (s.school_id = public.my_school_id() or j.school_id = public.my_school_id())
      )
    )
  );

-- ─── HR: vacancies ──────────────────────────────────────────────────────────
create or replace function public.admin_save_job(p jsonb)
returns public.job_openings
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.job_openings;
  v_school uuid := coalesce(nullif(p ->> 'school_id', '')::uuid, public.my_school_id());
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if v_school is null then
    raise exception 'This account is not linked to a school.';
  end if;
  if not public.has_role('SUPER_ADMIN') and v_school <> public.my_school_id() then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  if nullif(p ->> 'id', '') is not null then
    update public.job_openings set
      title = coalesce(nullif(p ->> 'title', ''), title),
      department = coalesce(p ->> 'department', department),
      employment_type = coalesce(nullif(p ->> 'employment_type', ''), employment_type),
      description = coalesce(p ->> 'description', description),
      requirements = coalesce(p ->> 'requirements', requirements),
      closes_at = case
        when p ? 'closes_at' then nullif(p ->> 'closes_at', '')::date
        else closes_at
      end,
      status = coalesce(nullif(p ->> 'status', ''), status),
      updated_at = now()
    where id = (p ->> 'id')::uuid
      and school_id = v_school
    returning * into v;
  else
    insert into public.job_openings (
      school_id, title, department, employment_type, description, requirements,
      closes_at, status, created_by
    )
    values (
      v_school,
      nullif(p ->> 'title', ''),
      nullif(p ->> 'department', ''),
      coalesce(nullif(p ->> 'employment_type', ''), 'Teaching'),
      nullif(p ->> 'description', ''),
      nullif(p ->> 'requirements', ''),
      nullif(p ->> 'closes_at', '')::date,
      coalesce(nullif(p ->> 'status', ''), 'Draft'),
      auth.uid()
    )
    returning * into v;
  end if;

  if v.id is null then
    raise exception 'Vacancy not found.';
  end if;

  return v;
end;
$$;

create or replace function public.admin_delete_job(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  delete from public.job_openings
   where id = p_id
     and (public.has_role('SUPER_ADMIN') or school_id = public.my_school_id());
end;
$$;

-- ─── HR: invite a candidate (links an existing account by email) ────────────
create or replace function public.admin_invite_job_candidate(p jsonb)
returns public.job_applications
language plpgsql
security definer
set search_path = public
as $$
declare
  v_job public.job_openings;
  v_app public.job_applications;
  v_profile uuid;
  v_email text := lower(btrim(coalesce(p ->> 'email', '')));
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if v_email = '' then
    raise exception 'An email address is required.';
  end if;
  if nullif(p ->> 'full_name', '') is null then
    raise exception 'The candidate name is required.';
  end if;

  select * into v_job from public.job_openings where id = (p ->> 'job_opening_id')::uuid;
  if v_job.id is null then
    raise exception 'Vacancy not found.';
  end if;
  if not public.has_role('SUPER_ADMIN') and v_job.school_id <> public.my_school_id() then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  select u.id into v_profile
    from auth.users u
   where lower(u.email) = v_email
   limit 1;

  insert into public.job_applications (
    job_opening_id, profile_id, full_name, email, phone, created_by
  )
  values (
    v_job.id, v_profile, btrim(p ->> 'full_name'), v_email,
    nullif(btrim(coalesce(p ->> 'phone', '')), ''), auth.uid()
  )
  on conflict (job_opening_id, lower(email)) do update
    set full_name = excluded.full_name,
        phone = coalesce(excluded.phone, public.job_applications.phone),
        profile_id = coalesce(public.job_applications.profile_id, excluded.profile_id),
        updated_at = now()
  returning * into v_app;

  return v_app;
end;
$$;

create or replace function public.admin_update_job_application(p_id uuid, p_status text)
returns public.job_applications
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.job_applications;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  update public.job_applications ja set
    status = p_status,
    updated_at = now()
  where ja.id = p_id
    and exists (
      select 1 from public.job_openings j
       where j.id = ja.job_opening_id
         and (public.has_role('SUPER_ADMIN') or j.school_id = public.my_school_id())
    )
  returning * into v;

  if v.id is null then
    raise exception 'Candidate not found.';
  end if;

  return v;
end;
$$;

-- ─── HR: save an exam attached to a vacancy ─────────────────────────────────
create or replace function public.admin_save_exam(p jsonb)
returns public.exams
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.exams;
  v_job public.job_openings;
  v_state public.school_state;
  v_session uuid;
  v_job_id uuid;
  v_purpose text := coalesce(nullif(p ->> 'purpose', ''), 'ADMISSION');
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER');

  if v_purpose = 'RECRUITMENT' then
    v_job_id := nullif(p ->> 'job_opening_id', '')::uuid;
    if v_job_id is null then
      raise exception 'Choose the vacancy this test is for.';
    end if;

    select * into v_job from public.job_openings where id = v_job_id;
    if v_job.id is null then
      raise exception 'Vacancy not found.';
    end if;
    if not public.has_role('SUPER_ADMIN') and v_job.school_id <> public.my_school_id() then
      raise exception 'not authorised' using errcode = '42501';
    end if;
  else
    if public.my_school_id() is not null then
      select * into v_state from public.school_state where school_id = public.my_school_id();
      v_session := v_state.current_session_id;
    end if;
    v_session := coalesce(nullif(p ->> 'session_id', '')::uuid, v_session);

    if v_session is null then
      raise exception 'No session is configured.';
    end if;
  end if;

  if nullif(p ->> 'id', '') is not null then
    update public.exams set
      title = coalesce(nullif(p ->> 'title', ''), title),
      subject = coalesce(nullif(p ->> 'subject', ''), subject),
      purpose = v_purpose,
      job_opening_id = case when v_purpose = 'RECRUITMENT' then v_job_id else null end,
      class_level = case
        when v_purpose = 'RECRUITMENT' then null
        when p ? 'class_level' then nullif(p ->> 'class_level', '')
        else class_level
      end,
      duration = coalesce((p ->> 'duration')::integer, duration),
      total_marks = coalesce((p ->> 'total_marks')::numeric, total_marks),
      pass_mark = coalesce((p ->> 'pass_mark')::numeric, pass_mark),
      questions = coalesce((p -> 'questions')::jsonb, questions),
      status = coalesce(p ->> 'status', status),
      session_id = case when v_purpose = 'RECRUITMENT' then null else coalesce(v_session, session_id) end,
      updated_at = now()
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.exams (
      title, subject, purpose, job_opening_id, class_level, duration,
      total_marks, pass_mark, questions, status, session_id, created_by
    )
    values (
      nullif(p ->> 'title', ''),
      nullif(p ->> 'subject', ''),
      v_purpose,
      case when v_purpose = 'RECRUITMENT' then v_job_id else null end,
      case when v_purpose = 'RECRUITMENT' then null else nullif(p ->> 'class_level', '') end,
      coalesce((p ->> 'duration')::integer, 45),
      coalesce((p ->> 'total_marks')::numeric, 100),
      coalesce((p ->> 'pass_mark')::numeric, 50),
      coalesce((p -> 'questions')::jsonb, '[]'::jsonb),
      coalesce(p ->> 'status', 'Draft'),
      case when v_purpose = 'RECRUITMENT' then null else v_session end,
      auth.uid()
    )
    returning * into v;
  end if;

  return v;
end;
$$;

-- ─── Candidate: start an admission or recruitment paper ─────────────────────
create or replace function public.start_exam(p_exam uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_exam      public.exams;
  v_app       public.applications;
  v_job_app   public.job_applications;
  v_attempt   public.exam_attempts;
  v_questions jsonb;
  v_qorder    jsonb;
  v_oorder    jsonb;
begin
  if auth.uid() is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;

  select * into v_exam from public.exams where id = p_exam;
  if v_exam.id is null or v_exam.status <> 'Published' then
    raise exception 'This examination is not available.';
  end if;

  if v_exam.purpose = 'RECRUITMENT' then
    select * into v_job_app
      from public.job_applications
     where job_opening_id = v_exam.job_opening_id
       and (
         profile_id = auth.uid()
         or (profile_id is null and lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')))
       )
     order by created_at desc
     limit 1;

    if v_job_app.id is null then
      raise exception 'You have not been invited to this test.';
    end if;
    if v_job_app.status = 'REJECTED' then
      raise exception 'This invitation is no longer active.';
    end if;

    if v_job_app.profile_id is null then
      update public.job_applications
         set profile_id = auth.uid(), updated_at = now()
       where id = v_job_app.id;
    end if;

    select * into v_attempt
      from public.exam_attempts
     where exam_id = p_exam and job_application_id = v_job_app.id;
  else
    select * into v_app
      from public.applications
     where profile_id = auth.uid()
       and session_id = v_exam.session_id
     order by created_at desc
     limit 1;

    if v_app.id is null then
      raise exception 'No application found for this examination.';
    end if;

    if v_exam.class_level is not null
       and trim(v_exam.class_level) <> ''
       and lower(trim(v_app.proposed_class)) <> lower(trim(v_exam.class_level)) then
      raise exception 'This examination is for % applicants only.', v_exam.class_level;
    end if;

    select * into v_attempt
      from public.exam_attempts
     where exam_id = p_exam and application_id = v_app.id;
  end if;

  -- Every new attempt gets its own order, so candidates in the same sitting
  -- see the questions (and the options within each question) in a different
  -- sequence. The order is stored so resuming keeps it stable.
  if v_attempt.id is null or v_attempt.question_order is null or v_attempt.option_order is null then
    select jsonb_agg(q ->> 'id' order by random())
      into v_qorder
      from jsonb_array_elements(v_exam.questions) q;

    select jsonb_object_agg(
             q ->> 'id',
             (
               select jsonb_agg(i order by random())
                 from generate_series(0, greatest(jsonb_array_length(q -> 'options') - 1, 0)) i
             )
           )
      into v_oorder
      from jsonb_array_elements(v_exam.questions) q;

    if v_attempt.id is null then
      if v_exam.purpose = 'RECRUITMENT' then
        insert into public.exam_attempts (
          exam_id, job_application_id, profile_id, question_order, option_order
        )
        values (p_exam, v_job_app.id, auth.uid(), v_qorder, v_oorder)
        returning * into v_attempt;
      else
        insert into public.exam_attempts (
          exam_id, application_id, profile_id, question_order, option_order
        )
        values (p_exam, v_app.id, auth.uid(), v_qorder, v_oorder)
        returning * into v_attempt;
      end if;
    else
      update public.exam_attempts set
        question_order = v_qorder,
        option_order = v_oorder
      where id = v_attempt.id
      returning * into v_attempt;
    end if;
  end if;

  select coalesce(jsonb_agg(
           jsonb_build_object(
             'id', q ->> 'id',
             'text', q ->> 'text',
             'options', (
               select jsonb_agg((q -> 'options') -> (oi::int) order by ord2)
                 from jsonb_array_elements_text(
                        v_attempt.option_order -> (q ->> 'id')
                      ) with ordinality as o(oi, ord2)
             )
           ) order by ord
         ), '[]'::jsonb)
    into v_questions
    from jsonb_array_elements_text(v_attempt.question_order) with ordinality as t(qid, ord)
    join jsonb_array_elements(v_exam.questions) q on (q ->> 'id') = t.qid;

  return jsonb_build_object(
    'attempt_id', v_attempt.id,
    'status', v_attempt.status,
    'started_at', v_attempt.started_at,
    'answers', v_attempt.answers,
    'duration', v_exam.duration,
    'title', v_exam.title,
    'subject', v_exam.subject,
    'purpose', v_exam.purpose,
    'class_level', v_exam.class_level,
    'total_marks', v_exam.total_marks,
    'questions', v_questions
  );
end;
$$;

-- ─── Candidate: available papers (admission or recruitment) ─────────────────
create or replace function public.my_exams()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_app public.applications;
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
begin
  if auth.uid() is null then
    return '[]'::jsonb;
  end if;

  if exists (
    select 1 from public.job_applications ja
     where ja.profile_id = auth.uid()
        or (ja.profile_id is null and lower(ja.email) = v_email)
  ) then
    return coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id,
        'title', e.title,
        'subject', e.subject,
        'purpose', e.purpose,
        'class_level', e.class_level,
        'job_title', j.title,
        'duration', e.duration,
        'questions', jsonb_array_length(e.questions),
        'attempt', (
          select jsonb_build_object(
            'id', a.id, 'status', a.status, 'score', a.score, 'total', a.total
          )
          from public.exam_attempts a
          where a.exam_id = e.id and a.job_application_id = ja.id
          limit 1
        )
      ) order by e.created_at)
      from public.job_applications ja
      join public.job_openings j on j.id = ja.job_opening_id
      join public.exams e on e.job_opening_id = j.id
      where (ja.profile_id = auth.uid()
             or (ja.profile_id is null and lower(ja.email) = v_email))
        and e.purpose = 'RECRUITMENT'
        and e.status = 'Published'
    ), '[]'::jsonb);
  end if;

  select * into v_app
    from public.applications
   where profile_id = auth.uid()
   order by created_at desc
   limit 1;

  if v_app.id is null then
    return '[]'::jsonb;
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', e.id,
      'title', e.title,
      'subject', e.subject,
      'purpose', e.purpose,
      'class_level', e.class_level,
      'duration', e.duration,
      'questions', jsonb_array_length(e.questions),
      'attempt', (
        select jsonb_build_object(
          'id', a.id, 'status', a.status, 'score', a.score, 'total', a.total
        )
        from public.exam_attempts a
        where a.exam_id = e.id and a.application_id = v_app.id
        limit 1
      )
    ) order by e.created_at)
    from public.exams e
    where e.session_id = v_app.session_id
      and e.purpose = 'ADMISSION'
      and e.status = 'Published'
      and (
        e.class_level is null
        or trim(e.class_level) = ''
        or lower(trim(e.class_level)) = lower(trim(v_app.proposed_class))
      )
  ), '[]'::jsonb);
end;
$$;

-- ─── Candidate: their recruitment applications ──────────────────────────────
create or replace function public.my_job_applications()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
begin
  if auth.uid() is null then
    return '[]'::jsonb;
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', ja.id,
      'job_title', j.title,
      'department', j.department,
      'employment_type', j.employment_type,
      'status', ja.status,
      'created_at', ja.created_at,
      'tests', (
        select count(*) from public.exams e
         where e.job_opening_id = j.id
           and e.purpose = 'RECRUITMENT'
           and e.status = 'Published'
      ),
      'attempt', (
        select jsonb_build_object(
          'status', a.status, 'score', a.score, 'total', a.total, 'submitted_at', a.submitted_at
        )
        from public.exam_attempts a
        join public.exams e on e.id = a.exam_id
        where a.job_application_id = ja.id
        order by a.started_at desc
        limit 1
      )
    ) order by ja.created_at desc)
    from public.job_applications ja
    join public.job_openings j on j.id = ja.job_opening_id
    where ja.profile_id = auth.uid()
       or (ja.profile_id is null and lower(ja.email) = v_email)
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.admin_save_job(jsonb) from public, anon, authenticated;
revoke all on function public.admin_delete_job(uuid) from public, anon, authenticated;
revoke all on function public.admin_invite_job_candidate(jsonb) from public, anon, authenticated;
revoke all on function public.admin_update_job_application(uuid, text) from public, anon, authenticated;
revoke all on function public.my_job_applications() from public, anon, authenticated;

grant execute on function public.admin_save_job(jsonb) to authenticated;
grant execute on function public.admin_delete_job(uuid) to authenticated;
grant execute on function public.admin_invite_job_candidate(jsonb) to authenticated;
grant execute on function public.admin_update_job_application(uuid, text) to authenticated;
grant execute on function public.my_job_applications() to authenticated;
