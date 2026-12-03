/**
 * Public runtime configuration.
 *
 * Only the Supabase URL and the anon (publishable) key belong here.
 * The service-role key must never reach the browser — it lives only in
 * Edge Function secrets.
 */
const supabaseUrl = (import.meta.env.VITE_SUPABASE_URL ?? '').trim();
const supabaseAnonKey = (import.meta.env.VITE_SUPABASE_ANON_KEY ?? '').trim();
const paystackPublicKey = (import.meta.env.VITE_PAYSTACK_PUBLIC_KEY ?? '').trim();

if (!supabaseUrl || !supabaseAnonKey) {
  throw new Error(
    'Supabase is not configured. Copy .env.example to .env.local and set ' +
      'VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY.',
  );
}

export const env = {
  supabaseUrl,
  supabaseAnonKey,
  paystackPublicKey,
  siteUrl: (import.meta.env.VITE_SITE_URL ?? window.location.origin).replace(/\/$/, ''),
} as const;
