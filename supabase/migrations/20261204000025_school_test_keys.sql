-- 0025 — per-school test/live Paystack keys with a mode switch

alter table public.schools
  add column if not exists paystack_test_public_key text,
  add column if not exists paystack_test_secret_key text,
  add column if not exists paystack_mode text not null default 'test'
    check (paystack_mode in ('test', 'live'));

create or replace function public.super_set_school_paystack(
  p_school uuid,
  p_mode text,
  p_live_public text,
  p_live_secret text,
  p_test_public text,
  p_test_secret text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('SUPER_ADMIN');

  update public.schools set
    paystack_mode = coalesce(nullif(btrim(p_mode), ''), paystack_mode),
    paystack_public_key = coalesce(nullif(btrim(p_live_public), ''), paystack_public_key),
    paystack_secret_key = coalesce(nullif(btrim(p_live_secret), ''), paystack_secret_key),
    paystack_test_public_key = coalesce(nullif(btrim(p_test_public), ''), paystack_test_public_key),
    paystack_test_secret_key = coalesce(nullif(btrim(p_test_secret), ''), paystack_test_secret_key)
  where id = p_school;
end;
$$;

create or replace function public.school_paystack_public_key(p_slug text default null)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v public.schools;
begin
  if nullif(btrim(p_slug), '') is not null then
    select * into v from public.schools where lower(slug) = lower(btrim(p_slug)) limit 1;
  end if;
  if v.id is null then
    select * into v from public.schools where status = 'ACTIVE' order by created_at limit 1;
  end if;
  if v.id is null then
    return coalesce((select paystack_public_key from public.platform_settings where id = 1), '');
  end if;

  if v.paystack_mode = 'live' then
    return coalesce(nullif(v.paystack_public_key, ''),
                    (select paystack_public_key from public.platform_settings where id = 1), '');
  end if;

  return coalesce(nullif(v.paystack_test_public_key, ''),
                  nullif(v.paystack_public_key, ''),
                  (select paystack_public_key from public.platform_settings where id = 1), '');
end;
$$;

revoke all on function public.super_set_school_paystack(uuid, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.school_paystack_public_key(text) from public, anon, authenticated;
grant execute on function public.super_set_school_paystack(uuid, text, text, text, text, text) to authenticated;
grant execute on function public.school_paystack_public_key(text) to anon, authenticated;
