// verify-pin-payment
// Verifies a Paystack transaction for a registration PIN, then issues the PIN.
// JWT verification is ON: only a signed-in applicant can claim a PIN.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
const PAYSTACK_SECRET = Deno.env.get('PAYSTACK_SECRET_KEY') ?? '';

const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

function randomCode(): string {
  let out = 'LAR';
  const bytes = crypto.getRandomValues(new Uint8Array(5));
  for (const byte of bytes) out += ALPHABET[byte % ALPHABET.length];
  return out;
}

async function hashCode(code: string): Promise<string> {
  const data = new TextEncoder().encode(`${code}LARIKEN_PIN_V1`);
  const digest = await crypto.subtle.digest('SHA-256', data);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  try {
    const admin = createClient(SUPABASE_URL, SERVICE_KEY);

    const authHeader = req.headers.get('Authorization') ?? '';
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: auth } = await userClient.auth.getUser();
    if (!auth?.user) return json({ error: 'Please sign in first.' }, 401);

    const { reference, school_slug } = await req.json().catch(() => ({ reference: '' }));
    if (!reference || typeof reference !== 'string') {
      return json({ error: 'A payment reference is required.' }, 400);
    }

    // Resolve the school first: it decides both the price and the keys.
    const { data: school } = school_slug
      ? await admin.from('schools').select('*').eq('slug', String(school_slug)).maybeSingle()
      : await admin
          .from('schools')
          .select('*')
          .eq('status', 'ACTIVE')
          .order('created_at')
          .limit(1)
          .maybeSingle();

    if (!school) return json({ error: 'No school is configured.' }, 400);

    const { data: state } = await admin
      .from('school_state')
      .select('current_session_id')
      .eq('school_id', school.id)
      .maybeSingle();

    const { data: session } = await admin
      .from('sessions')
      .select('id, pin_price, name')
      .eq('id', state?.current_session_id ?? '')
      .maybeSingle();

    if (!session) return json({ error: 'No admission session is configured.' }, 400);

    // The school collects its own PIN fees when it has its own keys.
    const { data: platform } = await admin
      .from('platform_settings')
      .select('paystack_secret_key')
      .eq('id', 1)
      .maybeSingle();

    const secret = String(
      school.paystack_mode === 'live'
        ? school.paystack_secret_key || platform?.paystack_secret_key || PAYSTACK_SECRET || ''
        : school.paystack_test_secret_key ||
          school.paystack_secret_key ||
          platform?.paystack_secret_key ||
          PAYSTACK_SECRET ||
          '',
    ).trim();
    if (!secret) return json({ error: 'Payment is not configured.' }, 500);

    // 1. Verify with Paystack (secret key never leaves the server).
    const verifyRes = await fetch(
      `https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`,
      { headers: { Authorization: `Bearer ${secret}` } },
    );
    const payload = await verifyRes.json();
    if (!verifyRes.ok || !payload?.status || payload?.data?.status !== 'success') {
      return json({ error: 'That payment could not be verified.' }, 400);
    }

    const paid = Number(payload.data.amount || 0) / 100;

    // 2. Expected price comes from the school's session, never the client.
    const expected = Number(session.pin_price || 0);
    if (expected <= 0) return json({ error: 'PIN sales are not enabled for this session.' }, 400);

    if (Math.abs(paid - expected) > 0.01) {
      return json(
        { error: `Payment amount mismatch: expected ₦${expected}, received ₦${paid}.` },
        400,
      );
    }

    // 3. Idempotency — one PIN per reference.
    const { data: existing } = await admin
      .from('pin_orders')
      .select('id, status, pin_id')
      .eq('reference', reference)
      .maybeSingle();

    if (existing?.pin_id) {
      return json({ error: 'This payment has already been used.' }, 409);
    }

    // 4. Issue the PIN (hash stored, code returned once).
    const code = randomCode();
    const codeHash = await hashCode(code);

    const { data: pin, error: pinError } = await admin
      .from('pins')
      .insert({
        session_id: session.id,
        code_hash: codeHash,
        code_hint: code.slice(-4),
        assigned_to: auth.user.id,
      })
      .select('id')
      .single();

    if (pinError) return json({ error: pinError.message }, 500);

    const order = {
      session_id: session.id,
      school_id: school.id,
      email: auth.user.email ?? '',
      phone: null,
      reference,
      amount: paid,
      status: 'PAID',
      pin_id: pin.id,
      paid_at: new Date().toISOString(),
    };

    const { error: orderError } = existing
      ? await admin.from('pin_orders').update(order).eq('id', existing.id)
      : await admin.from('pin_orders').insert(order);

    if (orderError) return json({ error: orderError.message }, 500);

    await admin.from('notifications').insert({
      profile_id: auth.user.id,
      title: 'Registration PIN issued',
      body: `Your PIN for ${session.name} is ready. Keep it safe — it can be used once.`,
      link: '/apply',
    });

    return json({ code, session: session.name, amount: paid });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'Unexpected error' }, 500);
  }
});
