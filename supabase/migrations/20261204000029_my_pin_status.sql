-- 0029 — candidate dashboard: detect an unused registration PIN

create or replace function public.my_pin_status()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'has_unused_pin', exists (
      select 1
        from public.pins p
       where p.assigned_to = auth.uid()
         and p.used_at is null
         and p.revoked_at is null
    )
  );
$$;

revoke all on function public.my_pin_status() from public, anon, authenticated;
grant execute on function public.my_pin_status() to authenticated;
