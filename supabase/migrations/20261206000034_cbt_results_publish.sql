-- 0034 — CBT results: record auto-graded scores and let admins publish at will
--
-- Before this migration a candidate could finish every paper and still show a
-- blank result sheet, because submit_exam only wrote to exam_attempts. The
-- official result record lives in exam_scores, so we now write there too.
--
-- Nothing becomes public automatically: every application has its own
-- result_published flag, and the admin can publish one candidate or the whole
-- session whenever they are ready.

-- ─── Per-candidate publish flag ─────────────────────────────────────────────
alter table public.applications
  add column if not exists result_published boolean not null default false;

-- Keep candidates that were already public on an already-published session.
update public.applications a
   set result_published = true
  from public.sessions s
 where s.id = a.session_id
   and s.results_published = true
   and a.outcome <> 'PENDING';

-- ─── Candidate submits: grade, record the subject score, keep it private ────
create or replace function public.submit_exam(p_attempt uuid, p_answers jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_attempt   public.exam_attempts;
  v_exam      public.exams;
  v_q         jsonb;
  v_given     text;
  v_position  integer;
  v_original  integer;
  v_correct   integer := 0;
  v_count     integer := 0;
  v_subject   uuid;
  v_max       numeric;
  v_scaled    numeric;
  v_total     numeric;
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

  -- Admission papers feed the official result sheet. Recruitment papers do not.
  if v_attempt.job_application_id is null then
    select su.id, su.max_score
      into v_subject, v_max
      from public.exam_subjects su
     where su.session_id = v_exam.session_id
       and lower(btrim(su.name)) = lower(btrim(coalesce(v_exam.subject, '')))
     limit 1;

    if v_subject is not null then
      -- exam_scores is marked out of the subject max (usually 100), while the
      -- CBT paper may be out of 50. Convert to a percentage of the max.
      v_scaled := case
        when v_count > 0 and v_max > 0
          then round((v_correct::numeric / v_count::numeric) * v_max, 2)
        else 0
      end;

      insert into public.exam_scores (application_id, subject_id, score, entered_by, updated_at)
      values (v_attempt.application_id, v_subject, v_scaled, auth.uid(), now())
      on conflict (application_id, subject_id) do update
        set score = excluded.score,
            entered_by = excluded.entered_by,
            updated_at = now();

      select coalesce(sum(score), 0) into v_total
        from public.exam_scores
       where application_id = v_attempt.application_id;

      update public.applications
         set total_score = v_total
       where id = v_attempt.application_id;
    end if;
  end if;

  -- A recruitment candidate moves from Invited to Tested automatically.
  if v_attempt.job_application_id is not null then
    update public.job_applications
       set status = 'TESTED', updated_at = now()
     where id = v_attempt.job_application_id
       and status = 'INVITED';
  end if;

  return jsonb_build_object('score', v_correct, 'total', v_count);
end;
$$;

revoke all on function public.submit_exam(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.submit_exam(uuid, jsonb) to authenticated;

-- ─── Backfill papers already submitted before this migration ────────────────
insert into public.exam_scores (application_id, subject_id, score, entered_by, updated_at)
select a.application_id,
       su.id,
       round((a.score::numeric / nullif(a.total, 0)) * su.max_score, 2),
       null,
       now()
  from public.exam_attempts a
  join public.exams e on e.id = a.exam_id
  join public.exam_subjects su
    on su.session_id = e.session_id
   and lower(btrim(su.name)) = lower(btrim(coalesce(e.subject, '')))
 where a.status = 'SUBMITTED'
   and a.job_application_id is null
   and a.score is not null
   and a.total > 0
on conflict (application_id, subject_id) do nothing;

-- Refresh the totals from whatever is now on the result sheet.
update public.applications a
   set total_score = t.total
  from (
    select application_id, sum(score) as total
      from public.exam_scores
     group by application_id
  ) t
 where t.application_id = a.id;

-- ─── Public lookup honours the per-candidate publish flag ───────────────────
create or replace function public.public_result(p_exam_no text, p_dob date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_app    public.applications;
  v_scores jsonb;
begin
  select a.* into v_app
    from public.applications a
   where upper(btrim(a.exam_no)) = upper(btrim(p_exam_no))
     and a.date_of_birth = p_dob
     and a.result_published = true
   limit 1;

  if v_app.id is null then
    return null;
  end if;

  select coalesce(
           jsonb_agg(
             jsonb_build_object('subject', su.name, 'score', es.score, 'max', su.max_score)
             order by su.sort_order
           ),
           '[]'::jsonb
         )
    into v_scores
    from public.exam_scores es
    join public.exam_subjects su on su.id = es.subject_id
   where es.application_id = v_app.id;

  return jsonb_build_object(
    'name', btrim(concat_ws(' ', v_app.surname, v_app.first_name, v_app.middle_name)),
    'application_no', v_app.application_no,
    'exam_no', v_app.exam_no,
    'class', coalesce(v_app.class_admitted, v_app.proposed_class),
    'scores', v_scores,
    'total', v_app.total_score,
    'cutoff', v_app.cutoff_applied,
    'outcome', v_app.outcome
  );
end;
$$;

-- ─── Bulk publish / unpublish (used by the Examinations screen) ─────────────
create or replace function public.admin_publish_results(p_session uuid, p_publish boolean)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  update public.sessions set results_published = p_publish where id = p_session;

  update public.applications a
     set result_published = p_publish
   where a.session_id = p_session
     and exists (
       select 1 from public.exam_scores es where es.application_id = a.id
     );

  select count(*) into v_count
    from public.applications a
   where a.session_id = p_session
     and exists (
       select 1 from public.exam_scores es where es.application_id = a.id
     );

  return v_count;
end;
$$;

-- ─── Publish one candidate at a time ────────────────────────────────────────
create or replace function public.admin_publish_application(p_application uuid, p_publish boolean)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app public.applications;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  select * into v_app from public.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Application not found.';
  end if;

  update public.applications
     set result_published = p_publish
   where id = p_application;

  return p_publish;
end;
$$;

-- ─── Candidate: my own result, only once the school has published it ────────
create or replace function public.my_result()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_app    public.applications;
  v_scores jsonb;
begin
  if auth.uid() is null then
    return null;
  end if;

  select * into v_app
    from public.applications
   where profile_id = auth.uid()
   order by created_at desc
   limit 1;

  if v_app.id is null or not v_app.result_published then
    return null;
  end if;

  select coalesce(
           jsonb_agg(
             jsonb_build_object('subject', su.name, 'score', es.score, 'max', su.max_score)
             order by su.sort_order
           ),
           '[]'::jsonb
         )
    into v_scores
    from public.exam_scores es
    join public.exam_subjects su on su.id = es.subject_id
   where es.application_id = v_app.id;

  return jsonb_build_object(
    'application_no', v_app.application_no,
    'exam_no', v_app.exam_no,
    'class', coalesce(v_app.class_admitted, v_app.proposed_class),
    'scores', v_scores,
    'total', v_app.total_score,
    'cutoff', v_app.cutoff_applied,
    'outcome', v_app.outcome
  );
end;
$$;

revoke all on function public.public_result(text, date) from public, anon, authenticated;
revoke all on function public.admin_publish_results(uuid, boolean) from public, anon, authenticated;
revoke all on function public.admin_publish_application(uuid, boolean) from public, anon, authenticated;
revoke all on function public.my_result() from public, anon, authenticated;

grant execute on function public.public_result(text, date) to anon, authenticated;
grant execute on function public.admin_publish_results(uuid, boolean) to authenticated;
grant execute on function public.admin_publish_application(uuid, boolean) to authenticated;
grant execute on function public.my_result() to authenticated;
