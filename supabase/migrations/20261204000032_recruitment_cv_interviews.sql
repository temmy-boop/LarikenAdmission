-- 0032 — Recruitment: CVs, bulk shortlisting, interviews and custom invitations

-- ─── New fields ─────────────────────────────────────────────────────────────
alter table public.job_openings
  add column if not exists invitation_message text;

alter table public.job_applications
  add column if not exists interview_at timestamptz,
  add column if not exists interview_location text,
  add column if not exists interview_notes text;

-- ─── Replace vacancy save to accept the custom invitation message ───────────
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
      invitation_message = case
        when p ? 'invitation_message' then nullif(p ->> 'invitation_message', '')
        else invitation_message
      end,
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
      invitation_message, closes_at, status, created_by
    )
    values (
      v_school,
      nullif(p ->> 'title', ''),
      nullif(p ->> 'department', ''),
      coalesce(nullif(p ->> 'employment_type', ''), 'Teaching'),
      nullif(p ->> 'description', ''),
      nullif(p ->> 'requirements', ''),
      nullif(p ->> 'invitation_message', ''),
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

-- ─── CV path on a candidate (file lives in the job-cvs bucket) ──────────────
create or replace function public.admin_set_job_cv(p_id uuid, p_path text)
returns public.job_applications
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.job_applications;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if p_path is null or btrim(p_path) = '' then
    raise exception 'A CV path is required.';
  end if;

  if not public.has_role('SUPER_ADMIN') and p_path not like public.my_school_id()::text || '/%' then
    raise exception 'Invalid CV path.' using errcode = '42501';
  end if;

  update public.job_applications ja set
    cv_path = p_path,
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

-- ─── Bulk stage change ──────────────────────────────────────────────────────
create or replace function public.admin_bulk_update_job_applications(
  p_ids uuid[],
  p_status text
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer := 0;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if p_status not in ('INVITED', 'TESTED', 'SHORTLISTED', 'INTERVIEW', 'OFFERED', 'HIRED', 'REJECTED') then
    raise exception 'Invalid stage.';
  end if;

  update public.job_applications ja set
    status = p_status,
    updated_at = now()
  where ja.id = any (p_ids)
    and exists (
      select 1 from public.job_openings j
       where j.id = ja.job_opening_id
         and (public.has_role('SUPER_ADMIN') or j.school_id = public.my_school_id())
    );

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

-- ─── Interview scheduling + notes ───────────────────────────────────────────
create or replace function public.admin_schedule_job_interview(
  p_id uuid,
  p_at timestamptz,
  p_location text,
  p_notes text
)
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
    interview_at = p_at,
    interview_location = nullif(btrim(coalesce(p_location, '')), ''),
    interview_notes = nullif(btrim(coalesce(p_notes, '')), ''),
    status = case
      when ja.status in ('INVITED', 'TESTED', 'SHORTLISTED') then 'INTERVIEW'
      else ja.status
    end,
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

-- ─── Candidate view: include interview details ──────────────────────────────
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

-- ─── Private CV bucket ──────────────────────────────────────────────────────
insert into storage.buckets (id, name, public)
values ('job-cvs', 'job-cvs', false)
on conflict (id) do update set public = false;

drop policy if exists job_cvs_staff_read on storage.objects;
create policy job_cvs_staff_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'job-cvs'
    and public.has_role('ADMIN', 'REGISTRAR', 'SUPER_ADMIN')
    and (
      public.has_role('SUPER_ADMIN')
      or (storage.foldername(name))[1] = public.my_school_id()::text
    )
  );

drop policy if exists job_cvs_staff_insert on storage.objects;
create policy job_cvs_staff_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'job-cvs'
    and public.has_role('ADMIN', 'REGISTRAR', 'SUPER_ADMIN')
    and (
      public.has_role('SUPER_ADMIN')
      or (storage.foldername(name))[1] = public.my_school_id()::text
    )
  );

drop policy if exists job_cvs_staff_update on storage.objects;
create policy job_cvs_staff_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'job-cvs'
    and public.has_role('ADMIN', 'REGISTRAR', 'SUPER_ADMIN')
    and (
      public.has_role('SUPER_ADMIN')
      or (storage.foldername(name))[1] = public.my_school_id()::text
    )
  );

drop policy if exists job_cvs_staff_delete on storage.objects;
create policy job_cvs_staff_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'job-cvs'
    and public.has_role('ADMIN', 'SUPER_ADMIN')
    and (
      public.has_role('SUPER_ADMIN')
      or (storage.foldername(name))[1] = public.my_school_id()::text
    )
  );

revoke all on function public.admin_set_job_cv(uuid, text) from public, anon, authenticated;
revoke all on function public.admin_bulk_update_job_applications(uuid[], text) from public, anon, authenticated;
revoke all on function public.admin_schedule_job_interview(uuid, timestamptz, text, text) from public, anon, authenticated;

grant execute on function public.admin_set_job_cv(uuid, text) to authenticated;
grant execute on function public.admin_bulk_update_job_applications(uuid[], text) to authenticated;
grant execute on function public.admin_schedule_job_interview(uuid, timestamptz, text, text) to authenticated;
