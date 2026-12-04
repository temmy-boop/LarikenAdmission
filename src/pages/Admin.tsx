import { Link } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import { CheckCircle2, ClipboardList, CreditCard, Users } from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { Alert, Card } from '@/components/ui';

function Stat({
  label,
  value,
  icon: Icon,
  tone,
  to,
}: {
  label: string;
  value: number | undefined;
  icon: typeof Users;
  tone: string;
  to: string;
}) {
  return (
    <Link
      to={to}
      className="block rounded-2xl focus-visible:ring-2 focus-visible:ring-plum/40"
      aria-label={`Open ${label}`}
    >
      <Card className="cursor-pointer p-4 transition-all hover:-translate-y-0.5 hover:border-plum/30 hover:shadow-md sm:p-5">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            <p className="truncate text-[10px] font-bold uppercase tracking-wide text-slate-400 sm:text-xs">
              {label}
            </p>
            <p className="mt-1 text-2xl font-black tabular-nums text-slate-900 sm:mt-2 sm:text-3xl">
              {value === undefined ? '—' : value}
            </p>
          </div>
          <span
            className={`hidden h-10 w-10 items-center justify-center rounded-xl sm:flex ${tone}`}
          >
            <Icon className="h-5 w-5" />
          </span>
        </div>
      </Card>
    </Link>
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
        <h1 className="text-2xl font-black tracking-tight text-plum">Admissions</h1>
      </div>

      {stats.isError && (
        <Alert tone="error" title="Could not load statistics">
          Please refresh the page. If this persists, contact the administrator.
        </Alert>
      )}

      <div className="grid grid-cols-2 gap-3 sm:gap-4 lg:grid-cols-4">
        <Stat
          label="Applications"
          value={stats.data?.applications}
          icon={ClipboardList}
          tone="bg-blue-50 text-blue-600"
          to="/admin/applications"
        />
        <Stat
          label="Admitted"
          value={stats.data?.admitted}
          icon={CheckCircle2}
          tone="bg-emerald-50 text-emerald-600"
          to="/admin/applications?status=ADMITTED"
        />
        <Stat
          label="PINs sold"
          value={stats.data?.paidPins}
          icon={CreditCard}
          tone="bg-amber-50 text-amber-600"
          to="/admin/pins"
        />
        <Stat
          label="Students"
          value={stats.data?.students}
          icon={Users}
          tone="bg-slate-100 text-slate-600"
          to="/admin/reports"
        />
      </div>
    </div>
  );
}
