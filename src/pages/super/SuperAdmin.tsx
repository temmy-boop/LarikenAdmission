import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { CreditCard, KeyRound, Save, ShieldCheck } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Badge, Button, Card, Field, Input, PasswordInput, Spinner } from '@/components/ui';

interface Summary {
  applications: number;
  admitted: number;
  students: number;
  pins_sold: number;
  revenue: number;
}

interface PaystackStatus {
  public_key: string;
  has_secret: boolean;
  updated_at: string | null;
}

function naira(value: number): string {
  return new Intl.NumberFormat('en-NG', {
    style: 'currency',
    currency: 'NGN',
    maximumFractionDigits: 0,
  }).format(value);
}

export default function SuperAdmin() {
  const queryClient = useQueryClient();
  const [publicKey, setPublicKey] = useState('');
  const [secretKey, setSecretKey] = useState('');
  const [maintenanceMsg, setMaintenanceMsg] = useState('');
  const [message, setMessage] = useState<{ tone: 'success' | 'error'; text: string } | null>(null);

  const summary = useQuery({
    queryKey: ['super', 'summary'],
    queryFn: async (): Promise<Summary> => {
      const { data, error } = await supabase.rpc('super_summary');
      if (error) throw error;
      return data as Summary;
    },
  });

  const status = useQuery({
    queryKey: ['super', 'paystack'],
    queryFn: async (): Promise<PaystackStatus> => {
      const { data, error } = await supabase.rpc('super_paystack_status');
      if (error) throw error;
      return data as PaystackStatus;
    },
  });

  useEffect(() => {
    if (status.data?.public_key) setPublicKey(status.data.public_key);
  }, [status.data?.public_key]);

  const maintenance = useQuery({
    queryKey: ['maintenance'],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('public_maintenance_mode');
      if (error) throw error;
      return data as { on: boolean; message: string };
    },
  });

  useEffect(() => {
    if (maintenance.data) setMaintenanceMsg(maintenance.data.message ?? '');
  }, [maintenance.data]);

  const toggleMaintenance = useMutation({
    mutationFn: async (on: boolean) => {
      const { error } = await supabase.rpc('super_set_maintenance', {
        p_on: on,
        p_message: maintenanceMsg,
      });
      if (error) throw error;
    },
    onSuccess: (_, on) => {
      setMessage({
        tone: 'success',
        text: on ? 'Maintenance mode is ON — the portal is closed to everyone but you.' : 'Maintenance mode is OFF.',
      });
      queryClient.invalidateQueries({ queryKey: ['maintenance'] });
    },
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
  });

  const save = useMutation({    mutationFn: async () => {
      const { error } = await supabase.rpc('super_save_paystack', {
        p_public: publicKey.trim(),
        p_secret: secretKey.trim(),
      });
      if (error) throw error;
    },
    onSuccess: () => {
      setSecretKey('');
      setMessage({ tone: 'success', text: 'Payment keys updated.' });
      queryClient.invalidateQueries({ queryKey: ['super', 'paystack'] });
      queryClient.invalidateQueries({ queryKey: ['paystack-public-key'] });
    },
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
  });

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="flex items-center gap-2 text-xs font-bold uppercase tracking-wide text-slate-400">
            <ShieldCheck className="h-4 w-4 text-plum" /> Software owner
          </p>
          <h1 className="mt-1 text-2xl font-black tracking-tight text-plum">Super Admin</h1>
          <p className="mt-1 text-sm text-slate-500">
            Platform settings and payment collection for the whole portal.
          </p>
        </div>
        <Link
          to="/admin"
          className="inline-flex h-10 items-center rounded-lg border border-slate-200 bg-white px-4 text-sm font-bold text-slate-700 hover:bg-slate-50"
        >
          Open Admin portal
        </Link>
      </div>

      {message && <Alert tone={message.tone}>{message.text}</Alert>}

      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
        {[
          { label: 'Applications', value: summary.data?.applications ?? 0 },
          { label: 'Admitted', value: summary.data?.admitted ?? 0 },
          { label: 'Students', value: summary.data?.students ?? 0 },
          { label: 'PINs sold', value: summary.data?.pins_sold ?? 0 },
          { label: 'PIN revenue', value: naira(summary.data?.revenue ?? 0) },
        ].map((card) => (
          <Card key={card.label} className="p-4">
            <p className="text-[11px] font-bold uppercase tracking-wide text-slate-400">
              {card.label}
            </p>
            <p className="mt-1 text-xl font-black tabular-nums text-slate-900">{card.value}</p>
          </Card>
        ))}
      </div>

      <Card className="space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <CreditCard className="h-4 w-4 text-plum" /> Paystack
          </h2>
          {status.isLoading ? (
            <Spinner className="text-slate-400" />
          ) : status.data?.has_secret ? (
            <Badge tone="green">Secret key configured</Badge>
          ) : (
            <Badge tone="amber">No secret key yet</Badge>
          )}
        </div>

        <p className="text-xs leading-relaxed text-slate-500">
          Use live keys (<code>pk_live_…</code> and <code>sk_live_…</code>) to collect real
          payments. The secret key is stored server-side and never sent to the browser.
        </p>

        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Public key" htmlFor="paystack-public" hint="Sent to the browser for checkout.">
            <Input
              id="paystack-public"
              value={publicKey}
              placeholder="pk_live_xxxxxxxx"
              onChange={(event) => setPublicKey(event.target.value)}
            />
          </Field>

          <Field
            label="Secret key"
            htmlFor="paystack-secret"
            hint={status.data?.has_secret ? 'Leave blank to keep the current secret.' : undefined}
          >
            <PasswordInput
              id="paystack-secret"
              value={secretKey}
              placeholder={status.data?.has_secret ? '••••••••  (unchanged)' : 'sk_live_xxxxxxxx'}
              onChange={(event) => setSecretKey(event.target.value)}
            />
          </Field>
        </div>

        <div className="flex flex-wrap items-center gap-3">
          <Button onClick={() => save.mutate()} loading={save.isPending}>
            <Save className="h-4 w-4" /> Save keys
          </Button>
          {status.data?.updated_at && (
            <span className="text-xs text-slate-400">
              Last updated {new Date(status.data.updated_at).toLocaleString()}
            </span>
          )}
        </div>
      </Card>

      <Card className="space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <ShieldCheck className="h-4 w-4 text-plum" /> Maintenance mode
          </h2>
          <Badge tone={maintenance.data?.on ? 'amber' : 'green'}>
            {maintenance.data?.on ? 'ON' : 'OFF'}
          </Badge>
        </div>

        <p className="text-xs leading-relaxed text-slate-500">
          While maintenance is on, every page is replaced with a notice except the sign-in page
          and this Super Admin area. Admissions are paused as well.
        </p>

        <Field label="Message shown to visitors" htmlFor="maintenance-message">
          <Input
            id="maintenance-message"
            value={maintenanceMsg}
            placeholder="The portal is being upgraded. Please check back shortly."
            onChange={(event) => setMaintenanceMsg(event.target.value)}
          />
        </Field>

        <div className="flex flex-wrap gap-2">
          <Button
            variant={maintenance.data?.on ? 'secondary' : 'danger'}
            loading={toggleMaintenance.isPending}
            onClick={() => toggleMaintenance.mutate(!maintenance.data?.on)}
          >
            {maintenance.data?.on ? 'Turn maintenance off' : 'Turn maintenance on'}
          </Button>
          <Button
            variant="ghost"
            loading={toggleMaintenance.isPending}
            onClick={() => toggleMaintenance.mutate(Boolean(maintenance.data?.on))}
          >
            Save message
          </Button>
        </div>
      </Card>

      <Card className="space-y-3">
        <h2 className="flex items-center gap-2 text-sm font-bold text-slate-900">
          <KeyRound className="h-4 w-4 text-plum" /> Access
        </h2>
        <p className="text-sm leading-relaxed text-slate-500">
          School administrators work in the <Link to="/admin" className="font-bold text-plum">Admin</Link>{' '}
          portal. This Super Admin area is limited to the software owner and controls the payment
          keys used by the whole portal.
        </p>
      </Card>
    </div>
  );
}
