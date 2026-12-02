-- Bootstrap the first SUPER_ADMIN.
-- Run ONCE in the Supabase SQL Editor after the migrations, replacing the email.
--
-- Why both statements: the claim in raw_app_meta_data is authoritative and is
-- what Edge Functions and RLS trust; profiles.role is the readable mirror used
-- by the UI. A trigger keeps them in sync for future changes.

-- 1. Grant the trusted claim.
update auth.users
   set raw_app_meta_data =
         coalesce(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('role', 'SUPER_ADMIN')
 where email = 'owner@larikencollege.example';

-- 2. Mirror it onto the profile (the update trigger above would also do this,
--    but this makes the intent explicit and works if the trigger is missing).
update public.profiles
   set role = 'SUPER_ADMIN'
 where id = (select id from auth.users where email = 'owner@larikencollege.example');

-- Verify
select u.email, u.raw_app_meta_data ->> 'role' as claim, p.role as profile_role
  from auth.users u
  join public.profiles p on p.id = u.id
 where u.email = 'owner@larikencollege.example';
