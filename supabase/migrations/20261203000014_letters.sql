-- 0014 — provisional admission letters + public verification

create or replace function public.issue_letter(p_application uuid, p_kind text default 'PROVISIONAL')
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app    public.applications;
  v_letter public.letters;
  v_code   text;
  v_ref    text;
begin
  select * into v_app from public.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Application not found.';
  end if;

  if auth.uid() is distinct from v_app.profile_id
     and not public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR') then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  if v_app.status <> 'ADMITTED' then
    raise exception 'Only admitted candidates can receive an admission letter.';
  end if;

  select * into v_letter
    from public.letters
   where application_id = p_application and kind = p_kind
   limit 1;

  if v_letter.id is null then
    v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
    v_ref := 'LTR/' || to_char(now(), 'YYYY') || '/' ||
             lpad(((select count(*) from public.letters) + 1)::text, 4, '0');

    insert into public.letters (reference, application_id, kind, verification_code, issued_by)
    values (v_ref, p_application, p_kind, v_code, auth.uid())
    returning * into v_letter;
  end if;

  return jsonb_build_object(
    'reference', v_letter.reference,
    'verification_code', v_letter.verification_code,
    'issued_at', v_letter.issued_at,
    'kind', v_letter.kind
  );
end;
$$;

create or replace function public.verify_letter(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v public.letters;
  v_app public.applications;
begin
  select * into v
    from public.letters
   where upper(verification_code) = upper(btrim(p_code))
   limit 1;

  if v.id is null then
    return null;
  end if;

  select * into v_app from public.applications where id = v.application_id;

  return jsonb_build_object(
    'valid', true,
    'reference', v.reference,
    'kind', v.kind,
    'issued_at', v.issued_at,
    'candidate', btrim(concat_ws(' ', v_app.surname, v_app.first_name, v_app.middle_name)),
    'application_no', v_app.application_no,
    'class_admitted', v_app.class_admitted,
    'admission_no', (select admission_no from public.students where application_id = v.application_id)
  );
end;
$$;

revoke all on function public.issue_letter(uuid, text) from public, anon, authenticated;
revoke all on function public.verify_letter(text) from public, anon, authenticated;

grant execute on function public.issue_letter(uuid, text) to authenticated;
grant execute on function public.verify_letter(text) to anon, authenticated;
