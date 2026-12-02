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
