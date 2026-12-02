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
