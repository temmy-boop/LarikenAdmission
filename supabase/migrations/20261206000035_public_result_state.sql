-- 0035 — Public result lookup tells the candidate when a result exists but is
-- not published yet, instead of pretending the examination number is unknown.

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
   limit 1;

  -- No application matches both the examination number and the date of birth.
  if v_app.id is null then
    return null;
  end if;

  -- The candidate exists, but the school has not released the result yet.
  if not v_app.result_published then
    return jsonb_build_object(
      'state', 'UNPUBLISHED',
      'application_no', v_app.application_no,
      'exam_no', v_app.exam_no
    );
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
    'state', 'PUBLISHED',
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

revoke all on function public.public_result(text, date) from public, anon, authenticated;
grant execute on function public.public_result(text, date) to anon, authenticated;
