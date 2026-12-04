-- 0016 — platform settings (owner-only) and Paystack key management

create table if not exists public.platform_settings (
  id                  smallint primary key default 1 check (id = 1),
  paystack_public_key text,
  paystack_secret_key text,
  updated_at          timestamptz not null default now(),
  updated_by          uuid references public.profiles (id)
);

alter table public.platform_settings enable row level security;
-- No policies: the table is unreachable from the browser. Edge Functions read it
-- with the service-role key.
revoke all on public.platform_settings from anon, authenticated;

-- Owner writes the keys. Empty values keep the existing key.
create or replace function public.super_save_paystack(p_public text, p_secret text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.has_role('SUPER_ADMIN') then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  insert into public.platform_settings (id, paystack_public_key, paystack_secret_key, updated_by)
  values (
    1,
    nullif(btrim(p_public), ''),
    nullif(btrim(p_secret), ''),
    auth.uid()
  )
  on conflict (id) do update
    set paystack_public_key = coalesce(nullif(btrim(p_public), ''), public.platform_settings.paystack_public_key),
        paystack_secret_key = coalesce(nullif(btrim(p_secret), ''), public.platform_settings.paystack_secret_key),
        updated_at = now(),
        updated_by = auth.uid();
end;
$$;

-- Public key is safe to expose; the secret never is.
create or replace function public.paystack_public_key()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(paystack_public_key, '') from public.platform_settings where id = 1;
$$;

create or replace function public.super_paystack_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v record;
begin
  if not public.has_role('SUPER_ADMIN') then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  select * into v from public.platform_settings where id = 1;

  return jsonb_build_object(
    'public_key', coalesce(v.paystack_public_key, ''),
    'has_secret', coalesce(v.paystack_secret_key, '') <> '',
    'updated_at', v.updated_at
  );
end;
$$;

create or replace function public.super_summary()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_apps bigint;
  v_admitted bigint;
  v_students bigint;
  v_pins bigint;
  v_revenue numeric;
begin
  if not public.has_role('SUPER_ADMIN') then
    raise exception 'not authorised' using errcode = '42501';
  end if;

  select count(*) into v_apps from public.applications;
  select count(*) into v_admitted from public.applications where status = 'ADMITTED';
  select count(*) into v_students from public.students;
  select count(*) into v_pins from public.pin_orders where status = 'PAID';
  select coalesce(sum(amount), 0) into v_revenue from public.pin_orders where status = 'PAID';

  return jsonb_build_object(
    'applications', v_apps,
    'admitted', v_admitted,
    'students', v_students,
    'pins_sold', v_pins,
    'revenue', v_revenue
  );
end;
$$;

revoke all on function public.super_save_paystack(text, text) from public, anon, authenticated;
revoke all on function public.super_paystack_status() from public, anon, authenticated;
revoke all on function public.super_summary() from public, anon, authenticated;
revoke all on function public.paystack_public_key() from public, anon, authenticated;

grant execute on function public.super_save_paystack(text, text) to authenticated;
grant execute on function public.super_paystack_status() to authenticated;
grant execute on function public.super_summary() to authenticated;
grant execute on function public.paystack_public_key() to anon, authenticated;
