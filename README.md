# Lariken International College — Admission Portal

Admission management system for Lariken International College, Ibadan (Cambridge
International School). Built on **React + Vite + TypeScript + Tailwind** with **Supabase**
(Postgres, Auth, Storage, Edge Functions).

> This is a new, independent project. It does **not** share code, configuration or
> credentials with the BROCHEST/EduMachine application.

---

## Status

**Phase 1 — foundation.** Auth, roles, RLS, settings and the app shell are in place.
Application form, PIN purchase, payments, examinations and results follow in Phases 2–4.

## Stack

| Layer | Choice |
|---|---|
| UI | React 18, Vite 6, TypeScript (strict), Tailwind 3 |
| Routing | React Router 7 with role guards |
| Data | Supabase JS + TanStack Query |
| Auth | Supabase Auth — magic link + email OTP, **no passwords** |
| DB | Postgres 15 with row level security |
| Hosting | Vercel |

## Local setup

```bash
npm install
cp .env.example .env.local     # then fill in the Supabase URL + anon key
npm run dev
```

`.env.local` holds only the **public** URL and anon key. The service-role key must never
appear in this repo or in the browser.

## Database

Migrations live in `supabase/migrations/` and are applied in order:

| File | Contents |
|---|---|
| `…0001_enums.sql` | Role, session, status, payment and outcome enums |
| `…0002_tables.sql` | 22 tables, keys, constraints, indexes |
| `…0003_functions.sql` | Role helpers, session lock, numbering, audit triggers |
| `…0004_rls.sql` | RLS policies and column-level grants |
| `…0005_seed.sql` | Institution profile, 2026/2027 session, exam subjects |
| `…0006_storage.sql` | Private buckets and storage policies |

### Applying them

The Supabase CLI needs either a database password or a personal access token:

```bash
supabase login
supabase link --project-ref inrxfxxmxzstnxzwytqv
supabase db push
```

If you do not have those yet, open **Supabase → SQL Editor**, paste
`supabase/combined.sql` (generated from the six migrations) and run it once.

### First administrator

1. Sign in once with the owner's email so the account exists.
2. Run `supabase/seed/00_admin_bootstrap.sql` in the SQL Editor with that email.

Until a role is set, every account is `APPLICANT`.

## Security model

- Roles are stored in `auth.users.raw_app_meta_data.role` (service-role only) and mirrored
  to `public.profiles.role`. The client cannot write either.
- Every table has RLS. There is no "allow all" policy.
- Clients have **no** `INSERT`/`UPDATE`/`DELETE` grant on business tables. Writes go
  through Edge Functions or `SECURITY DEFINER` RPCs.
- `audit_logs` is append-only and readable only by `SUPER_ADMIN`.
- Storage buckets are private; applicants may only write inside their own `{uid}/` folder.

## Scripts

```bash
npm run dev        # local dev server
npm run build      # typecheck + production build
npm run typecheck  # tsc --noEmit
npm run lint       # eslint
npm test           # vitest
```

## Deployment

Vercel project with `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` set per environment.
Add `https://<domain>/auth/callback` to Supabase → Authentication → URL configuration.

## Repository

`https://github.com/temmy-boop/LarikenAdmission`
