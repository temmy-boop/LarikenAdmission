import { useEffect, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { CreditCard, Save, ShieldCheck } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Badge, Button, Card, Field, Input, PasswordInput, Spinner } from '@/components/ui';
import { Flash } from '@/components/ui/Flash';

interface PaystackStatus {
  public_key: string;
  has_secret: boolean;
  updated_at: string | null;
}

export default function Settings() {
  const queryClient = useQueryClient();
  const [publicKey, setPublicKey] = useState('');
  const [secretKey, setSecretKey] = useState('');
  const [maintenanceMsg, setMaintenanceMsg] = useState('');
  const [message, setMessage] = useState<{ tone: 'success' | 'error'; text: string } | null>(null);

  const status = useQuery({
    queryKey: ['super', 'paystack'],
    queryFn: async (): Promise<PaystackStatus> => {
      const { data, error } = await supabase.rpc('super_paystack_status');
      if (error) throw error;
      return data as PaystackStatus;
    },
  });

  const maintenance = useQuery({
    queryKey: ['maintenance'],
    queryFn: async () => {
      const { data, error } = await supabase.rpc('public_maintenance_mode');
      if (error) throw error;
      return data as { on: boolean; message: string };
    },
  });

  useEffect(() => {
    if (status.data?.public_key) setPublicKey(status.data.public_key);
  }, [status.data?.public_key]);

  useEffect(() => {
    if (maintenance.data) setMaintenanceMsg(maintenance.data.message ?? '');
  }, [maintenance.data]);

  const save = useMutation({
    mutationFn: async () => {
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
        text: on
          ? 'Maintenance mode is ON — the portal is closed to everyone but you.'
          : 'Maintenance mode is OFF.',
      });
      queryClient.invalidateQueries({ queryKey: ['maintenance'] });
    },
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
  });

  return (
    <div className="mx-auto max-w-4xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">Settings</h1>
        <p className="mt-1 text-sm text-slate-500">
          Platform-wide payment collection and availability.
        </p>
      </div>

      {message && <Flash message={message} onDone={() => setMessage(null)} />}

      <Card className="space-y-5">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 className="flex items-center gap-2 text-sm font-bold text-slate-900">
            <CreditCard className="h-4 w-4 text-plum" /> Paystack (owner account)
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
          Used to collect <strong>subscription</strong> payments from schools. Each school can
          also have its own test/live keys under Schools. Secrets are stored server-side and never
          sent to the browser.
        </p>

        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Public key" htmlFor="paystack-public">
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
          While on, every page shows the notice except sign-in and this owner area. Admissions are
          paused server-side as well.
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
    </div>
  );
}
