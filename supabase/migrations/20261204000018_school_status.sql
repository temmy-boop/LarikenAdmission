-- 0018 — a school can only operate while ACTIVE and within its subscription

create or replace function public.school_can_operate(p_school uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select sc.status = 'ACTIVE'
       and (sc.subscription_expires_at is null or sc.subscription_expires_at > now())
      from public.schools sc
     where sc.id = p_school
  ), true);
$$;

grant execute on function public.school_can_operate(uuid) to authenticated, anon;

-- Admission submissions / PIN checks now require an operating school.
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
    );
$$;

grant execute on function public.session_is_open(uuid) to authenticated, anon;

-- Owner toggles a school without touching its data.
create or replace function public.super_set_school_status(p_school uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('SUPER_ADMIN');

  if p_status not in ('ACTIVE', 'SUSPENDED') then
    raise exception 'invalid status';
  end if;

  update public.schools set status = p_status where id = p_school;

  insert into public.notifications (profile_id, title, body, link)
  select p.id,
         case when p_status = 'ACTIVE' then 'Subscription activated' else 'Subscription suspended' end,
         case
           when p_status = 'ACTIVE' then 'Your school portal is active again.'
           else 'Your school portal has been suspended. Contact the software owner to renew.'
         end,
         '/admin/subscription'
    from public.profiles p
   where p.school_id = p_school;
end;
$$;

revoke all on function public.super_set_school_status(uuid, text) from public, anon, authenticated;
grant execute on function public.super_set_school_status(uuid, text) to authenticated;
