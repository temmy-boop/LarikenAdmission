--- Lariken Admission Portal combined schema (generated 2026-12-03 12:21) ---

-- ===== 20261202000001_enums.sql =====
-- 0001 — enums
-- Lariken Admission Portal. Safe to re-run.

do $$ begin
  create type public.user_role as enum (
    'SUPER_ADMIN', 'ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE',
    'PARENT', 'APPLICANT', 'STUDENT'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.session_status as enum ('DRAFT', 'OPEN', 'CLOSED', 'LOCKED');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.app_status as enum (
    'DRAFT', 'SUBMITTED', 'UNDER_REVIEW', 'APPROVED', 'REJECTED', 'ADMITTED', 'NOT_ADMITTED'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.pay_status as enum ('PENDING', 'PAID', 'FAILED', 'REFUNDED');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.pay_purpose as enum ('PIN', 'APPLICATION', 'ACCEPTANCE', 'TUITION', 'LEVY');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.outcome as enum ('PENDING', 'SUCCESSFUL', 'NOT_SUCCESSFUL', 'ABSENT', 'WITHHELD');
exception when duplicate_object then null; end $$;

-- ===== 20261202000002_tables.sql =====
-- 0002 — tables, keys, constraints, indexes
-- Single tenant. Every admission artefact is scoped to a session.

-- ─── Settings (one row) ──────────────────────────────────────────────────────
create table if not exists public.settings (
  id                      smallint primary key default 1 check (id = 1),
  school_name             text not null default 'Lariken College',
  short_name              text,
  address                 text,
  phone                   text,
  email                   text,
  website                 text,
  logo_url                text,
  primary_color           text not null default '#16376D',
  accent_color            text not null default '#D5A928',
  registrar_name          text,
  registrar_title         text default 'Registrar',
  registrar_signature_url text,
  updated_at              timestamptz not null default now()
);

-- ─── Profiles (1:1 with auth.users) ─────────────────────────────────────────
create table if not exists public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text,
  phone       text,
  role        public.user_role not null default 'APPLICANT',
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- ─── Sessions ───────────────────────────────────────────────────────────────
create table if not exists public.sessions (
  id                  uuid primary key default gen_random_uuid(),
  name                text not null unique,
  status              public.session_status not null default 'DRAFT',
  application_fee     numeric(12, 2) not null default 0 check (application_fee >= 0),
  pin_price           numeric(12, 2) not null default 0 check (pin_price >= 0),
  pin_required        boolean not null default true,
  form_prefix         text not null default 'LAR',
  opens_at            timestamptz,
  closes_at           timestamptz,
  exam_date           date,
  cutoff_total        numeric(6, 2),
  results_published   boolean not null default false,
  locked_at           timestamptz,
  locked_by           uuid references public.profiles (id),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);

create table if not exists public.portal_state (
  id                 smallint primary key default 1 check (id = 1),
  current_session_id uuid references public.sessions (id),
  admissions_open    boolean not null default false,
  updated_at         timestamptz not null default now()
);

create table if not exists public.admission_sequences (
  session_id  uuid not null references public.sessions (id) on delete cascade,
  kind        text not null check (kind in ('application', 'exam')),
  next_value  integer not null default 1 check (next_value > 0),
  primary key (session_id, kind)
);

-- ─── Admission PINs ─────────────────────────────────────────────────────────
create table if not exists public.pins (
  id          uuid primary key default gen_random_uuid(),
  session_id  uuid not null references public.sessions (id) on delete cascade,
  code_hash   text not null,
  code_hint   text,
  batch_id    uuid,
  assigned_to uuid references public.profiles (id) on delete set null,
  used_at     timestamptz,
  revoked_at  timestamptz,
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);
create index if not exists pins_session_used_idx on public.pins (session_id, used_at);
create index if not exists pins_code_hash_idx on public.pins (code_hash);

create table if not exists public.pin_orders (
  id          uuid primary key default gen_random_uuid(),
  session_id  uuid not null references public.sessions (id) on delete cascade,
  email       text not null,
  phone       text,
  reference   text not null unique,
  amount      numeric(12, 2) not null check (amount > 0),
  status      public.pay_status not null default 'PENDING',
  pin_id      uuid references public.pins (id),
  created_at  timestamptz not null default now(),
  paid_at     timestamptz,
  constraint pin_orders_paid_requires_pin check (status <> 'PAID' or pin_id is not null)
);
create index if not exists pin_orders_session_email_idx on public.pin_orders (session_id, lower(email));

-- ─── Applications ───────────────────────────────────────────────────────────
create table if not exists public.applications (
  id                    uuid primary key default gen_random_uuid(),
  session_id            uuid not null references public.sessions (id),
  profile_id            uuid not null references public.profiles (id) on delete cascade,
  application_no        text not null,
  exam_no               text,
  pin_id                uuid references public.pins (id),
  status                public.app_status not null default 'SUBMITTED',

  surname               text not null,
  first_name            text not null,
  middle_name           text,               -- "Other Name" on the form
  gender                text check (gender in ('Male', 'Female')),
  phone                 text not null,
  email                 text not null,
  date_of_birth         date,
  place_of_birth        text,
  nationality           text default 'Nigerian',
  religion              text,
  state_of_origin       text,
  lga                   text,
  address               text,
  sibling_in_college    text,               -- brother/sister presently in the college
  languages             jsonb not null default '[]'::jsonb,   -- [{language, fluent}]
  previous_schools      jsonb not null default '[]'::jsonb,   -- [{school, start, end}]
  principal_contact     text,               -- email/phone of last head teacher
  proposed_class        text not null default 'JSS 1',

  mother_title          text,
  mother_name           text,
  mother_phone          text,
  mother_email          text,
  mother_occupation     text,
  mother_employer       text,
  father_title          text,
  father_name           text,
  father_phone          text,
  father_email          text,
  father_occupation     text,
  father_employer       text,
  sponsor               text check (sponsor in ('Father', 'Mother', 'Both', 'Other')),
  sponsor_other         text,

  awards                text,
  favourite_subject     text,
  academic_rating       text check (academic_rating in ('Very Good', 'Good', 'Average', 'Barely Average')),
  suspension_details    text,

  declaration_name      text,
  declaration_signed_at timestamptz,
  signature_path        text,

  guardian_name         text,
  guardian_phone        text,
  guardian_email        text,
  guardian_relationship text,

  passport_path         text,
  exam_centre           text,

  total_score           numeric(6, 2),
  cutoff_applied        numeric(6, 2),
  outcome               public.outcome not null default 'PENDING',
  acceptance_paid       boolean not null default false,
  admitted_at           timestamptz,

  -- "FOR OFFICIAL USE ONLY" panel on the paper form
  date_received         date,
  fees_paid             numeric(12, 2),
  class_admitted        text,
  resumption_date       date,
  age_at_september      integer,

  submitted_at          timestamptz not null default now(),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),

  constraint applications_no_unique unique (session_id, application_no),
  constraint applications_exam_no_unique unique (session_id, exam_no)
);
create index if not exists applications_session_status_idx on public.applications (session_id, status);
create index if not exists applications_profile_idx on public.applications (profile_id);
create index if not exists applications_email_idx on public.applications (lower(email));

-- ─── Entrance examination ───────────────────────────────────────────────────
create table if not exists public.exam_subjects (
  id            uuid primary key default gen_random_uuid(),
  session_id    uuid not null references public.sessions (id) on delete cascade,
  name          text not null,
  code          text,
  max_score     numeric(5, 2) not null default 100 check (max_score > 0),
  is_compulsory boolean not null default true,
  sort_order    integer not null default 0,
  unique (session_id, name)
);

create table if not exists public.exam_sittings (
  id             uuid primary key default gen_random_uuid(),
  session_id     uuid not null references public.sessions (id) on delete cascade,
  name           text not null,
  centre         text,
  starts_at      timestamptz,
  ends_at        timestamptz,
  invigilator_id uuid references public.profiles (id) on delete set null
);

create table if not exists public.exam_attendance (
  sitting_id     uuid not null references public.exam_sittings (id) on delete cascade,
  application_id uuid not null references public.applications (id) on delete cascade,
  present        boolean not null default false,
  marked_by      uuid references public.profiles (id) on delete set null,
  marked_at      timestamptz default now(),
  primary key (sitting_id, application_id)
);

create table if not exists public.exam_scores (
  application_id uuid not null references public.applications (id) on delete cascade,
  subject_id     uuid not null references public.exam_subjects (id) on delete cascade,
  score          numeric(5, 2) not null check (score >= 0),
  entered_by     uuid references public.profiles (id) on delete set null,
  entered_at     timestamptz default now(),
  updated_at     timestamptz default now(),
  primary key (application_id, subject_id)
);

create table if not exists public.cutoffs (
  session_id   uuid primary key references public.sessions (id) on delete cascade,
  total_min    numeric(6, 2) not null check (total_min >= 0),
  subject_min  jsonb not null default '{}'::jsonb,
  published_at timestamptz,
  published_by uuid references public.profiles (id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- ─── People ─────────────────────────────────────────────────────────────────
create table if not exists public.parents (
  id         uuid primary key default gen_random_uuid(),
  profile_id uuid unique references public.profiles (id) on delete cascade,
  occupation text,
  created_at timestamptz not null default now()
);

create table if not exists public.students (
  id             uuid primary key default gen_random_uuid(),
  profile_id     uuid unique references public.profiles (id) on delete set null,
  application_id uuid unique references public.applications (id) on delete set null,
  admission_no   text unique,
  class          text not null default 'JSS 1',
  status         text not null default 'Active',
  admitted_on    date,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create table if not exists public.parent_children (
  parent_id  uuid not null references public.parents (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  primary key (parent_id, student_id)
);

-- ─── Money ──────────────────────────────────────────────────────────────────
create table if not exists public.fee_structures (
  id            uuid primary key default gen_random_uuid(),
  session_id    uuid not null references public.sessions (id) on delete cascade,
  category      text not null,
  amount        numeric(12, 2) not null check (amount >= 0),
  due_date      date,
  instalment_no integer not null default 1 check (instalment_no > 0),
  applies_to    text not null default 'ALL',
  is_optional   boolean not null default false,
  gate_action   text check (gate_action in ('EXAM', 'LETTER', 'RESULT')),
  is_active     boolean not null default true,
  created_at    timestamptz not null default now()
);

create table if not exists public.payments (
  id               uuid primary key default gen_random_uuid(),
  reference        text not null unique,
  provider         text not null default 'paystack',
  purpose          public.pay_purpose not null,
  session_id       uuid references public.sessions (id),
  application_id   uuid references public.applications (id),
  student_id       uuid references public.students (id),
  payer_profile_id uuid references public.profiles (id) on delete set null,
  amount_expected  numeric(12, 2) not null check (amount_expected >= 0),
  amount_received  numeric(12, 2),
  status           public.pay_status not null default 'PENDING',
  channel          text,
  gateway_payload  jsonb,
  paid_at          timestamptz,
  created_at       timestamptz not null default now(),
  constraint payments_paid_requires_amount check (status <> 'PAID' or amount_received is not null)
);
create index if not exists payments_payer_idx on public.payments (payer_profile_id);
create index if not exists payments_application_idx on public.payments (application_id);

create table if not exists public.receipts (
  id         uuid primary key default gen_random_uuid(),
  receipt_no text not null unique,
  payment_id uuid not null references public.payments (id),
  issued_to  uuid references public.profiles (id) on delete set null,
  issued_by  uuid references public.profiles (id) on delete set null,
  issued_at  timestamptz not null default now()
);

create table if not exists public.letters (
  id                uuid primary key default gen_random_uuid(),
  reference         text not null unique,
  application_id    uuid not null references public.applications (id) on delete cascade,
  kind              text not null check (kind in ('PROVISIONAL', 'FINAL', 'DUPLICATE')),
  verification_code text not null unique,
  issued_by         uuid references public.profiles (id) on delete set null,
  issued_at         timestamptz not null default now()
);

-- ─── Communication & audit ──────────────────────────────────────────────────
create table if not exists public.notifications (
  id         uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles (id) on delete cascade,
  title      text not null,
  body       text not null,
  link       text,
  read_at    timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists notifications_profile_idx on public.notifications (profile_id, read_at);

create table if not exists public.message_log (
  id          uuid primary key default gen_random_uuid(),
  channel     text not null check (channel in ('EMAIL', 'WHATSAPP', 'SMS')),
  recipient   text not null,
  template    text not null,
  payload     jsonb,
  status      text not null default 'QUEUED',
  provider_id text,
  error       text,
  created_at  timestamptz not null default now(),
  sent_at     timestamptz
);

create table if not exists public.audit_logs (
  id         bigint generated always as identity primary key,
  actor_id   uuid,
  actor_role text,
  action     text not null,
  entity     text not null,
  entity_id  text,
  before_data jsonb,
  after_data  jsonb,
  ip         inet,
  created_at timestamptz not null default now()
);
create index if not exists audit_logs_entity_idx on public.audit_logs (entity, created_at desc);

-- ===== 20261202000003_functions.sql =====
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

-- ===== 20261202000004_rls.sql =====
-- 0004 — row level security, grants
-- Deny by default. Staff writes go through RPC/Edge Functions, never the client.

-- ─── Ownership helpers (security definer avoids policy recursion) ────────────
create or replace function public.owns_application(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.applications a
    where a.id = p_id and a.profile_id = auth.uid()
  );
$$;

create or replace function public.parent_of(p_student uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.parent_children pc
      join public.parents p on p.id = pc.parent_id
     where pc.student_id = p_student
       and p.profile_id = auth.uid()
  );
$$;

grant execute on function public.owns_application(uuid) to authenticated;
grant execute on function public.parent_of(uuid) to authenticated;

-- ─── Enable RLS everywhere ──────────────────────────────────────────────────
alter table public.settings           enable row level security;
alter table public.profiles           enable row level security;
alter table public.sessions           enable row level security;
alter table public.portal_state       enable row level security;
alter table public.admission_sequences enable row level security;
alter table public.pins               enable row level security;
alter table public.pin_orders         enable row level security;
alter table public.applications       enable row level security;
alter table public.exam_subjects      enable row level security;
alter table public.exam_sittings      enable row level security;
alter table public.exam_attendance    enable row level security;
alter table public.exam_scores        enable row level security;
alter table public.cutoffs            enable row level security;
alter table public.parents            enable row level security;
alter table public.students           enable row level security;
alter table public.parent_children    enable row level security;
alter table public.fee_structures     enable row level security;
alter table public.payments           enable row level security;
alter table public.receipts           enable row level security;
alter table public.letters            enable row level security;
alter table public.notifications      enable row level security;
alter table public.message_log        enable row level security;
alter table public.audit_logs         enable row level security;

-- ─── Public / shared reads ─────────────────────────────────────────────────
drop policy if exists settings_public_read on public.settings;
create policy settings_public_read on public.settings
  for select to anon, authenticated using (true);

drop policy if exists sessions_public_read on public.sessions;
create policy sessions_public_read on public.sessions
  for select to anon, authenticated using (true);

drop policy if exists portal_state_public_read on public.portal_state;
create policy portal_state_public_read on public.portal_state
  for select to anon, authenticated using (true);

drop policy if exists exam_subjects_read on public.exam_subjects;
create policy exam_subjects_read on public.exam_subjects
  for select to authenticated using (true);

drop policy if exists cutoffs_read on public.cutoffs;
create policy cutoffs_read on public.cutoffs
  for select to authenticated using (true);

drop policy if exists fee_structures_read on public.fee_structures;
create policy fee_structures_read on public.fee_structures
  for select to authenticated using (true);

-- ─── Profiles ──────────────────────────────────────────────────────────────
drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles
  for select to authenticated
  using (
    id = auth.uid()
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
  );

drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- ─── Applications ──────────────────────────────────────────────────────────
drop policy if exists applications_read on public.applications;
create policy applications_read on public.applications
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
  );

-- ─── Students and parents ──────────────────────────────────────────────────
drop policy if exists students_read on public.students;
create policy students_read on public.students
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.parent_of(id)
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
  );

drop policy if exists parents_read on public.parents;
create policy parents_read on public.parents
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'FINANCE')
  );

drop policy if exists parent_children_read on public.parent_children;
create policy parent_children_read on public.parent_children
  for select to authenticated
  using (
    public.parent_of(student_id)
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR')
  );

-- ─── Money ─────────────────────────────────────────────────────────────────
drop policy if exists payments_read on public.payments;
create policy payments_read on public.payments
  for select to authenticated
  using (
    payer_profile_id = auth.uid()
    or public.has_role('FINANCE', 'ADMIN', 'SUPER_ADMIN')
  );

drop policy if exists receipts_read on public.receipts;
create policy receipts_read on public.receipts
  for select to authenticated
  using (
    issued_to = auth.uid()
    or public.has_role('FINANCE', 'ADMIN', 'SUPER_ADMIN')
  );

drop policy if exists letters_read on public.letters;
create policy letters_read on public.letters
  for select to authenticated
  using (
    public.owns_application(application_id)
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR')
  );

-- ─── Exam ──────────────────────────────────────────────────────────────────
drop policy if exists exam_scores_read on public.exam_scores;
create policy exam_scores_read on public.exam_scores
  for select to authenticated
  using (
    public.owns_application(application_id)
    or public.has_role('EXAM_OFFICER', 'REGISTRAR', 'ADMIN', 'SUPER_ADMIN')
  );

drop policy if exists exam_sittings_read on public.exam_sittings;
create policy exam_sittings_read on public.exam_sittings
  for select to authenticated
  using (public.has_role('EXAM_OFFICER', 'REGISTRAR', 'ADMIN', 'SUPER_ADMIN'));

drop policy if exists exam_attendance_read on public.exam_attendance;
create policy exam_attendance_read on public.exam_attendance
  for select to authenticated
  using (public.has_role('EXAM_OFFICER', 'REGISTRAR', 'ADMIN', 'SUPER_ADMIN'));

-- ─── Notifications ─────────────────────────────────────────────────────────
drop policy if exists notifications_read_own on public.notifications;
create policy notifications_read_own on public.notifications
  for select to authenticated
  using (profile_id = auth.uid());

drop policy if exists notifications_mark_read on public.notifications;
create policy notifications_mark_read on public.notifications
  for update to authenticated
  using (profile_id = auth.uid())
  with check (profile_id = auth.uid());

-- ─── Sensitive operational tables (staff read only) ────────────────────────
drop policy if exists pins_staff_read on public.pins;
create policy pins_staff_read on public.pins
  for select to authenticated
  using (public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR'));

drop policy if exists pin_orders_staff_read on public.pin_orders;
create policy pin_orders_staff_read on public.pin_orders
  for select to authenticated
  using (public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'FINANCE'));

drop policy if exists message_log_staff_read on public.message_log;
create policy message_log_staff_read on public.message_log
  for select to authenticated
  using (public.has_role('ADMIN', 'SUPER_ADMIN'));

drop policy if exists audit_logs_super_read on public.audit_logs;
create policy audit_logs_super_read on public.audit_logs
  for select to authenticated
  using (public.has_role('SUPER_ADMIN'));

-- ─── Privileges: nothing is writable from the client ───────────────────────
revoke all on all tables in schema public from anon, authenticated;

grant select on public.settings       to anon, authenticated;
grant select on public.sessions       to anon, authenticated;
grant select on public.portal_state   to anon, authenticated;

grant select on
  public.profiles,
  public.applications,
  public.students,
  public.parents,
  public.parent_children,
  public.fee_structures,
  public.payments,
  public.receipts,
  public.letters,
  public.notifications,
  public.exam_subjects,
  public.exam_scores,
  public.exam_sittings,
  public.exam_attendance,
  public.cutoffs,
  public.pins,
  public.pin_orders,
  public.message_log,
  public.audit_logs
to authenticated;

grant update (full_name, phone) on public.profiles to authenticated;
grant update (read_at) on public.notifications to authenticated;

-- audit trail cannot be rewritten by anyone with a client session
revoke insert, update, delete on public.audit_logs from anon, authenticated;

-- ===== 20261202000005_seed.sql =====
-- 0005 — seed: institution profile, current session, examination subjects
-- Idempotent. Figures come from decision D12 and are editable in the admin UI.

insert into public.settings (id, school_name, short_name, address, phone, email, website, primary_color, accent_color, registrar_title)
values (
  1,
  'Lariken International College',
  'Lariken',
  'Harmony Gold Estate, Opp. Olonde Estate, Ologuneru, Ibadan, Oyo State.',
  '08034015600, 07066063262, 09060003940',
  'internationalexams@larikencollege.com',
  'www.larikencollege.com',
  '#3C0830',
  '#FCC410',
  'Registrar'
)
on conflict (id) do nothing;

insert into public.portal_state (id, admissions_open)
values (1, false)
on conflict (id) do nothing;

insert into public.sessions (name, status, application_fee, pin_price, pin_required, form_prefix)
values ('2026/2027', 'DRAFT', 0, 10000, true, 'LAR')
on conflict (name) do nothing;

update public.portal_state ps
   set current_session_id = s.id
  from public.sessions s
 where ps.id = 1
   and s.name = '2026/2027'
   and ps.current_session_id is null;

insert into public.exam_subjects (session_id, name, code, max_score, is_compulsory, sort_order)
select s.id, v.name, v.code, 100, v.compulsory, v.sort_order
  from public.sessions s
 cross join (values
   ('English Language', 'ENG', true,  1),
   ('Mathematics',      'MTH', true,  2),
   ('Basic Science',    'BSC', false, 3),
   ('Social Studies',   'SST', false, 4)
 ) as v(name, code, compulsory, sort_order)
 where s.name = '2026/2027'
on conflict (session_id, name) do nothing;

-- ===== 20261202000006_storage.sql =====
-- 0006 — storage buckets and policies
-- Applicant documents are private. No makePublic equivalent exists here.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'applicant-documents',
  'applicant-documents',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
)
on conflict (id) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'public-assets',
  'public-assets',
  true,
  2097152,
  array['image/jpeg', 'image/png', 'image/webp', 'image/svg+xml']
)
on conflict (id) do nothing;

-- Public branding assets: world-readable, service-role writes only.
drop policy if exists public_assets_read on storage.objects;
create policy public_assets_read on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'public-assets');

-- Applicant uploads: a signed-in user may only write inside their own folder
-- ({uid}/...), read their own files, and staff may read everything.
drop policy if exists applicant_docs_insert_own on storage.objects;
create policy applicant_docs_insert_own on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'applicant-documents'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists applicant_docs_read_own on storage.objects;
create policy applicant_docs_read_own on storage.objects
  for select to authenticated
  using (
    bucket_id = 'applicant-documents'
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER')
    )
  );

-- No client update/delete: documents are immutable once uploaded.

-- ===== 20261202000007_service_role_grants.sql =====
-- 0007 — restore service_role privileges
--
-- 0004 revokes all table privileges from anon and authenticated so the client has
-- no write path. Supabase's service_role carries BYPASSRLS but still needs table
-- privileges for PostgREST/Edge Functions, and the blanket revoke can leave it
-- with only TRIGGER/TRUNCATE/REFERENCES. Grant it full server-side access back.
--
-- Nothing here weakens client security: service_role keys never leave the server.

grant all privileges on all tables in schema public to service_role;
grant all privileges on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;

alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;
alter default privileges in schema public grant execute on functions to service_role;

-- ===== 20261202000008_staff_usernames.sql =====
-- 0008 — staff usernames
--
-- Applicants sign in with a magic link / OTP. Staff may additionally use a
-- username + password (e.g. "lariken"). Supabase Auth signs in by email, so the
-- login screen resolves a username to the account email through this function.
--
-- Scope limits: only staff-role profiles are resolvable, and the caller still
-- needs the correct password. Unsalted username enumeration is therefore no more
-- revealing than a "user not found" message, but rate limiting at the edge should
-- still be added before launch.

alter table public.profiles add column if not exists username text;

create unique index if not exists profiles_username_unique
  on public.profiles (lower(username))
  where username is not null;

create or replace function public.resolve_login_email(p_identifier text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select u.email
    from public.profiles p
    join auth.users u on u.id = p.id
   where p.username is not null
     and lower(p.username) = lower(btrim(p_identifier))
     and p.is_active
     and p.role in ('SUPER_ADMIN', 'ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
   limit 1;
$$;

revoke all on function public.resolve_login_email(text) from public;
grant execute on function public.resolve_login_email(text) to anon, authenticated;

-- ===== 20261203000009_phase2_rpcs.sql =====
-- 0009 — Phase 2 RPCs: sessions, PINs, application submission
-- All writes are server-side. The client only calls these functions.

-- ─── Staff guard ────────────────────────────────────────────────────────────
create or replace function public.require_staff(variadic roles text[])
returns void
language plpgsql
stable
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;
  if not public.has_role(variadic roles) then
    raise exception 'not authorised' using errcode = '42501';
  end if;
end;
$$;

-- ─── Sessions ───────────────────────────────────────────────────────────────
create or replace function public.admin_save_session(p jsonb)
returns public.sessions
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.sessions;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  if nullif(p ->> 'id', '') is not null then
    update public.sessions set
      name            = coalesce(nullif(p ->> 'name', ''), name),
      status          = coalesce((p ->> 'status')::public.session_status, status),
      application_fee = coalesce((p ->> 'application_fee')::numeric, application_fee),
      pin_price       = coalesce((p ->> 'pin_price')::numeric, pin_price),
      pin_required    = coalesce((p ->> 'pin_required')::boolean, pin_required),
      form_prefix     = coalesce(nullif(p ->> 'form_prefix', ''), form_prefix),
      opens_at        = coalesce((p ->> 'opens_at')::timestamptz, opens_at),
      closes_at       = coalesce((p ->> 'closes_at')::timestamptz, closes_at),
      exam_date       = coalesce((p ->> 'exam_date')::date, exam_date)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.sessions (
      name, status, application_fee, pin_price, pin_required, form_prefix,
      opens_at, closes_at, exam_date
    ) values (
      nullif(p ->> 'name', ''),
      coalesce((p ->> 'status')::public.session_status, 'DRAFT'),
      coalesce((p ->> 'application_fee')::numeric, 0),
      coalesce((p ->> 'pin_price')::numeric, 0),
      coalesce((p ->> 'pin_required')::boolean, true),
      coalesce(nullif(p ->> 'form_prefix', ''), 'LAR'),
      (p ->> 'opens_at')::timestamptz,
      (p ->> 'closes_at')::timestamptz,
      (p ->> 'exam_date')::date
    )
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.admin_set_current_session(p_session uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');
  update public.portal_state set current_session_id = p_session where id = 1;
end;
$$;

create or replace function public.admin_set_admissions_open(p_open boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');
  update public.portal_state set admissions_open = p_open where id = 1;
end;
$$;

-- ─── PIN batches ────────────────────────────────────────────────────────────
-- Codes are returned once, in plaintext, for printing. Only the hash is stored.
create or replace function public.admin_create_pin_batch(p_count integer default 50)
returns table (code text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session uuid;
  v_batch   uuid := gen_random_uuid();
  v_code    text;
  v_hash    text;
  i         integer;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  select current_session_id into v_session from public.portal_state where id = 1;
  if v_session is null then
    raise exception 'Set a current admission session first.';
  end if;

  for i in 1..least(greatest(p_count, 1), 500) loop
    v_code := 'LAR' || (
      select string_agg(
        substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (1 + floor(random() * 32))::int, 1),
        ''
      )
      from generate_series(1, 5)
    );
    v_hash := encode(extensions.digest(v_code || 'LARIKEN_PIN_V1', 'sha256'), 'hex');

    insert into public.pins (session_id, code_hash, code_hint, batch_id, created_by)
    values (v_session, v_hash, right(v_code, 4), v_batch, auth.uid());

    code := v_code;
    return next;
  end loop;
end;
$$;

-- ─── Applicant: check a PIN without consuming it ────────────────────────────
create or replace function public.check_pin(p_code text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v public.pins;
begin
  if auth.uid() is null then
    return false;
  end if;

  select * into v
    from public.pins
   where code_hash = encode(
           extensions.digest(upper(btrim(p_code)) || 'LARIKEN_PIN_V1', 'sha256'), 'hex')
     and revoked_at is null
     and used_at is null
   limit 1;

  if v.id is null then
    return false;
  end if;
  if v.assigned_to is not null and v.assigned_to <> auth.uid() then
    return false;
  end if;
  return true;
end;
$$;

-- ─── Applicant: submit the application ──────────────────────────────────────
create or replace function public.submit_application(p_code text, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pin      public.pins;
  v_session  public.sessions;
  v_app_no   text;
  v_exam_no  text;
  v_app_id   uuid := gen_random_uuid();
  v_email    text;
  v_rating   text;
begin
  if auth.uid() is null then
    raise exception 'Please sign in before submitting.' using errcode = '28000';
  end if;

  select s.* into v_session
    from public.portal_state ps
    join public.sessions s on s.id = ps.current_session_id
   where ps.id = 1;

  if v_session.id is null then
    raise exception 'No admission session is open.';
  end if;
  if not public.session_is_open(v_session.id) then
    raise exception 'Admissions are closed.';
  end if;

  select * into v_pin
    from public.pins
   where code_hash = encode(
           extensions.digest(upper(btrim(p_code)) || 'LARIKEN_PIN_V1', 'sha256'), 'hex')
     and session_id = v_session.id
     and revoked_at is null
     and used_at is null
   limit 1;

  if v_pin.id is null then
    raise exception 'That registration PIN is not valid.';
  end if;
  if v_pin.assigned_to is not null and v_pin.assigned_to <> auth.uid() then
    raise exception 'That PIN is already in use by another applicant.';
  end if;

  select email into v_email from auth.users where id = auth.uid();

  v_rating := nullif(p ->> 'academic_rating', '');
  if v_rating is not null and v_rating not in ('Very Good', 'Good', 'Average', 'Barely Average') then
    v_rating := null;
  end if;

  v_app_no  := public.next_admission_no(v_session.id, 'application');
  v_exam_no := public.next_admission_no(v_session.id, 'exam');

  insert into public.applications (
    id, session_id, profile_id, application_no, exam_no, pin_id, status,
    surname, first_name, middle_name, gender, phone, email, date_of_birth,
    place_of_birth, nationality, religion, state_of_origin, lga, address,
    sibling_in_college, languages, previous_schools, principal_contact,
    proposed_class, mother_title, mother_name, mother_phone, mother_email,
    mother_occupation, mother_employer, father_title, father_name, father_phone,
    father_email, father_occupation, father_employer, sponsor, sponsor_other,
    awards, favourite_subject, academic_rating, suspension_details,
    declaration_name, declaration_signed_at, guardian_name, guardian_phone,
    guardian_email, guardian_relationship, passport_path, exam_centre
  ) values (
    v_app_id, v_session.id, auth.uid(), v_app_no, v_exam_no, v_pin.id, 'SUBMITTED',
    nullif(p ->> 'surname', ''), nullif(p ->> 'first_name', ''),
    nullif(p ->> 'middle_name', ''), nullif(p ->> 'gender', ''),
    coalesce(nullif(p ->> 'phone', ''), ''),
    coalesce(v_email, p ->> 'email'),
    (p ->> 'date_of_birth')::date,
    nullif(p ->> 'place_of_birth', ''), coalesce(p ->> 'nationality', 'Nigerian'),
    nullif(p ->> 'religion', ''), nullif(p ->> 'state_of_origin', ''),
    nullif(p ->> 'lga', ''), nullif(p ->> 'address', ''),
    nullif(p ->> 'sibling_in_college', ''),
    coalesce((p -> 'languages')::jsonb, '[]'::jsonb),
    coalesce((p -> 'previous_schools')::jsonb, '[]'::jsonb),
    nullif(p ->> 'principal_contact', ''),
    coalesce(nullif(p ->> 'proposed_class', ''), 'JSS 1'),
    nullif(p ->> 'mother_title', ''), nullif(p ->> 'mother_name', ''),
    nullif(p ->> 'mother_phone', ''), nullif(p ->> 'mother_email', ''),
    nullif(p ->> 'mother_occupation', ''), nullif(p ->> 'mother_employer', ''),
    nullif(p ->> 'father_title', ''), nullif(p ->> 'father_name', ''),
    nullif(p ->> 'father_phone', ''), nullif(p ->> 'father_email', ''),
    nullif(p ->> 'father_occupation', ''), nullif(p ->> 'father_employer', ''),
    nullif(p ->> 'sponsor', ''), nullif(p ->> 'sponsor_other', ''),
    nullif(p ->> 'awards', ''), nullif(p ->> 'favourite_subject', ''),
    v_rating, nullif(p ->> 'suspension_details', ''),
    nullif(p ->> 'declaration_name', ''), now(),
    nullif(p ->> 'guardian_name', ''), nullif(p ->> 'guardian_phone', ''),
    nullif(p ->> 'guardian_email', ''), nullif(p ->> 'guardian_relationship', ''),
    nullif(p ->> 'passport_path', ''), nullif(p ->> 'exam_centre', '')
  );

  update public.pins
     set used_at = now(), assigned_to = auth.uid()
   where id = v_pin.id;

  insert into public.notifications (profile_id, title, body, link)
  values (
    auth.uid(),
    'Application received',
    'Your application ' || v_app_no || ' has been received. Your examination number is ' || v_exam_no || '.',
    '/progress'
  );

  return jsonb_build_object(
    'application_id', v_app_id,
    'application_no', v_app_no,
    'exam_no', v_exam_no
  );
end;
$$;

-- ─── Staff: move an application through review ──────────────────────────────
create or replace function public.admin_set_application_status(p_id uuid, p_status public.app_status)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  update public.applications
     set status = p_status,
         admitted_at = case when p_status = 'ADMITTED' then now() else admitted_at end
   where id = p_id;

  insert into public.notifications (profile_id, title, body, link)
  select a.profile_id,
         'Application update',
         'Your application ' || a.application_no || ' is now ' || p_status || '.',
         '/progress'
    from public.applications a
   where a.id = p_id;
end;
$$;

-- ─── Privileges ─────────────────────────────────────────────────────────────
revoke all on function public.require_staff(text[]) from public, anon, authenticated;
revoke all on function public.admin_save_session(jsonb) from public, anon, authenticated;
revoke all on function public.admin_set_current_session(uuid) from public, anon, authenticated;
revoke all on function public.admin_set_admissions_open(boolean) from public, anon, authenticated;
revoke all on function public.admin_create_pin_batch(integer) from public, anon, authenticated;
revoke all on function public.admin_set_application_status(uuid, public.app_status) from public, anon, authenticated;
revoke all on function public.submit_application(text, jsonb) from public, anon, authenticated;
revoke all on function public.check_pin(text) from public, anon, authenticated;

grant execute on function public.admin_save_session(jsonb) to authenticated;
grant execute on function public.admin_set_current_session(uuid) to authenticated;
grant execute on function public.admin_set_admissions_open(boolean) to authenticated;
grant execute on function public.admin_create_pin_batch(integer) to authenticated;
grant execute on function public.admin_set_application_status(uuid, public.app_status) to authenticated;
grant execute on function public.submit_application(text, jsonb) to authenticated;
grant execute on function public.check_pin(text) to authenticated;

-- ===== 20261203000010_exam_centres.sql =====
-- 0010 — exam centres managed by the school
create table if not exists public.exam_centres (
  id         uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.sessions (id) on delete cascade,
  name       text not null,
  address    text,
  capacity   integer check (capacity is null or capacity > 0),
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  unique (session_id, name)
);

create index if not exists exam_centres_session_idx on public.exam_centres (session_id, is_active);

alter table public.exam_centres enable row level security;

drop policy if exists exam_centres_read on public.exam_centres;
create policy exam_centres_read on public.exam_centres
  for select to authenticated
  using (
    is_active
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER')
  );

-- ─── Admin CRUD ─────────────────────────────────────────────────────────────
create or replace function public.admin_save_exam_centre(p jsonb)
returns public.exam_centres
language plpgsql
security definer
set search_path = public
as $$
declare
  v public.exam_centres;
  v_session uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER');

  v_session := coalesce(
    nullif(p ->> 'session_id', '')::uuid,
    (select current_session_id from public.portal_state where id = 1)
  );

  if nullif(p ->> 'id', '') is not null then
    update public.exam_centres set
      name      = coalesce(nullif(p ->> 'name', ''), name),
      address   = coalesce(p ->> 'address', address),
      capacity  = coalesce((p ->> 'capacity')::integer, capacity),
      is_active = coalesce((p ->> 'is_active')::boolean, is_active)
    where id = (p ->> 'id')::uuid
    returning * into v;
  else
    insert into public.exam_centres (session_id, name, address, capacity)
    values (v_session, nullif(p ->> 'name', ''), nullif(p ->> 'address', ''), (p ->> 'capacity')::integer)
    returning * into v;
  end if;

  return v;
end;
$$;

create or replace function public.admin_delete_exam_centre(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');
  delete from public.exam_centres where id = p_id;
end;
$$;

revoke all on function public.admin_save_exam_centre(jsonb) from public, anon, authenticated;
revoke all on function public.admin_delete_exam_centre(uuid) from public, anon, authenticated;
grant execute on function public.admin_save_exam_centre(jsonb) to authenticated;
grant execute on function public.admin_delete_exam_centre(uuid) to authenticated;

grant select on public.exam_centres to authenticated;

-- Applications track when the emailed copy was sent, so a retry cannot spam.
alter table public.applications add column if not exists copy_sent_at timestamptz;

-- ===== 20261203000011_admission.sql =====
-- 0011 — admission: student record + role promotion
-- Admitting is the only way a STUDENT role is granted.

-- 1. Admission numbers share the per-session sequence.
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
  if p_kind not in ('application', 'exam', 'admission') then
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

  if p_kind = 'admission' then
    return format('%s/ADM/%s/%s', upper(v_prefix), v_year, lpad(v_seq::text, 4, '0'));
  end if;

  return format('%s/%s/%s', upper(v_prefix), v_year, lpad(v_seq::text, 4, '0'));
end;
$$;

revoke all on function public.next_admission_no(uuid, text) from public, anon, authenticated;

-- 2. Admit: create the student, mark the application, upgrade the account.
create or replace function public.admin_admit_application(p_id uuid, p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app     public.applications;
  v_no      text;
  v_class   text;
  v_student uuid;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'REGISTRAR');

  select * into v_app from public.applications where id = p_id;
  if v_app.id is null then
    raise exception 'Application not found.';
  end if;

  if v_app.status = 'ADMITTED' then
    return jsonb_build_object(
      'already', true,
      'admission_no', (select admission_no from public.students where application_id = p_id)
    );
  end if;

  if v_app.status in ('REJECTED', 'NOT_ADMITTED') then
    raise exception 'This application was marked not successful.';
  end if;

  v_class := coalesce(nullif(p ->> 'class', ''), v_app.proposed_class, 'JSS 1');
  v_no := coalesce(
    nullif(p ->> 'admission_no', ''),
    public.next_admission_no(v_app.session_id, 'admission')
  );

  insert into public.students (profile_id, application_id, admission_no, class, status, admitted_on)
  values (v_app.profile_id, v_app.id, v_no, v_class, 'Active', current_date)
  on conflict (application_id) do update
    set admission_no = excluded.admission_no,
        class = excluded.class,
        status = 'Active'
  returning id into v_student;

  update public.applications
     set status = 'ADMITTED',
         admitted_at = now(),
         class_admitted = v_class
   where id = p_id;

  -- Role changes are server-owned: this is the only path to STUDENT.
  update auth.users
     set raw_app_meta_data =
           coalesce(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', 'STUDENT')
   where id = v_app.profile_id;

  insert into public.notifications (profile_id, title, body, link)
  values (
    v_app.profile_id,
    'You have been admitted',
    'Congratulations! Your admission number is ' || v_no || '.',
    '/dashboard'
  );

  return jsonb_build_object(
    'admission_no', v_no,
    'student_id', v_student,
    'class', v_class
  );
end;
$$;

revoke all on function public.admin_admit_application(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.admin_admit_application(uuid, jsonb) to authenticated;

-- ===== 20261203000012_scoring.sql =====
-- 0012 — Phase 3: score entry, Excel import, cut-off and outcomes

-- ─── Enter/edit one candidate's scores ──────────────────────────────────────
create or replace function public.admin_save_scores(p_application uuid, p_scores jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app     public.applications;
  v_item    jsonb;
  v_subject public.exam_subjects;
  v_score   numeric;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  select * into v_app from public.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Application not found.';
  end if;

  for v_item in select * from jsonb_array_elements(p_scores) loop
    select * into v_subject
      from public.exam_subjects
     where id = (v_item ->> 'subject_id')::uuid
       and session_id = v_app.session_id;

    if v_subject.id is null then
      raise exception 'Unknown subject for this session.';
    end if;

    v_score := (v_item ->> 'score')::numeric;
    if v_score is null or v_score < 0 or v_score > v_subject.max_score then
      raise exception 'Score for % must be between 0 and %.', v_subject.name, v_subject.max_score;
    end if;

    insert into public.exam_scores (application_id, subject_id, score, entered_by, updated_at)
    values (p_application, v_subject.id, v_score, auth.uid(), now())
    on conflict (application_id, subject_id) do update
      set score = excluded.score, entered_by = excluded.entered_by, updated_at = now();
  end loop;
end;
$$;

-- ─── Bulk import (Excel rows already parsed by the browser) ─────────────────
-- p_rows: [{ "application_no": "LAR/2026/0001", "subject": "Mathematics", "score": 72 }]
create or replace function public.admin_import_scores(p_session uuid, p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row     jsonb;
  v_app     public.applications;
  v_subject public.exam_subjects;
  v_score   numeric;
  v_ok      integer := 0;
  v_errors  jsonb := '[]'::jsonb;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  for v_row in select * from jsonb_array_elements(p_rows) loop
    begin
      select * into v_app
        from public.applications
       where session_id = p_session
         and application_no = btrim(v_row ->> 'application_no');

      if v_app.id is null then
        raise exception 'Application % not found', v_row ->> 'application_no';
      end if;

      select * into v_subject
        from public.exam_subjects
       where session_id = p_session
         and lower(name) = lower(btrim(v_row ->> 'subject'));

      if v_subject.id is null then
        raise exception 'Unknown subject %', v_row ->> 'subject';
      end if;

      v_score := (v_row ->> 'score')::numeric;
      if v_score < 0 or v_score > v_subject.max_score then
        raise exception 'Score % out of range for %', v_score, v_subject.name;
      end if;

      insert into public.exam_scores (application_id, subject_id, score, entered_by, updated_at)
      values (v_app.id, v_subject.id, v_score, auth.uid(), now())
      on conflict (application_id, subject_id) do update
        set score = excluded.score, entered_by = excluded.entered_by, updated_at = now();

      v_ok := v_ok + 1;
    exception when others then
      v_errors := v_errors || jsonb_build_object(
        'row', v_row,
        'error', sqlerrm
      );
    end;
  end loop;

  return jsonb_build_object('imported', v_ok, 'errors', v_errors);
end;
$$;

-- ─── Cut-off ────────────────────────────────────────────────────────────────
create or replace function public.admin_save_cutoff(p_session uuid, p_total numeric, p_subject_min jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN');

  insert into public.cutoffs (session_id, total_min, subject_min, published_by, updated_at)
  values (p_session, coalesce(p_total, 0), coalesce(p_subject_min, '{}'::jsonb), auth.uid(), now())
  on conflict (session_id) do update
    set total_min = excluded.total_min,
        subject_min = excluded.subject_min,
        published_by = excluded.published_by,
        updated_at = now();

  update public.sessions set cutoff_total = coalesce(p_total, 0) where id = p_session;
end;
$$;

-- ─── Apply cut-off to every candidate with scores ───────────────────────────
create or replace function public.admin_compute_outcomes(p_session uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_app        public.applications;
  v_total      numeric;
  v_cutoff     numeric;
  v_subject    jsonb;
  v_ok         boolean;
  v_success    integer := 0;
  v_failed     integer := 0;
begin
  perform public.require_staff('ADMIN', 'SUPER_ADMIN', 'EXAM_OFFICER', 'REGISTRAR');

  select coalesce(c.total_min, s.cutoff_total, 0), coalesce(c.subject_min, '{}'::jsonb)
    into v_cutoff, v_subject
    from public.sessions s
    left join public.cutoffs c on c.session_id = s.id
   where s.id = p_session;

  for v_app in
    select * from public.applications
     where session_id = p_session
       and status not in ('REJECTED', 'NOT_ADMITTED')
  loop
    select coalesce(sum(score), 0) into v_total
      from public.exam_scores
     where application_id = v_app.id;

    -- every configured subject minimum must be met
    select coalesce(bool_and(
             coalesce((
               select es.score
                 from public.exam_scores es
                 join public.exam_subjects su on su.id = es.subject_id
                where es.application_id = v_app.id
                  and lower(su.name) = lower(kv.key)
                limit 1
             ), 0) >= (kv.value)::numeric
           ), true)
      into v_ok
      from jsonb_each_text(v_subject) kv;

    if v_total >= v_cutoff and v_ok then
      v_success := v_success + 1;
      update public.applications
         set total_score = v_total, cutoff_applied = v_cutoff, outcome = 'SUCCESSFUL'
       where id = v_app.id;
    else
      v_failed := v_failed + 1;
      update public.applications
         set total_score = v_total, cutoff_applied = v_cutoff, outcome = 'NOT_SUCCESSFUL'
       where id = v_app.id;
    end if;
  end loop;

  return jsonb_build_object('successful', v_success, 'not_successful', v_failed, 'cutoff', v_cutoff);
end;
$$;

revoke all on function public.admin_save_scores(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.admin_import_scores(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.admin_save_cutoff(uuid, numeric, jsonb) from public, anon, authenticated;
revoke all on function public.admin_compute_outcomes(uuid) from public, anon, authenticated;

grant execute on function public.admin_save_scores(uuid, jsonb) to authenticated;
grant execute on function public.admin_import_scores(uuid, jsonb) to authenticated;
grant execute on function public.admin_save_cutoff(uuid, numeric, jsonb) to authenticated;
grant execute on function public.admin_compute_outcomes(uuid) to authenticated;

-- ===== 20261203000013_sittings_results.sql =====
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

-- ===== 20261203000014_letters.sql =====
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

-- ===== 20261203000015_notifications.sql =====
-- 0015 — notification bookkeeping
alter table public.applications
  add column if not exists admission_notice_sent_at timestamptz;

create index if not exists message_log_created_idx on public.message_log (created_at desc);
