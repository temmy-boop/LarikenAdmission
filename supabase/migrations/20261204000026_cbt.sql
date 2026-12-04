-- 0026 — CBT engine: exams, attempts, auto-grading

create table if not exists public.exams (
  id          uuid primary key default gen_random_uuid(),
  session_id  uuid references public.sessions (id),
  title       text not null,
  subject     text,
  duration    integer not null default 45,
  total_marks numeric(6, 2) not null default 100,
  pass_mark   numeric(6, 2),
  questions   jsonb not null default '[]'::jsonb,
  status      text not null default 'Draft' check (status in ('Draft', 'Published', 'Closed')),
  created_by  uuid references public.profiles (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table public.exams enable row level security;
revoke all on public.exams from anon, authenticated;

create table if not exists public.exam_attempts (
  id             uuid primary key default gen_random_uuid(),
  exam_id        uuid not null references public.exams (id) on delete cascade,
  application_id uuid not null references public.applications (id) on delete cascade,
  profile_id     uuid not null references public.profiles (id) on delete cascade,
  started_at     timestamptz not null default now(),
  submitted_at   timestamptz,
  score          numeric(6, 2),
  total          numeric(6, 2),
  answers        jsonb not null default '{}'::jsonb,
  status         text not null default 'IN_PROGRESS' check (status in ('IN_PROGRESS', 'SUBMITTED')),
  unique (exam_id, application_id)
);

alter table public.exam_attempts enable row level security;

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
          join public.sessions s on s.id = e.session_id
         where e.id = public.exam_attempts.exam_id
           and s.school_id = public.my_school_id()
      )
    )
  );

revoke all on public.exam_attempts from anon, authenticated;
grant select on public.exam_attempts to authenticated;

-- ─── Admin: create/update an exam with questions ────────────────────────────
create or replace function public.admin_save_exam(p jsonb)
returns public.exams
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.exams;
  v_state public.school_state;
  v_session uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER');

  if public.my_school_id() is not null then
    select * into v_state from public.school_state where school_id = public.my_school_id();
    v_session := v_state.current_session_id;
  end if;
  v_session := coalesce(nullif(p ->> 'session_id', '')::uuid, v_session);

  if v_session is null then
    raise exception 'No session is configured.';
  end if;

  if nullif(p ->> 'id', '') is not null then
    update public.exams set
      title = coalesce(nullif(p ->> 'title', ''), title),
      subject = coalesce(nullif(p ->> 'subject', ''), subject),
      duration = coalesce((p ->> 'duration')::integer, duration),
      total_marks = coalesce((p ->> 'total_marks')::numeric, total_marks),
      pass_mark = coalesce((p ->> 'pass_mark')::numeric, pass_mark),
      questions = coalesce((p -> 'questions')::jsonb, questions),
      status = coalesce(p ->> 'status', status),
      updated_at = now()
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.exams (title, subject, duration, total_marks, pass_mark, questions, status, session_id, created_by)
    values (
      nullif(p ->> 'title', ''),
      nullif(p ->> 'subject', ''),
      coalesce((p ->> 'duration')::integer, 45),
      coalesce((p ->> 'total_marks')::numeric, 100),
      coalesce((p ->> 'pass_mark')::numeric, 50),
      coalesce((p -> 'questions')::jsonb, '[]'::jsonb),
      coalesce(p ->> 'status', 'Draft'),
      v_session,
      auth.uid()
    )
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.admin_delete_exam(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER');
  delete from public.exams where id = p_id;
end;
$$;

-- ─── Candidate: start (questions without answers) ───────────────────────────
create or replace function public.start_exam(p_exam uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_exam    public.exams;
  v_app     public.applications;
  v_attempt public.exam_attempts;
  v_questions jsonb;
begin
  if auth.uid() is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;

  select * into v_exam from public.exams where id = p_exam;
  if v_exam.id is null or v_exam.status <> 'Published' then
    raise exception 'This examination is not available.';
  end if;

  select * into v_app
    from public.applications
   where profile_id = auth.uid()
     and session_id = v_exam.session_id
   order by created_at desc
   limit 1;

  if v_app.id is null then
    raise exception 'No application found for this examination.';
  end if;

  select * into v_attempt
    from public.exam_attempts
   where exam_id = p_exam and application_id = v_app.id;

  if v_attempt.id is null then
    insert into public.exam_attempts (exam_id, application_id, profile_id)
    values (p_exam, v_app.id, auth.uid())
    returning * into v_attempt;
  end if;

  select coalesce(jsonb_agg(
           jsonb_build_object(
             'id', q ->> 'id',
             'text', q ->> 'text',
             'options', q -> 'options'
           ) order by ord
         ), '[]'::jsonb)
    into v_questions
    from jsonb_array_elements(v_exam.questions) with ordinality as t(q, ord);

  return jsonb_build_object(
    'attempt_id', v_attempt.id,
    'status', v_attempt.status,
    'started_at', v_attempt.started_at,
    'duration', v_exam.duration,
    'title', v_exam.title,
    'subject', v_exam.subject,
    'total_marks', v_exam.total_marks,
    'questions', v_questions
  );
end;
$$;

-- ─── Candidate: submit and auto-grade ───────────────────────────────────────
create or replace function public.submit_exam(p_attempt uuid, p_answers jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_attempt public.exam_attempts;
  v_exam    public.exams;
  v_q       jsonb;
  v_given   text;
  v_correct integer := 0;
  v_count   integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;

  select * into v_attempt from public.exam_attempts where id = p_attempt;
  if v_attempt.id is null or v_attempt.profile_id <> auth.uid() then
    raise exception 'Attempt not found.';
  end if;
  if v_attempt.status = 'SUBMITTED' then
    return jsonb_build_object('score', v_attempt.score, 'total', v_attempt.total);
  end if;

  select * into v_exam from public.exams where id = v_attempt.exam_id;

  for v_q in select * from jsonb_array_elements(v_exam.questions) loop
    v_count := v_count + 1;
    v_given := coalesce(p_answers ->> (v_q ->> 'id'), '');
    if v_given <> '' and v_given::int = coalesce((v_q ->> 'correctOption')::int, -1) then
      v_correct := v_correct + 1;
    end if;
  end loop;

  update public.exam_attempts set
    answers = coalesce(p_answers, '{}'::jsonb),
    score = v_correct,
    total = v_count,
    submitted_at = now(),
    status = 'SUBMITTED'
  where id = p_attempt;

  return jsonb_build_object('score', v_correct, 'total', v_count);
end;
$$;

revoke all on function public.admin_save_exam(jsonb) from public, anon, authenticated;
revoke all on function public.admin_delete_exam(uuid) from public, anon, authenticated;
revoke all on function public.start_exam(uuid) from public, anon, authenticated;
revoke all on function public.submit_exam(uuid, jsonb) from public, anon, authenticated;

grant execute on function public.admin_save_exam(jsonb) to authenticated;
grant execute on function public.admin_delete_exam(uuid) to authenticated;
grant execute on function public.start_exam(uuid) to authenticated;
grant execute on function public.submit_exam(uuid, jsonb) to authenticated;
