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
