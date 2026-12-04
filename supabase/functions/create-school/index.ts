// create-school: SUPER_ADMIN creates a school and its admin account.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY') ?? '';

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

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const userClient = createClient(SUPABASE_URL, ANON_KEY, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: auth } = await userClient.auth.getUser();
    if (!auth?.user) return json({ error: 'Please sign in first.' }, 401);

    const admin = createClient(SUPABASE_URL, SERVICE_KEY);

    const { data: profile } = await admin
      .from('profiles')
      .select('role')
      .eq('id', auth.user.id)
      .maybeSingle();
    if (profile?.role !== 'SUPER_ADMIN') return json({ error: 'Owner access only.' }, 403);

    const { name, tagline, email, password, phone, address, planId, logoUrl, primaryColor, accentColor } =
      await req.json().catch(() => ({}));

    if (!name || !email || !password) {
      return json({ error: 'School name, admin email and password are required.' }, 400);
    }
    if (String(password).length < 8) {
      return json({ error: 'Password must be at least 8 characters.' }, 400);
    }

    const { data: school, error: schoolError } = await admin
      .from('schools')
      .insert({
        name: String(name).trim(),
        tagline: tagline ?? null,
        email: String(email).trim(),
        phone: phone ?? null,
        address: address ?? null,
        logo_url: logoUrl ?? null,
        primary_color: primaryColor || '#3C0830',
        accent_color: accentColor || '#FCC410',
        plan_id: planId ?? null,
        subscription_expires_at: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString(),
      })
      .select()
      .single();

    if (schoolError) return json({ error: schoolError.message }, 400);

    const { data: created, error: userError } = await admin.auth.admin.createUser({
      email: String(email).trim(),
      password: String(password),
      email_confirm: true,
      app_metadata: { role: 'ADMIN' },
      user_metadata: { full_name: `${name} Admin` },
    });

    if (userError || !created.user) {
      await admin.from('schools').delete().eq('id', school.id);
      return json({ error: userError?.message ?? 'Could not create the admin account.' }, 400);
    }

    await admin
      .from('profiles')
      .update({ school_id: school.id })
      .eq('id', created.user.id);

    return json({ school, admin_uid: created.user.id });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'Unexpected error' }, 500);
  }
});
