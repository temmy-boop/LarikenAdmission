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
