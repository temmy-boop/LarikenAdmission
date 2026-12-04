-- 0017 — multi-school SaaS: schools, plans, subscriptions, per-school keys

-- ─── Plans ──────────────────────────────────────────────────────────────────
create table if not exists public.subscription_plans (
  id            uuid primary key default gen_random_uuid(),
  name          text not null unique,
  price         numeric(12, 2) not null check (price >= 0),
  duration_days integer not null default 365 check (duration_days > 0),
  features      jsonb not null default '[]'::jsonb,
  is_active     boolean not null default true,
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now()
);

-- ─── Schools ────────────────────────────────────────────────────────────────
create table if not exists public.schools (
  id                      uuid primary key default gen_random_uuid(),
  name                    text not null unique,
  email                   text,
  phone                   text,
  address                 text,
  status                  text not null default 'ACTIVE' check (status in ('ACTIVE', 'SUSPENDED')),
  plan_id                 uuid references public.subscription_plans (id),
  subscription_expires_at timestamptz,
  paystack_public_key     text,
  paystack_secret_key     text,
  created_at              timestamptz not null default now()
);

-- ─── Subscriptions (payments from a school to the software owner) ───────────
create table if not exists public.school_subscriptions (
  id         uuid primary key default gen_random_uuid(),
  school_id  uuid not null references public.schools (id) on delete cascade,
  plan_id    uuid references public.subscription_plans (id),
  amount     numeric(12, 2) not null,
  reference  text not null unique,
  status     text not null default 'PAID',
  starts_at  timestamptz not null default now(),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

-- ─── Tie accounts and admission data to a school ────────────────────────────
alter table public.profiles add column if not exists school_id uuid references public.schools (id);
alter table public.sessions add column if not exists school_id uuid references public.schools (id);
alter table public.applications add column if not exists school_id uuid references public.schools (id);

-- School #1 is the existing institution; backfill everything already created.
insert into public.schools (name, email, phone, address, plan_id, subscription_expires_at)
select s.school_name, s.email, s.phone, s.address, null, now() + interval '365 days'
  from public.settings s
 where s.id = 1
   and not exists (select 1 from public.schools);

update public.profiles p
   set school_id = (select id from public.schools order by created_at limit 1)
 where p.school_id is null
   and p.role in ('ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE');

update public.sessions
   set school_id = (select id from public.schools order by created_at limit 1)
 where school_id is null;

update public.applications a
   set school_id = s.school_id
  from public.sessions s
 where s.id = a.session_id and a.school_id is null;

-- ─── RLS ────────────────────────────────────────────────────────────────────
alter table public.schools enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.school_subscriptions enable row level security;

create or replace function public.my_school_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select school_id from public.profiles where id = auth.uid();
$$;

grant execute on function public.my_school_id() to authenticated;

drop policy if exists schools_read on public.schools;
create policy schools_read on public.schools
  for select to authenticated
  using (public.has_role('SUPER_ADMIN') or id = public.my_school_id());

drop policy if exists plans_read on public.subscription_plans;
create policy plans_read on public.subscription_plans
  for select to authenticated
  using (is_active or public.has_role('SUPER_ADMIN'));

drop policy if exists subscriptions_read on public.school_subscriptions;
create policy subscriptions_read on public.school_subscriptions
  for select to authenticated
  using (public.has_role('SUPER_ADMIN') or school_id = public.my_school_id());

revoke all on public.schools, public.subscription_plans, public.school_subscriptions from anon, authenticated;
grant select on public.schools, public.subscription_plans, public.school_subscriptions to authenticated;

-- ─── Owner settings: subscription collection keys ───────────────────────────
create or replace function public.owner_paystack_public_key()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(paystack_public_key, '') from public.platform_settings where id = 1;
$$;

grant execute on function public.owner_paystack_public_key() to authenticated;

-- ─── Super Admin RPCs ───────────────────────────────────────────────────────
create or replace function public.super_save_plan(p jsonb)
returns public.subscription_plans
language plpgsql
security definer
set search_path = public
as $$
declare v public.subscription_plans;
begin
  perform public.require_staff('SUPER_ADMIN');

  if nullif(p ->> 'id', '') is not null then
    update public.subscription_plans set
      name = coalesce(nullif(p ->> 'name', ''), name),
      price = coalesce((p ->> 'price')::numeric, price),
      duration_days = coalesce((p ->> 'duration_days')::integer, duration_days),
      features = coalesce((p -> 'features')::jsonb, features),
      is_active = coalesce((p ->> 'is_active')::boolean, is_active)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.subscription_plans (name, price, duration_days, features)
    values (
      nullif(p ->> 'name', ''),
      coalesce((p ->> 'price')::numeric, 0),
      coalesce((p ->> 'duration_days')::integer, 365),
      coalesce((p -> 'features')::jsonb, '[]'::jsonb)
    )
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.super_save_school(p jsonb)
returns public.schools
language plpgsql
security definer
set search_path = public
as $$
declare v public.schools;
begin
  perform public.require_staff('SUPER_ADMIN');

  if nullif(p ->> 'id', '') is not null then
    update public.schools set
      name = coalesce(nullif(p ->> 'name', ''), name),
      email = coalesce(p ->> 'email', email),
      phone = coalesce(p ->> 'phone', phone),
      address = coalesce(p ->> 'address', address),
      status = coalesce((p ->> 'status'), status),
      plan_id = coalesce((p ->> 'plan_id')::uuid, plan_id),
      subscription_expires_at = coalesce((p ->> 'subscription_expires_at')::timestamptz, subscription_expires_at)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.schools (name, email, phone, address, plan_id)
    values (
      nullif(p ->> 'name', ''),
      nullif(p ->> 'email', ''),
      nullif(p ->> 'phone', ''),
      nullif(p ->> 'address', ''),
      nullif(p ->> 'plan_id', '')::uuid
    )
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.super_set_school_keys(p_school uuid, p_public text, p_secret text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('SUPER_ADMIN');
  update public.schools set
    paystack_public_key = coalesce(nullif(btrim(p_public), ''), paystack_public_key),
    paystack_secret_key = coalesce(nullif(btrim(p_secret), ''), paystack_secret_key)
  where id = p_school;
end;
$$;

create or replace function public.super_schools_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.require_staff('SUPER_ADMIN');
  return jsonb_build_object(
    'schools', (select count(*) from public.schools),
    'active', (select count(*) from public.schools where status = 'ACTIVE'),
    'expired', (select count(*) from public.schools where subscription_expires_at < now()),
    'revenue', (select coalesce(sum(amount), 0) from public.school_subscriptions),
    'applications', (select count(*) from public.applications)
  );
end;
$$;

-- ─── School admin: subscription view ────────────────────────────────────────
create or replace function public.my_subscription()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_school public.schools;
  v_plan   public.subscription_plans;
begin
  select * into v_school from public.schools where id = public.my_school_id();
  if v_school.id is null then
    return null;
  end if;
  if v_school.plan_id is not null then
    select * into v_plan from public.subscription_plans where id = v_school.plan_id;
  end if;

  return jsonb_build_object(
    'school_id', v_school.id,
    'school_name', v_school.name,
    'status', v_school.status,
    'expires_at', v_school.subscription_expires_at,
    'plan', case when v_plan.id is null then null else jsonb_build_object(
      'id', v_plan.id, 'name', v_plan.name, 'price', v_plan.price,
      'duration_days', v_plan.duration_days, 'features', v_plan.features
    ) end,
    'plans', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'price', p.price,
        'duration_days', p.duration_days, 'features', p.features
      ) order by p.sort_order, p.price)
      from public.subscription_plans p
      where p.is_active
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.super_save_plan(jsonb) from public, anon, authenticated;
revoke all on function public.super_save_school(jsonb) from public, anon, authenticated;
revoke all on function public.super_set_school_keys(uuid, text, text) from public, anon, authenticated;
revoke all on function public.super_schools_overview() from public, anon, authenticated;
revoke all on function public.my_subscription() from public, anon, authenticated;

grant execute on function public.super_save_plan(jsonb) to authenticated;
grant execute on function public.super_save_school(jsonb) to authenticated;
grant execute on function public.super_set_school_keys(uuid, text, text) to authenticated;
grant execute on function public.super_schools_overview() to authenticated;
grant execute on function public.my_subscription() to authenticated;

-- ─── Seed plans + assign school #1 ──────────────────────────────────────────
insert into public.subscription_plans (name, price, duration_days, features, sort_order)
values
  ('Starter', 50000, 365, '["Up to 300 applications", "Email notifications", "Standard support"]'::jsonb, 1),
  ('Standard', 90000, 365, '["Unlimited applications", "Email + WhatsApp", "Priority support", "Reports"]'::jsonb, 2),
  ('Premium', 150000, 365, '["Everything in Standard", "Multiple sessions", "Dedicated support", "Custom branding"]'::jsonb, 3)
on conflict (name) do nothing;

update public.schools
   set plan_id = (select id from public.subscription_plans order by sort_order limit 1),
       subscription_expires_at = coalesce(subscription_expires_at, now() + interval '365 days')
 where plan_id is null;
