--- Lariken Admission Portal combined schema (generated 2026-12-02 14:11) ---

-- ===== 20261202000001_enums.sql =====
-- 0001 â€” enums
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
-- 0002 â€” tables, keys, constraints, indexes
-- Single tenant. Every admission artefact is scoped to a session.

-- â”€â”€â”€ Settings (one row) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Profiles (1:1 with auth.users) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
create table if not exists public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  full_name   text,
  phone       text,
  role        public.user_role not null default 'APPLICANT',
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- â”€â”€â”€ Sessions â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Admission PINs â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Applications â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Entrance examination â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ People â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Money â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Communication & audit â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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
-- 0003 â€” helper functions, triggers, numbering
-- Security-definer helpers are the only way the client learns its role.

-- â”€â”€â”€ Role resolution â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Session lock â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Transactional numbering (service role only) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ updated_at â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- â”€â”€â”€ New auth user â†’ profile â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Keep profiles.role in step with the trusted claim â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Append-only audit â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Attach triggers â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Execution privileges â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
-- Helpers used inside RLS must be callable by the roles that evaluate policies.
revoke all on function public.next_admission_no(uuid, text) from public, anon, authenticated;
grant execute on function public.app_role() to anon, authenticated;
grant execute on function public.has_role(text[]) to anon, authenticated;
grant execute on function public.session_is_open(uuid) to anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.sync_profile_role() from public, anon, authenticated;
revoke all on function public.audit_row() from public, anon, authenticated;

-- ===== 20261202000004_rls.sql =====
-- 0004 â€” row level security, grants
-- Deny by default. Staff writes go through RPC/Edge Functions, never the client.

-- â”€â”€â”€ Ownership helpers (security definer avoids policy recursion) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Enable RLS everywhere â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Public / shared reads â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Profiles â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Applications â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
drop policy if exists applications_read on public.applications;
create policy applications_read on public.applications
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.has_role('ADMIN', 'SUPER_ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
  );

-- â”€â”€â”€ Students and parents â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Money â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Exam â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Notifications â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
drop policy if exists notifications_read_own on public.notifications;
create policy notifications_read_own on public.notifications
  for select to authenticated
  using (profile_id = auth.uid());

drop policy if exists notifications_mark_read on public.notifications;
create policy notifications_mark_read on public.notifications
  for update to authenticated
  using (profile_id = auth.uid())
  with check (profile_id = auth.uid());

-- â”€â”€â”€ Sensitive operational tables (staff read only) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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

-- â”€â”€â”€ Privileges: nothing is writable from the client â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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
-- 0005 â€” seed: institution profile, current session, examination subjects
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
-- 0006 â€” storage buckets and policies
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
-- 0007 â€” restore service_role privileges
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
-- 0008 â€” staff usernames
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
