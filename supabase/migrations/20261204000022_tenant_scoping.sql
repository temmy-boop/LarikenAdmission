-- 0022 — remaining tenant scoping

-- Applications inherit their school from the session they belong to.
create or replace function public.set_application_school()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.school_id is null then
    select school_id into new.school_id from public.sessions where id = new.session_id;
  end if;
  return new;
end;
$$;

drop trigger if exists applications_set_school on public.applications;
create trigger applications_set_school
  before insert on public.applications
  for each row execute function public.set_application_school();

-- ─── Students: only staff of the same school (or the learner/parent) ───────
drop policy if exists students_read on public.students;
create policy students_read on public.students
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.parent_of(id)
    or public.has_role('SUPER_ADMIN')
    or (
      public.has_role('ADMIN', 'REGISTRAR', 'EXAM_OFFICER', 'FINANCE')
      and exists (
        select 1 from public.applications a
         where a.profile_id = public.students.profile_id
           and a.school_id = public.my_school_id()
      )
    )
  );

-- ─── Exam scores: scoped through the application ───────────────────────────
drop policy if exists exam_scores_read on public.exam_scores;
create policy exam_scores_read on public.exam_scores
  for select to authenticated
  using (
    public.owns_application(application_id)
    or public.has_role('SUPER_ADMIN')
    or (
      public.has_role('EXAM_OFFICER', 'REGISTRAR', 'ADMIN')
      and exists (
        select 1 from public.applications a
         where a.id = public.exam_scores.application_id
           and a.school_id = public.my_school_id()
      )
    )
  );

-- ─── Parents: scoped through their children ────────────────────────────────
drop policy if exists parents_read on public.parents;
create policy parents_read on public.parents
  for select to authenticated
  using (
    profile_id = auth.uid()
    or public.has_role('SUPER_ADMIN')
    or (
      public.has_role('ADMIN', 'REGISTRAR', 'FINANCE')
      and exists (
        select 1
          from public.parent_children pc
          join public.students st on st.id = pc.student_id
          join public.applications a on a.profile_id = st.profile_id
         where pc.parent_id = public.parents.id
           and a.school_id = public.my_school_id()
      )
    )
  );

-- ─── Sessions belonging to a school only ──────────────────────────────────
drop policy if exists sessions_public_read on public.sessions;
create policy sessions_public_read on public.sessions
  for select to anon, authenticated
  using (
    school_id is null
    or public.has_role('SUPER_ADMIN')
    or school_id = public.my_school_id()
  );
