-- 0024 — per-school money: PIN orders carry their school

alter table public.pin_orders add column if not exists school_id uuid references public.schools (id);

update public.pin_orders
   set school_id = (select s.school_id from public.sessions s where s.id = pin_orders.session_id)
 where school_id is null;

-- Payments are already linked to the application/student; scope reads by school.
drop policy if exists payments_read on public.payments;
create policy payments_read on public.payments
  for select to authenticated
  using (
    payer_profile_id = auth.uid()
    or public.has_role('SUPER_ADMIN')
    or (
      public.has_role('FINANCE', 'ADMIN', 'REGISTRAR')
      and exists (
        select 1 from public.applications a
         where a.id = public.payments.application_id
           and a.school_id = public.my_school_id()
      )
    )
  );
