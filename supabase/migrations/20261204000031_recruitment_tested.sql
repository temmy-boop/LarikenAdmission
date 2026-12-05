-- 0031 — Recruitment: mark a candidate as Tested when they submit their paper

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
