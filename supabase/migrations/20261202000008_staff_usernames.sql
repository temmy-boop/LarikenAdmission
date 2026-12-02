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
