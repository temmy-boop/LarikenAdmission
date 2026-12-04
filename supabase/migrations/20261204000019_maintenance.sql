-- 0019 — maintenance mode (owner-controlled, bypassed by the owner account)

alter table public.platform_settings
  add column if not exists maintenance_mode boolean not null default false,
  add column if not exists maintenance_message text;

create or replace function public.public_maintenance_mode()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'on', coalesce((select maintenance_mode from public.platform_settings where id = 1), false),
    'message', coalesce((select maintenance_message from public.platform_settings where id = 1), '')
  );
$$;

create or replace function public.super_set_maintenance(p_on boolean, p_message text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('SUPER_ADMIN');

  insert into public.platform_settings (id, maintenance_mode, maintenance_message)
  values (1, coalesce(p_on, false), nullif(btrim(p_message), ''))
  on conflict (id) do update
    set maintenance_mode = coalesce(p_on, public.platform_settings.maintenance_mode),
        maintenance_message = nullif(btrim(p_message), ''),
        updated_at = now(),
        updated_by = auth.uid();
end;
$$;

-- Admissions cannot run while the portal is in maintenance.
create or replace function public.session_is_open(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
      select 1
        from public.sessions s
       where s.id = p_session
         and s.status = 'OPEN'
         and public.school_can_operate(s.school_id)
    )
    and coalesce(
      (select ps.admissions_open from public.portal_state ps where ps.id = 1),
      false
    )
    and not coalesce(
      (select pm.maintenance_mode from public.platform_settings pm where pm.id = 1),
      false
    );
$$;

revoke all on function public.public_maintenance_mode() from public, anon, authenticated;
revoke all on function public.super_set_maintenance(boolean, text) from public, anon, authenticated;
grant execute on function public.public_maintenance_mode() to anon, authenticated;
grant execute on function public.super_set_maintenance(boolean, text) to authenticated;
