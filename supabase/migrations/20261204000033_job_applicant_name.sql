-- 0033 — Recruitment: expose the invited candidate's name to their dashboard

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
      'full_name', ja.full_name,
      'job_title', j.title,
      'department', j.department,
      'employment_type', j.employment_type,
      'status', ja.status,
      'created_at', ja.created_at,
      'interview_at', ja.interview_at,
      'interview_location', ja.interview_location,
      'interview_notes', ja.interview_notes,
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

revoke all on function public.my_job_applications() from public, anon, authenticated;
grant execute on function public.my_job_applications() to authenticated;
