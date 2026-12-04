-- 0027 — exam visibility: staff list + candidate's available exams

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
  );

grant select on public.exams to authenticated;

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
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.my_exams() from public, anon, authenticated;
grant execute on function public.my_exams() to authenticated;
