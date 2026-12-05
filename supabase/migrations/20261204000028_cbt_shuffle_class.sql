-- 0028 — CBT: class targeting and per-candidate question/option shuffling

alter table public.exams
  add column if not exists class_level text;

alter table public.exam_attempts
  add column if not exists question_order jsonb,
  add column if not exists option_order jsonb;

-- ─── Admin: create/update an exam with questions and target class ───────────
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
      class_level = case
        when p ? 'class_level' then nullif(p ->> 'class_level', '')
        else class_level
      end,
      duration = coalesce((p ->> 'duration')::integer, duration),
      total_marks = coalesce((p ->> 'total_marks')::numeric, total_marks),
      pass_mark = coalesce((p ->> 'pass_mark')::numeric, pass_mark),
      questions = coalesce((p -> 'questions')::jsonb, questions),
      status = coalesce(p ->> 'status', status),
      updated_at = now()
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.exams (
      title, subject, class_level, duration, total_marks, pass_mark,
      questions, status, session_id, created_by
    )
    values (
      nullif(p ->> 'title', ''),
      nullif(p ->> 'subject', ''),
      nullif(p ->> 'class_level', ''),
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

-- ─── Candidate: start (shuffled, without answers) ───────────────────────────
create or replace function public.start_exam(p_exam uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_exam      public.exams;
  v_app       public.applications;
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
      insert into public.exam_attempts (
        exam_id, application_id, profile_id, question_order, option_order
      )
      values (p_exam, v_app.id, auth.uid(), v_qorder, v_oorder)
      returning * into v_attempt;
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
    'class_level', v_exam.class_level,
    'total_marks', v_exam.total_marks,
    'questions', v_questions
  );
end;
$$;

-- ─── Candidate: submit and auto-grade (maps shuffled options back) ──────────
create or replace function public.submit_exam(p_attempt uuid, p_answers jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_attempt  public.exam_attempts;
  v_exam     public.exams;
  v_q        jsonb;
  v_given    text;
  v_position integer;
  v_original integer;
  v_correct  integer := 0;
  v_count    integer := 0;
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
    if v_given <> '' then
      v_position := v_given::int;
      v_original := v_position;
      if v_attempt.option_order is not null then
        v_original := coalesce(
          (v_attempt.option_order -> (v_q ->> 'id') ->> v_position)::int,
          v_position
        );
      end if;
      if v_original = coalesce((v_q ->> 'correctOption')::int, -1) then
        v_correct := v_correct + 1;
      end if;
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

-- ─── Candidate: exams available for their class ─────────────────────────────
create or replace function public.my_exams()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_app public.applications;
begin
  if auth.uid() is null then
    return '[]'::jsonb;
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
      and e.status = 'Published'
      and (
        e.class_level is null
        or trim(e.class_level) = ''
        or lower(trim(e.class_level)) = lower(trim(v_app.proposed_class))
      )
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.admin_save_exam(jsonb) from public, anon, authenticated;
revoke all on function public.start_exam(uuid) from public, anon, authenticated;
revoke all on function public.submit_exam(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.my_exams() from public, anon, authenticated;

grant execute on function public.admin_save_exam(jsonb) to authenticated;
grant execute on function public.start_exam(uuid) to authenticated;
grant execute on function public.submit_exam(uuid, jsonb) to authenticated;
grant execute on function public.my_exams() to authenticated;
