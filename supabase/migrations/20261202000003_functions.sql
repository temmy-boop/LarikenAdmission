-- 0003 — helper functions, triggers, numbering
-- Security-definer helpers are the only way the client learns its role.

-- ─── Role resolution ────────────────────────────────────────────────────────
-- Authoritative role lives in auth.users.raw_app_meta_data (service-role only).
-- profiles.role is a mirror used for joins; it is not client-writable.
create or replace function public.app_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    nullif(auth.jwt() -> 'app_metadata' ->> 'role', ''),
    (select p.role::text from public.profiles p where p.id = auth.uid()),
    'ANON'
  );
$$;

create or replace function public.has_role(variadic roles text[])
returns boolean
language sql
stable
as $$
  select public.app_role() = any (roles);
$$;

-- ─── Session lock ───────────────────────────────────────────────────────────
create or replace function public.session_is_open(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
      select 1 from public.sessions s
      where s.id = p_session and s.status = 'OPEN'
    )
    and coalesce(
      (select ps.admissions_open from public.portal_state ps where ps.id = 1),
      false
    );
$$;

-- ─── Transactional numbering (service role only) ────────────────────────────
create or replace function public.next_admission_no(p_session uuid, p_kind text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_seq    integer;
  v_year   text;
  v_prefix text;
begin
  if p_kind not in ('application', 'exam') then
    raise exception 'invalid sequence kind: %', p_kind;
  end if;

  insert into public.admission_sequences (session_id, kind, next_value)
  values (p_session, p_kind, 2)
  on conflict (session_id, kind) do update
    set next_value = public.admission_sequences.next_value + 1
  returning next_value - 1 into v_seq;

  select to_char(now(), 'YYYY'), form_prefix
    into v_year, v_prefix
    from public.sessions
   where id = p_session;

  if v_prefix is null then
    raise exception 'unknown session: %', p_session;
  end if;

  if p_kind = 'exam' then
    return format('EX/%s/%s', v_year, lpad(v_seq::text, 5, '0'));
  end if;

  return format('%s/%s/%s', upper(v_prefix), v_year, lpad(v_seq::text, 4, '0'));
end;
$$;

-- ─── updated_at ─────────────────────────────────────────────────────────────
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ─── New auth user → profile ────────────────────────────────────────────────
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role public.user_role;
begin
  select r
    into v_role
    from unnest(enum_range(null::public.user_role)) r
   where r::text = (new.raw_app_meta_data ->> 'role');

  insert into public.profiles (id, full_name, phone, role)
  values (
    new.id,
    coalesce(
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      split_part(coalesce(new.email, ''), '@', 1)
    ),
    nullif(new.raw_user_meta_data ->> 'phone', ''),
    coalesce(v_role, 'APPLICANT')
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

-- ─── Keep profiles.role in step with the trusted claim ──────────────────────
create or replace function public.sync_profile_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role public.user_role;
begin
  select r
    into v_role
    from unnest(enum_range(null::public.user_role)) r
   where r::text = (new.raw_app_meta_data ->> 'role');

  if v_role is not null then
    update public.profiles set role = v_role where id = new.id;
  end if;

  return new;
end;
$$;

-- ─── Append-only audit ──────────────────────────────────────────────────────
create or replace function public.audit_row()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor  uuid := auth.uid();
  v_role   text := public.app_role();
  v_id     text;
  v_before jsonb;
  v_after  jsonb;
begin
  if tg_op = 'DELETE' then
    v_id := old.id::text;
    v_before := to_jsonb(old);
    v_after := null;
  elsif tg_op = 'UPDATE' then
    v_id := new.id::text;
    v_before := to_jsonb(old);
    v_after := to_jsonb(new);
  else
    v_id := new.id::text;
    v_before := null;
    v_after := to_jsonb(new);
  end if;

  insert into public.audit_logs (actor_id, actor_role, action, entity, entity_id, before_data, after_data)
  values (v_actor, v_role, lower(tg_op), tg_table_name, v_id, v_before, v_after);

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

-- ─── Attach triggers ────────────────────────────────────────────────────────
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

drop trigger if exists on_auth_user_role_changed on auth.users;
create trigger on_auth_user_role_changed
  after update of raw_app_meta_data on auth.users
  for each row execute function public.sync_profile_role();

do $$
declare
  t text;
begin
  foreach t in array array['profiles', 'sessions', 'portal_state', 'applications', 'students', 'cutoffs', 'settings']
  loop
    execute format('drop trigger if exists touch_%1$s on public.%1$s', t);
    execute format(
      'create trigger touch_%1$s before update on public.%1$s for each row execute function public.touch_updated_at()',
      t
    );
  end loop;
end $$;

do $$
declare
  t text;
begin
  foreach t in array array['applications', 'students', 'payments', 'sessions', 'pins', 'letters']
  loop
    execute format('drop trigger if exists audit_%1$s on public.%1$s', t);
    execute format(
      'create trigger audit_%1$s after insert or update or delete on public.%1$s for each row execute function public.audit_row()',
      t
    );
  end loop;
end $$;

-- ─── Execution privileges ───────────────────────────────────────────────────
-- Helpers used inside RLS must be callable by the roles that evaluate policies.
revoke all on function public.next_admission_no(uuid, text) from public, anon, authenticated;
grant execute on function public.app_role() to anon, authenticated;
grant execute on function public.has_role(text[]) to anon, authenticated;
grant execute on function public.session_is_open(uuid) to anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.sync_profile_role() from public, anon, authenticated;
revoke all on function public.audit_row() from public, anon, authenticated;
