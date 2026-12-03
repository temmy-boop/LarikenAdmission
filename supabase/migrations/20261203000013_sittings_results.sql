-- 0013 — exam sittings, attendance, result publishing, public result lookup

-- ─── Sittings ───────────────────────────────────────────────────────────────
create or replace function public.admin_save_sitting(p jsonb)
returns public.exam_sittings
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.exam_sittings;
  v_session uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  v_session := coalesce(
    nullif(p ->> 'session_id', '')::uuid,
    (select current_session_id from public.portal_state where id = 1)
  );

  if nullif(p ->> 'id', '') is not null then
    update public.exam_sittings set
      name     = coalesce(nullif(p ->> 'name', ''), name),
      centre   = coalesce(p ->> 'centre', centre),
      starts_at = coalesce((p ->> 'starts_at')::timestamptz, starts_at),
      ends_at   = coalesce((p ->> 'ends_at')::timestamptz, ends_at)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.exam_sittings (session_id, name, centre, starts_at, ends_at)
    values (
      v_session,
      nullif(p ->> 'name', ''),
      nullif(p ->> 'centre', ''),
      (p ->> 'starts_at')::timestamptz,
      (p ->> 'ends_at')::timestamptz
    )
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.admin_delete_sitting(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER');
  delete from public.exam_sittings where id = p_id;
end;
$$;

-- ─── Attendance ─────────────────────────────────────────────────────────────
-- p_rows: [{ "application_id": "...", "present": true }]
create or replace function public.admin_set_attendance(p_sitting uuid, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row   jsonb;
  v_count integer := 0;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  if not exists (select 1 from public.exam_sittings where id = p_sitting) then
    raise exception 'Sitting not found.';
  end if;

  for v_row in select * from jsonb_array_elements(p_rows) loop
    insert into public.exam_attendance (sitting_id, application_id, present, marked_by, marked_at)
    values (p_sitting, (v_row ->> 'application_id')::uuid, coalesce((v_row ->> 'present')::boolean, false), auth.uid(), now())
    on conflict (sitting_id, application_id) do update
      set present = excluded.present, marked_by = excluded.marked_by, marked_at = now();
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

-- ─── Publish / unpublish ────────────────────────────────────────────────────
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

  select count(*) into v_count
    from public.applications
   where session_id = p_session and outcome <> 'PENDING';

  return v_count;
end;
$$;

-- ─── Public lookup (exam number + date of birth) ────────────────────────────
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
    join public.sessions s on s.id = a.session_id
   where upper(btrim(a.exam_no)) = upper(btrim(p_exam_no))
     and a.date_of_birth = p_dob
     and s.results_published = true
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

revoke all on function public.admin_save_sitting(jsonb) from public, anon, authenticated;
revoke all on function public.admin_delete_sitting(uuid) from public, anon, authenticated;
revoke all on function public.admin_set_attendance(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.admin_publish_results(uuid, boolean) from public, anon, authenticated;
revoke all on function public.public_result(text, date) from public, anon, authenticated;

grant execute on function public.admin_save_sitting(jsonb) to authenticated;
grant execute on function public.admin_delete_sitting(uuid) to authenticated;
grant execute on function public.admin_set_attendance(uuid, jsonb) to authenticated;
grant execute on function public.admin_publish_results(uuid, boolean) to authenticated;
grant execute on function public.public_result(text, date) to anon, authenticated;
