import { useRef, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Building2, ExternalLink, Plus, Power, Save, Upload } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Badge, Button, Card, Collapsible, Field, Input, Spinner } from '@/components/ui';
import { Flash } from '@/components/ui/Flash';

interface School {
  id: string;
  slug: string | null;
  name: string;
  tagline: string | null;
  email: string | null;
  phone: string | null;
  address: string | null;
  logo_url: string | null;
  status: string;
  plan_id: string | null;
  subscription_expires_at: string | null;
  paystack_public_key: string | null;
  paystack_test_public_key: string | null;
  paystack_mode: string;
}

interface Plan {
  id: string;
  name: string;
  price: number;
  duration_days: number;
}

export default function Schools() {
  const queryClient = useQueryClient();
  const [showCreate, setShowCreate] = useState(false);
  const [message, setMessage] = useState<{ tone: 'success' | 'error'; text: string } | null>(null);
  const logoRef = useRef<HTMLInputElement>(null);

  const [form, setForm] = useState({
    name: '',
    tagline: '',
    address: '',
    phone: '',
    email: '',
    adminEmail: '',
    password: '',
    planId: '',
  });
  const [logo, setLogo] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);

  const schools = useQuery({
    queryKey: ['super', 'schools'],
    queryFn: async (): Promise<School[]> => {
      const { data, error } = await supabase
        .from('schools')
        .select(
          'id, slug, name, tagline, email, phone, address, logo_url, status, plan_id, subscription_expires_at, paystack_public_key, paystack_test_public_key, paystack_mode',
        )
        .order('created_at');
      if (error) throw error;
      return (data ?? []) as School[];
    },
  });

  const plans = useQuery({
    queryKey: ['super', 'plans'],
    queryFn: async (): Promise<Plan[]> => {
      const { data, error } = await supabase
        .from('subscription_plans')
        .select('id, name, price, duration_days')
        .order('sort_order');
      if (error) throw error;
      return (data ?? []) as Plan[];
    },
  });

  const overview = useQuery({
    queryKey: ['super', 'overview'],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('super_schools_overview');
      if (error) throw error;
      return data as { schools: number; active: number; expired: number; revenue: number };
    },
  });

  const refresh = () => {
    queryClient.invalidateQueries({ queryKey: ['super', 'schools'] });
    queryClient.invalidateQueries({ queryKey: ['super', 'overview'] });
  };

  const toggleStatus = useMutation({
    mutationFn: async (school: School) => {
      const next = school.status === 'ACTIVE' ? 'SUSPENDED' : 'ACTIVE';
      const { error } = await supabase.rpc('super_set_school_status', {
        p_school: school.id,
        p_status: next,
      });
      if (error) throw error;
      return next;
    },
    onSuccess: (next) => {
      setMessage({ tone: 'success', text: `School ${next === 'ACTIVE' ? 'activated' : 'suspended'}.` });
      refresh();
    },
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
  });

  const saveSchool = useMutation({
    mutationFn: async ({ id, patch }: { id: string; patch: Record<string, unknown> }) => {
      const { error } = await supabase.rpc('super_save_school', { p: { id, ...patch } });
      if (error) throw error;
    },
    onSuccess: () => {
      setMessage({ tone: 'success', text: 'School updated.' });
      refresh();
    },
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
  });

  const saveKeys = useMutation({
    mutationFn: async (args: {
      id: string;
      mode: string;
      livePub: string;
      liveSecret: string;
      testPub: string;
      testSecret: string;
    }) => {
      const { error } = await supabase.rpc('super_set_school_paystack', {
        p_school: args.id,
        p_mode: args.mode,
        p_live_public: args.livePub,
        p_live_secret: args.liveSecret,
        p_test_public: args.testPub,
        p_test_secret: args.testSecret,
      });
      if (error) throw error;
    },
    onSuccess: () => setMessage({ tone: 'success', text: 'Paystack keys saved.' }),
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
  });

  async function createSchool() {
    setMessage(null);
    if (!form.name.trim() || !form.adminEmail.trim() || form.password.length < 8) {
      setMessage({ tone: 'error', text: 'Name, admin email and an 8+ character password are required.' });
      return;
    }

    setBusy(true);
    try {
      let logoUrl: string | null = null;
      if (logo) {
        const extension = logo.name.split('.').pop()?.toLowerCase() ?? 'png';
        const path = `schools/${Date.now()}-${form.name.replace(/\W+/g, '-').toLowerCase()}.${extension}`;
        const { error: uploadError } = await supabase.storage
          .from('public-assets')
          .upload(path, logo, { upsert: true });
        if (uploadError) throw uploadError;
        logoUrl = supabase.storage.from('public-assets').getPublicUrl(path).data.publicUrl;
      }

      const { data, error } = await supabase.functions.invoke('create-school', {
        body: {
          name: form.name,
          tagline: form.tagline,
          address: form.address,
          phone: form.phone,
          email: form.adminEmail,
          password: form.password,
          planId: form.planId || null,
          logoUrl,
        },
      });

      if (error) throw new Error('Could not create the school. Check the admin email is new.');
      if ((data as { error?: string })?.error) throw new Error((data as { error: string }).error);

      setMessage({ tone: 'success', text: `${form.name} created with its admin account.` });
      setForm({ name: '', tagline: '', address: '', phone: '', email: '', adminEmail: '', password: '', planId: '' });
      setLogo(null);
      setShowCreate(false);
      refresh();
    } catch (err) {
      setMessage({ tone: 'error', text: err instanceof Error ? err.message : 'Failed.' });
    } finally {
      setBusy(false);
    }
  }

  if (schools.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading schools…
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-black tracking-tight text-plum">Schools</h1>
          <p className="mt-1 text-sm text-slate-500">
            Onboard schools, set their branding and manage their subscription.
          </p>
        </div>
        <Button onClick={() => setShowCreate((value) => !value)}>
          <Plus className="h-4 w-4" /> New school
        </Button>
      </div>

      {message && <Flash message={message} onDone={() => setMessage(null)} />}

      <div className="grid gap-4 sm:grid-cols-4">
        {[
          { label: 'Schools', value: overview.data?.schools ?? 0 },
          { label: 'Active', value: overview.data?.active ?? 0 },
          { label: 'Expired', value: overview.data?.expired ?? 0 },
          {
            label: 'Revenue',
            value: new Intl.NumberFormat('en-NG', { style: 'currency', currency: 'NGN', maximumFractionDigits: 0 }).format(
              overview.data?.revenue ?? 0,
            ),
          },
        ].map((card) => (
          <Card key={card.label} className="p-4">
            <p className="text-[11px] font-bold uppercase tracking-wide text-slate-400">{card.label}</p>
            <p className="mt-1 text-xl font-black tabular-nums text-slate-900">{card.value}</p>
          </Card>
        ))}
      </div>

      {showCreate && (
        <Card className="space-y-4">
          <h2 className="text-sm font-bold text-slate-900">Set up a school</h2>

          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="School name" htmlFor="s-name">
              <Input id="s-name" value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
            </Field>
            <Field label="Tagline" htmlFor="s-tagline">
              <Input id="s-tagline" value={form.tagline} onChange={(e) => setForm({ ...form, tagline: e.target.value })} />
            </Field>
            <Field label="Address" htmlFor="s-address">
              <Input id="s-address" value={form.address} onChange={(e) => setForm({ ...form, address: e.target.value })} />
            </Field>
            <Field label="Telephone" htmlFor="s-phone">
              <Input id="s-phone" value={form.phone} onChange={(e) => setForm({ ...form, phone: e.target.value })} />
            </Field>
            <Field label="Admin email" htmlFor="s-admin">
              <Input id="s-admin" type="email" value={form.adminEmail} onChange={(e) => setForm({ ...form, adminEmail: e.target.value })} />
            </Field>
            <Field label="Admin password" htmlFor="s-pass" hint="At least 8 characters.">
              <Input id="s-pass" type="password" value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} />
            </Field>
            <Field label="Plan" htmlFor="s-plan">
              <select
                id="s-plan"
                className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
                value={form.planId}
                onChange={(e) => setForm({ ...form, planId: e.target.value })}
              >
                <option value="">No plan yet</option>
                {(plans.data ?? []).map((plan) => (
                  <option key={plan.id} value={plan.id}>
                    {plan.name} — ₦{plan.price.toLocaleString()} / {plan.duration_days}d
                  </option>
                ))}
              </select>
            </Field>
            <Field label="Logo" htmlFor="s-logo">
              <input
                id="s-logo"
                ref={logoRef}
                type="file"
                accept="image/png,image/jpeg,image/webp,image/svg+xml"
                className="hidden"
                onChange={(e) => setLogo(e.target.files?.[0] ?? null)}
              />
              <button
                type="button"
                onClick={() => logoRef.current?.click()}
                className="flex h-11 w-full items-center gap-2 rounded-lg border border-dashed border-slate-300 px-3 text-left text-sm text-slate-500"
              >
                <Upload className="h-4 w-4" /> {logo?.name ?? 'Choose a logo'}
              </button>
            </Field>
          </div>

          <Button onClick={createSchool} loading={busy}>
            Create school and admin account
          </Button>
        </Card>
      )}

      {schools.data?.map((school) => {
        const plan = (plans.data ?? []).find((p) => p.id === school.plan_id);
        const expired = school.subscription_expires_at
          ? new Date(school.subscription_expires_at) < new Date()
          : false;

        return (
          <Collapsible
            key={school.id}
            title={school.name}
            subtitle={`${school.status}${plan ? ` · ${plan.name}` : ''}${
              expired ? ' · subscription expired' : ''
            }`}
            defaultOpen={false}
          >
            <div className="space-y-4">
              <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
                <div className="flex min-w-0 items-start gap-3">
                  {school.logo_url ? (
                    <img
                      src={school.logo_url}
                      alt=""
                      className="h-11 w-11 shrink-0 rounded-lg border border-slate-100 bg-white object-contain p-1"
                    />
                  ) : (
                    <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-lg bg-slate-100 text-slate-400">
                      <Building2 className="h-6 w-6" />
                    </span>
                  )}
                  <div className="min-w-0">
                    <p className="text-sm font-bold text-slate-900">
                      {school.tagline ?? school.name}
                    </p>
                    <div className="mt-1.5 flex flex-wrap items-center gap-2">
                      <Badge tone={school.status === 'ACTIVE' ? 'green' : 'amber'}>
                        {school.status}
                      </Badge>
                      {expired && <Badge tone="amber">Subscription expired</Badge>}
                    </div>
                  </div>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  {school.slug && (
                    <a
                      href={`/?school=${encodeURIComponent(school.slug)}`}
                      target="_blank"
                      rel="noreferrer"
                      className="inline-flex h-9 items-center gap-1.5 rounded-lg border border-slate-200 bg-white px-3 text-xs font-bold text-plum transition-colors hover:bg-slate-50"
                    >
                      Open portal
                      <ExternalLink className="h-3.5 w-3.5" />
                    </a>
                  )}
                  <Button
                    variant={school.status === 'ACTIVE' ? 'danger' : 'primary'}
                    size="sm"
                    onClick={() => toggleStatus.mutate(school)}
                    loading={toggleStatus.isPending}
                  >
                    <Power className="h-3.5 w-3.5" />
                    {school.status === 'ACTIVE' ? 'Deactivate' : 'Activate'}
                  </Button>
                </div>
              </div>

              <div className="grid gap-3 rounded-xl border border-slate-100 bg-slate-50 p-4 text-xs sm:grid-cols-3">
                <div className="min-w-0">
                  <p className="text-[10px] font-bold uppercase tracking-wide text-slate-400">
                    Address
                  </p>
                  <p className="mt-1 break-words leading-relaxed text-slate-600">
                    {school.address ?? '—'}
                  </p>
                </div>
                <div className="min-w-0">
                  <p className="text-[10px] font-bold uppercase tracking-wide text-slate-400">
                    Telephone
                  </p>
                  <p className="mt-1 break-words leading-relaxed text-slate-600">
                    {school.phone ?? '—'}
                  </p>
                </div>
                <div className="min-w-0">
                  <p className="text-[10px] font-bold uppercase tracking-wide text-slate-400">
                    Email
                  </p>
                  <p className="mt-1 break-words leading-relaxed text-slate-600">
                    {school.email ?? '—'}
                  </p>
                </div>
              </div>

              <div className="grid gap-4 sm:grid-cols-2">
                <Field label="Plan" htmlFor={`plan-${school.id}`}>
                  <select
                    id={`plan-${school.id}`}
                    className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
                    value={school.plan_id ?? ''}
                    onChange={(e) => saveSchool.mutate({ id: school.id, patch: { plan_id: e.target.value || null } })}
                  >
                    <option value="">No plan</option>
                    {(plans.data ?? []).map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.name}
                      </option>
                    ))}
                  </select>
                </Field>
                <Field label="Expires" htmlFor={`exp-${school.id}`}>
                  <Input id={`exp-${school.id}`} value={school.subscription_expires_at ? new Date(school.subscription_expires_at).toLocaleDateString() : '—'} readOnly />
                </Field>
              </div>

              <SchoolKeys school={school} onSave={saveKeys.mutate} saving={saveKeys.isPending} />
            </div>
          </Collapsible>
        );
      })}
    </div>
  );
}

function SchoolKeys({
  school,
  onSave,
  saving,
}: {
  school: School;
  onSave: (args: {
    id: string;
    mode: string;
    livePub: string;
    liveSecret: string;
    testPub: string;
    testSecret: string;
  }) => void;
  saving: boolean;
}) {
  const [mode, setMode] = useState(school.paystack_mode ?? 'test');
  const [livePub, setLivePub] = useState(school.paystack_public_key ?? '');
  const [liveSecret, setLiveSecret] = useState('');
  const [testPub, setTestPub] = useState(school.paystack_test_public_key ?? '');
  const [testSecret, setTestSecret] = useState('');

  return (
    <div className="space-y-4 rounded-lg bg-slate-50 p-4">
      <div className="grid gap-4 sm:grid-cols-[180px_1fr] sm:items-end">
        <Field label="Paystack mode" htmlFor={`mode-${school.id}`}>
          <select
            id={`mode-${school.id}`}
            className="h-11 w-full rounded-lg border border-slate-200 bg-white px-3 text-sm"
            value={mode}
            onChange={(event) => setMode(event.target.value)}
          >
            <option value="test">Test keys</option>
            <option value="live">Live keys</option>
          </select>
        </Field>
        <p className="text-xs leading-relaxed text-slate-500">
          Test mode is for rehearsals. Switch to live when the school starts collecting real
          payments. Blank fields keep the existing values.
        </p>
      </div>

      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Test public key" htmlFor={`tpub-${school.id}`}>
          <Input
            id={`tpub-${school.id}`}
            value={testPub}
            placeholder="pk_test_…"
            onChange={(event) => setTestPub(event.target.value)}
          />
        </Field>
        <Field label="Test secret key" htmlFor={`tsec-${school.id}`}>
          <Input
            id={`tsec-${school.id}`}
            type="password"
            value={testSecret}
            placeholder="sk_test_…"
            onChange={(event) => setTestSecret(event.target.value)}
          />
        </Field>
        <Field label="Live public key" htmlFor={`lpub-${school.id}`}>
          <Input
            id={`lpub-${school.id}`}
            value={livePub}
            placeholder="pk_live_…"
            onChange={(event) => setLivePub(event.target.value)}
          />
        </Field>
        <Field label="Live secret key" htmlFor={`lsec-${school.id}`}>
          <Input
            id={`lsec-${school.id}`}
            type="password"
            value={liveSecret}
            placeholder="sk_live_…"
            onChange={(event) => setLiveSecret(event.target.value)}
          />
        </Field>
      </div>

      <Button
        size="sm"
        loading={saving}
        onClick={() =>
          onSave({
            id: school.id,
            mode,
            livePub,
            liveSecret,
            testPub,
            testSecret,
          })
        }
      >
        <Save className="h-3.5 w-3.5" /> Save keys
      </Button>
    </div>
  );
}
