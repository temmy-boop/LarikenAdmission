import { Link } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import { Building2, CreditCard, Layers, ShieldCheck } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Card, Spinner } from '@/components/ui';

interface Summary {
  applications: number;
  admitted: number;
  students: number;
  pins_sold: number;
  revenue: number;
}

function naira(value: number): string {
  return new Intl.NumberFormat('en-NG', {
    style: 'currency',
    currency: 'NGN',
    maximumFractionDigits: 0,
  }).format(value);
}

export default function SuperAdmin() {
  const summary = useQuery({
    queryKey: ['super', 'summary'],
    queryFn: async (): Promise<Summary> => {
      const { data, error } = await supabase.rpc('super_summary');
      if (error) throw error;
      return data as Summary;
    },
  });

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div>
        <p className="flex items-center gap-2 text-xs font-bold uppercase tracking-wide text-slate-400">
          <ShieldCheck className="h-4 w-4 text-plum" /> Software owner
        </p>
        <h1 className="mt-1 text-2xl font-black tracking-tight text-plum">Overview</h1>
        <p className="mt-1 text-sm text-slate-500">
          The whole platform at a glance.
        </p>
      </div>

      {summary.isLoading ? (
        <div className="flex items-center gap-3 text-sm text-slate-500">
          <Spinner /> Loading…
        </div>
      ) : (
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
          {[
            { label: 'Applications', value: summary.data?.applications ?? 0 },
            { label: 'Admitted', value: summary.data?.admitted ?? 0 },
            { label: 'Students', value: summary.data?.students ?? 0 },
            { label: 'PINs sold', value: summary.data?.pins_sold ?? 0 },
            { label: 'PIN revenue', value: naira(summary.data?.revenue ?? 0) },
          ].map((card) => (
            <Card key={card.label} className="min-w-0 p-3.5">
              <p className="truncate text-[10px] font-bold uppercase tracking-wide text-slate-400">
                {card.label}
              </p>
              <p className="mt-1 truncate text-xl font-black tabular-nums text-slate-900">
                {card.value}
              </p>
            </Card>
          ))}
        </div>
      )}

      <div className="grid gap-4 sm:grid-cols-3">
        {[
          {
            to: '/super/schools',
            label: 'Schools',
            text: 'Onboard schools, branding and their Paystack keys.',
            icon: Building2,
          },
          {
            to: '/super/plans',
            label: 'Plans',
            text: 'Subscription pricing and durations.',
            icon: Layers,
          },
          {
            to: '/super/settings',
            label: 'Settings',
            text: 'Owner Paystack keys and maintenance mode.',
            icon: CreditCard,
          },
        ].map((item) => (
          <Link key={item.to} to={item.to} className="block">
            <Card className="h-full cursor-pointer p-5 transition-all hover:-translate-y-0.5 hover:border-plum/30 hover:shadow-md">
              <span className="flex h-9 w-9 items-center justify-center rounded-lg bg-plum/10 text-plum">
                <item.icon className="h-4 w-4" />
              </span>
              <p className="mt-3 text-sm font-bold text-slate-900">{item.label}</p>
              <p className="mt-1 text-xs leading-relaxed text-slate-500">{item.text}</p>
            </Card>
          </Link>
        ))}
      </div>
    </div>
  );
}
