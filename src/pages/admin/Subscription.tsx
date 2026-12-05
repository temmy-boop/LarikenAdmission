import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import PaystackPop from '@paystack/inline-js';
import { CheckCircle2, CreditCard } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { useAuth } from '@/auth/context';
import { Alert, Badge, Button, Card, Spinner } from '@/components/ui';
import { Flash } from '@/components/ui/Flash';

interface Plan {
  id: string;
  name: string;
  price: number;
  duration_days: number;
  features: string[];
}

interface Subscription {
  school_id: string;
  school_name: string;
  status: string;
  expires_at: string | null;
  plan: Plan | null;
  plans: Plan[];
}

function naira(value: number): string {
  return new Intl.NumberFormat('en-NG', {
    style: 'currency',
    currency: 'NGN',
    maximumFractionDigits: 0,
  }).format(value);
}

export default function Subscription() {
  const queryClient = useQueryClient();
  const { session } = useAuth();
  const [busyPlan, setBusyPlan] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: 'success' | 'error'; text: string } | null>(null);

  const data = useQuery({
    queryKey: ['admin', 'subscription'],
    queryFn: async (): Promise<Subscription | null> => {
      const { data: row, error } = await supabase.rpc('my_subscription');
      if (error) throw error;
      return (row as Subscription | null) ?? null;
    },
  });

  const ownerKey = useQuery({
    queryKey: ['owner-paystack-public'],
    queryFn: async () => {
      const { data: key, error } = await supabase.rpc('owner_paystack_public_key');
      if (error) throw error;
      return String(key || '');
    },
  });

  const pay = useMutation({
    mutationFn: async ({ plan, reference }: { plan: Plan; reference: string }) => {
      const { data: result, error } = await supabase.functions.invoke('verify-subscription-payment', {
        body: { reference, planId: plan.id },
      });
      if (error) throw new Error('Payment could not be verified. Contact the owner if you were debited.');
      if ((result as { error?: string })?.error) throw new Error((result as { error: string }).error);
      return result as { expires_at: string };
    },
    onSuccess: () => {
      setMessage({ tone: 'success', text: 'Subscription renewed. Thank you.' });
      queryClient.invalidateQueries({ queryKey: ['admin', 'subscription'] });
    },
    onError: (err: Error) => setMessage({ tone: 'error', text: err.message }),
    onSettled: () => setBusyPlan(null),
  });

  function startPayment(plan: Plan) {
    setMessage(null);
    const key = ownerKey.data;
    if (!key) {
      setMessage({ tone: 'error', text: 'The owner has not configured payment keys yet.' });
      return;
    }

    setBusyPlan(plan.id);
    const reference = `SUB-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    const popup = new PaystackPop();

    popup.newTransaction({
      key,
      email: session?.user.email ?? '',
      amount: Math.round(Number(plan.price) * 100),
      reference,
      onSuccess: (transaction: { reference: string }) => {
        pay.mutate({ plan, reference: transaction.reference });
      },
      onCancel: () => {
        setBusyPlan(null);
        setMessage({ tone: 'error', text: 'Payment cancelled.' });
      },
    });
  }

  if (data.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading subscription…
      </div>
    );
  }

  if (!data.data) {
    return (
      <Alert tone="warning" title="No school linked">
        This account is not linked to a school. Ask the software owner to set it up.
      </Alert>
    );
  }

  const sub = data.data;
  const expired = sub.expires_at ? new Date(sub.expires_at) < new Date() : true;

  return (
    <div className="mx-auto max-w-4xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">Subscription</h1>
        <p className="mt-1 text-sm text-slate-500">{sub.school_name}</p>
      </div>

      {message && <Flash message={message} onDone={() => setMessage(null)} />}

      <Card className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <p className="text-xs font-bold uppercase tracking-wide text-slate-400">Current plan</p>
          <p className="mt-1 text-lg font-black text-slate-900">{sub.plan?.name ?? 'None'}</p>
          <p className="text-sm text-slate-500">
            {sub.expires_at
              ? `${expired ? 'Expired' : 'Renews'} ${new Date(sub.expires_at).toLocaleDateString()}`
              : 'No expiry set'}
          </p>
        </div>
        <Badge tone={sub.status === 'ACTIVE' && !expired ? 'green' : 'amber'}>
          {sub.status === 'ACTIVE' && !expired ? 'ACTIVE' : expired ? 'EXPIRED' : 'SUSPENDED'}
        </Badge>
      </Card>

      <div className="grid gap-4 sm:grid-cols-3">
        {sub.plans.map((plan) => (
          <Card key={plan.id} className="flex flex-col gap-3">
            <div>
              <p className="text-sm font-bold text-slate-900">{plan.name}</p>
              <p className="mt-1 text-2xl font-black text-plum">{naira(plan.price)}</p>
              <p className="text-xs text-slate-400">per {plan.duration_days} days</p>
            </div>
            <ul className="flex-1 space-y-1 text-xs text-slate-500">
              {(plan.features ?? []).map((feature) => (
                <li key={feature} className="flex items-start gap-1.5">
                  <CheckCircle2 className="mt-0.5 h-3 w-3 shrink-0 text-emerald-500" />
                  {feature}
                </li>
              ))}
            </ul>
            <Button
              onClick={() => startPayment(plan)}
              loading={busyPlan === plan.id}
              disabled={Boolean(busyPlan)}
            >
              <CreditCard className="h-4 w-4" /> Pay {naira(plan.price)}
            </Button>
          </Card>
        ))}
      </div>

      <p className="text-xs text-slate-400">
        Payments go to the software owner. Your subscription extends from the current expiry date.
      </p>
    </div>
  );
}
