-- 0012 — Phase 3: score entry, Excel import, cut-off and outcomes

-- ─── Enter/edit one candidate's scores ──────────────────────────────────────
create or replace function public.admin_save_scores(p_application uuid, p_scores jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app     public.applications;
  v_item    jsonb;
  v_subject public.exam_subjects;
  v_score   numeric;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  select * into v_app from public.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Application not found.';
  end if;

  for v_item in select * from jsonb_array_elements(p_scores) loop
    select * into v_subject
      from public.exam_subjects
     where id = (v_item ->> 'subject_id')::uuid
       and session_id = v_app.session_id;

    if v_subject.id is null then
      raise exception 'Unknown subject for this session.';
    end if;

    v_score := (v_item ->> 'score')::numeric;
    if v_score is null or v_score < 0 or v_score > v_subject.max_score then
      raise exception 'Score for % must be between 0 and %.', v_subject.name, v_subject.max_score;
    end if;

    insert into public.exam_scores (application_id, subject_id, score, entered_by, updated_at)
    values (p_application, v_subject.id, v_score, auth.uid(), now())
    on conflict (application_id, subject_id) do update
      set score = excluded.score, entered_by = excluded.entered_by, updated_at = now();
  end loop;
end;
$$;

-- ─── Bulk import (Excel rows already parsed by the browser) ─────────────────
-- p_rows: [{ "application_no": "LAR/2026/0001", "subject": "Mathematics", "score": 72 }]
create or replace function public.admin_import_scores(p_session uuid, p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row     jsonb;
  v_app     public.applications;
  v_subject public.exam_subjects;
  v_score   numeric;
  v_ok      integer := 0;
  v_errors  jsonb := '[]'::jsonb;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  for v_row in select * from jsonb_array_elements(p_rows) loop
    begin
      select * into v_app
        from public.applications
       where session_id = p_session
         and application_no = btrim(v_row ->> 'application_no');

      if v_app.id is null then
        raise exception 'Application % not found', v_row ->> 'application_no';
      end if;

      select * into v_subject
        from public.exam_subjects
       where session_id = p_session
         and lower(name) = lower(btrim(v_row ->> 'subject'));

      if v_subject.id is null then
        raise exception 'Unknown subject %', v_row ->> 'subject';
      end if;

      v_score := (v_row ->> 'score')::numeric;
      if v_score < 0 or v_score > v_subject.max_score then
        raise exception 'Score % out of range for %', v_score, v_subject.name;
      end if;

      insert into public.exam_scores (application_id, subject_id, score, entered_by, updated_at)
      values (v_app.id, v_subject.id, v_score, auth.uid(), now())
      on conflict (application_id, subject_id) do update
        set score = excluded.score, entered_by = excluded.entered_by, updated_at = now();

      v_ok := v_ok + 1;
    exception when others then
      v_errors := v_errors || jsonb_build_object(
        'row', v_row,
        'error', sqlerrm
      );
    end;
  end loop;

  return jsonb_build_object('imported', v_ok, 'errors', v_errors);
end;
$$;

-- ─── Cut-off ────────────────────────────────────────────────────────────────
create or replace function public.admin_save_cutoff(p_session uuid, p_total numeric, p_subject_min jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  insert into public.cutoffs (session_id, total_min, subject_min, published_by, updated_at)
  values (p_session, coalesce(p_total, 0), coalesce(p_subject_min, '{}'::jsonb), auth.uid(), now())
  on conflict (session_id) do update
    set total_min = excluded.total_min,
        subject_min = excluded.subject_min,
        published_by = excluded.published_by,
        updated_at = now();

  update public.sessions set cutoff_total = coalesce(p_total, 0) where id = p_session;
end;
$$;

-- ─── Apply cut-off to every candidate with scores ───────────────────────────
create or replace function public.admin_compute_outcomes(p_session uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app        public.applications;
  v_total      numeric;
  v_cutoff     numeric;
  v_subject    jsonb;
  v_ok         boolean;
  v_success    integer := 0;
  v_failed     integer := 0;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  select coalesce(c.total_min, s.cutoff_total, 0), coalesce(c.subject_min, '{}'::jsonb)
    into v_cutoff, v_subject
    from public.sessions s
    left join public.cutoffs c on c.session_id = s.id
   where s.id = p_session;

  for v_app in
    select * from public.applications
     where session_id = p_session
       and status not in ('REJECTED', 'NOT_ADMITTED')
  loop
    select coalesce(sum(score), 0) into v_total
      from public.exam_scores
     where application_id = v_app.id;

    -- every configured subject minimum must be met
    select coalesce(bool_and(
             coalesce((
               select es.score
                 from public.exam_scores es
                 join public.exam_subjects su on su.id = es.subject_id
                where es.application_id = v_app.id
                  and lower(su.name) = lower(kv.key)
                limit 1
             ), 0) >= (kv.value)::numeric
           ), true)
      into v_ok
      from jsonb_each_text(v_subject) kv;

    if v_total >= v_cutoff and v_ok then
      v_success := v_success + 1;
      update public.applications
         set total_score = v_total, cutoff_applied = v_cutoff, outcome = 'SUCCESSFUL'
       where id = v_app.id;
    else
      v_failed := v_failed + 1;
      update public.applications
         set total_score = v_total, cutoff_applied = v_cutoff, outcome = 'NOT_SUCCESSFUL'
       where id = v_app.id;
    end if;
  end loop;

  return jsonb_build_object('successful', v_success, 'not_successful', v_failed, 'cutoff', v_cutoff);
end;
$$;

revoke all on function public.admin_save_scores(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.admin_import_scores(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.admin_save_cutoff(uuid, numeric, jsonb) from public, anon, authenticated;
revoke all on function public.admin_compute_outcomes(uuid) from public, anon, authenticated;

grant execute on function public.admin_save_scores(uuid, jsonb) to authenticated;
grant execute on function public.admin_import_scores(uuid, jsonb) to authenticated;
grant execute on function public.admin_save_cutoff(uuid, numeric, jsonb) to authenticated;
grant execute on function public.admin_compute_outcomes(uuid) to authenticated;
