import { useQuery } from '@tanstack/react-query';
import { CheckCircle2, ClipboardList, CreditCard, Users } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Card, Spinner } from '@/components/ui';

function Stat({
  label,
  value,
  icon: Icon,
  tone,
}: {
  label: string;
  value: number | undefined;
  icon: typeof Users;
  tone: string;
}) {
  return (
    <Card className="p-5">
      <div className="flex items-start justify-between">
        <div>
          <p className="text-xs font-bold uppercase tracking-wide text-slate-400">{label}</p>
          <p className="mt-2 text-3xl font-black tabular-nums text-slate-900">
            {value === undefined ? '—' : value}
          </p>
        </div>
        <span className={`flex h-10 w-10 items-center justify-center rounded-xl ${tone}`}>
          <Icon className="h-5 w-5" />
        </span>
      </div>
    </Card>
  );
}

export default function Admin() {
  const stats = useQuery({
    queryKey: ['admin', 'stats'],
    queryFn: async () => {
      const [applications, admitted, paidPins, students] = await Promise.all([
        supabase.from('applications').select('*', { count: 'exact', head: true }),
        supabase
          .from('applications')
          .select('*', { count: 'exact', head: true })
          .eq('status', 'ADMITTED'),
        supabase
          .from('pin_orders')
          .select('*', { count: 'exact', head: true })
          .eq('status', 'PAID'),
        supabase.from('students').select('*', { count: 'exact', head: true }),
      ]);

      const firstError = applications.error ?? admitted.error ?? paidPins.error ?? students.error;
      if (firstError) throw firstError;

      return {
        applications: applications.count ?? 0,
        admitted: admitted.count ?? 0,
        paidPins: paidPins.count ?? 0,
        students: students.count ?? 0,
      };
    },
  });

  return (
    <div className="mx-auto max-w-5xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-navy">Admissions</h1>
        <p className="mt-1 text-sm text-slate-500">
          Live totals from Supabase. Row visibility is enforced by RLS, not by this page.
        </p>
      </div>

      {stats.isError && (
        <Alert tone="error" title="Could not load statistics">
          Run the migrations in <code>supabase/migrations</code> first, then reload. Details:{' '}
          {(stats.error as Error).message}
        </Alert>
      )}

      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Stat
          label="Applications"
          value={stats.data?.applications}
          icon={ClipboardList}
          tone="bg-blue-50 text-blue-600"
        />
        <Stat
          label="Admitted"
          value={stats.data?.admitted}
          icon={CheckCircle2}
          tone="bg-emerald-50 text-emerald-600"
        />
        <Stat
          label="PINs sold"
          value={stats.data?.paidPins}
          icon={CreditCard}
          tone="bg-amber-50 text-amber-600"
        />
        <Stat
          label="Students"
          value={stats.data?.students}
          icon={Users}
          tone="bg-slate-100 text-slate-600"
        />
      </div>

      <Card>
        <div className="flex items-center gap-3">
          <h2 className="text-sm font-bold text-slate-900">Next module</h2>
          {stats.isFetching && <Spinner className="text-slate-400" />}
        </div>
        <p className="mt-2 text-sm leading-relaxed text-slate-500">
          Phase 2 adds session management, PIN batches and the public application wizard.
          Until then this dashboard is the read-only proof that auth, roles and RLS are wired
          correctly.
        </p>
      </Card>
    </div>
  );
}
