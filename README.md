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

## Supabase auth configuration

The app uses magic links **and** a 6-digit fallback code, so two dashboard settings matter:

1. **Authentication → URL Configuration**
   - Site URL: `http://localhost:5173` in development, the production domain in production.
   - Additional redirect URLs: `http://localhost:5173/auth/callback` and
     `https://<domain>/auth/callback`.
2. **Authentication → Email Templates → Magic Link**
   Include both the link and the token, otherwise the OTP field cannot work:

   ```html
   <h2>Sign in to Lariken Admissions</h2>
   <p><a href="{{ .ConfirmationURL }}">Open the portal</a></p>
   <p>Or enter this code: <strong>{{ .Token }}</strong></p>
   ```

3. **Authentication → SMTP** — the built-in sender is rate-limited to a handful of messages
   per hour. Configure Resend/SendGrid before inviting real applicants.

### First administrator

1. Sign in once with the owner's email so the account exists.
2. Run `supabase/seed/00_admin_bootstrap.sql` in the SQL Editor with that email.

Until a role is set, every account is `APPLICANT`.

## Sign-in

| Audience | Method |
|---|---|
| Applicants, parents, students | Email magic link, or the 6-digit code from the same email |
| Staff (admin, registrar, exam officer, finance) | Password, using **email or username** |

Staff usernames are stored on `profiles.username` and resolved by the
`resolve_login_email()` RPC, which only accepts active staff roles. The seeded
super administrator is username `lariken`; its password is held outside this repo.

> Note: the RPC returns the account email for a known staff username. Rate limiting
> should be added at the edge before launch; a future iteration can move the whole
> check into an Edge Function so the email is never returned to the browser.

## Payments (Paystack)

PIN purchase uses **Paystack Inline** with the public key, then a Supabase Edge Function
verifies the transaction with the secret key before issuing the PIN.

```bash
# secret key — server-side only
supabase secrets set PAYSTACK_SECRET_KEY=sk_test_xxx

# deploy / redeploy
supabase functions deploy verify-pin-payment --use-api
```

- Amount is taken from `sessions.pin_price` on the server and compared with what Paystack
  reports; the client cannot influence it.
- `pin_orders.reference` is unique, so a reference can only ever issue one PIN.
- Test card: `4084 0840 8408 4081`, any future expiry, CVV `408`, PIN `0000`, OTP `123456`.

## WhatsApp notifications

The notifier supports Meta's WhatsApp Cloud API. Two modes:

- **Template mode (production)** — used automatically when the template vars are set.
  Business-initiated messages *must* use an approved template.
- **Text mode** — only works within 24 hours of the recipient messaging your business.

```bash
supabase secrets set \
  WHATSAPP_TOKEN=EAAG... \
  WHATSAPP_PHONE_ID=1234567890 \
  WHATSAPP_TEMPLATE_APPLICATION=application_received \
  WHATSAPP_TEMPLATE_ADMISSION=admission_offered \
  WHATSAPP_TEMPLATE_LANG=en_US \
  --project-ref inrxfxxmxzstnxzwytqv

supabase functions deploy send-application-copy send-admission-notice --use-api
```

Templates expect body parameters in this order:

| Template | {{1}} | {{2}} | {{3}} |
|---|---|---|---|
| `application_received` | candidate name | application number | exam number |
| `admission_offered` | candidate name | class | admission number |

Every attempt is recorded in `message_log` and shown under **Admin → Notifications**.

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
