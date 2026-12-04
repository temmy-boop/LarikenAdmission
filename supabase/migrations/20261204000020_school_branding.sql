-- 0020 — school branding captured during setup

alter table public.schools
  add column if not exists tagline       text,
  add column if not exists logo_url      text,
  add column if not exists primary_color text default '#3C0830',
  add column if not exists accent_color  text default '#FCC410';

-- The owner may upload school logos to the public assets bucket.
drop policy if exists public_assets_super_write on storage.objects;
create policy public_assets_super_write on storage.objects
  for insert to authenticated
  with check (bucket_id = 'public-assets' and public.has_role('SUPER_ADMIN'));

drop policy if exists public_assets_super_update on storage.objects;
create policy public_assets_super_update on storage.objects
  for update to authenticated
  using (bucket_id = 'public-assets' and public.has_role('SUPER_ADMIN'))
  with check (bucket_id = 'public-assets' and public.has_role('SUPER_ADMIN'));

drop policy if exists public_assets_super_delete on storage.objects;
create policy public_assets_super_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'public-assets' and public.has_role('SUPER_ADMIN'));
