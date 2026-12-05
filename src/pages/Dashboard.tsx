import { Link, Navigate } from 'react-router-dom';
import { ArrowRight, ClipboardList, CreditCard, FileSearch, GraduationCap } from 'lucide-react';
import { useProfile } from '@/auth/useProfile';
import { ROLE_LABELS, STAFF_ROLES } from '@/auth/role';
import { useCurrentSession } from '@/hooks/usePortal';
import { Alert, Badge, Card, Spinner } from '@/components/ui';

const STEPS = [
  {
    title: 'Buy a registration PIN',
    body: 'Pay the registration fee with Paystack. Your PIN arrives by email and WhatsApp.',
    icon: CreditCard,
    to: '/apply',
  },
  {
    title: 'Complete your application',
    body: 'Fill the JSS 1 application form, upload your passport and submit.',
    icon: ClipboardList,
    to: '/apply',
  },
  {
    title: 'Sit the entrance examination',
    body: 'Your examination number and centre are issued after submission.',
    icon: GraduationCap,
    to: '/exam',
  },
  {
    title: 'Check your result',
    body: 'Results are published here and at the public result checker.',
    icon: FileSearch,
    to: '/results',
  },
];

export default function Dashboard() {
  const profile = useProfile();
  const { portal, session } = useCurrentSession();

  if (profile.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading your account…
      </div>
    );
  }

  const role = profile.data?.role;

  // Staff belong in the console, not the applicant dashboard.
  if (role && STAFF_ROLES.includes(role)) {
    return <Navigate to="/admin" replace />;
  }

  return (
    <div className="mx-auto max-w-4xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">
          Welcome{profile.data?.full_name ? `, ${profile.data.full_name}` : ''}
        </h1>
        <p className="mt-1 flex items-center gap-2 text-sm text-slate-500">
          {role ? ROLE_LABELS[role] : 'Applicant'}
          {session.data && <Badge tone="blue">Session {session.data.name}</Badge>}
        </p>
      </div>

      {!profile.data && (
        <Alert tone="warning" title="Profile not found">
          Your account exists but no profile row was created. Ask an administrator to run the
          profile trigger, or contact support.
        </Alert>
      )}

      {portal.data && !portal.data.admissions_open && (
        <Alert tone="info" title="Admissions are currently closed">
          You can still sign in, but new applications and payments are paused until the school
          reopens the portal.
        </Alert>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        {STEPS.map((step) => (
          <Link key={step.title} to={step.to} className="group block">
            <Card className="h-full p-5 transition-colors group-hover:border-plum/40 group-hover:bg-plum/5">
              <div className="flex items-start justify-between gap-3">
                <span className="flex h-9 w-9 items-center justify-center rounded-lg bg-plum/10 text-plum">
                  <step.icon className="h-5 w-5" />
                </span>
                <ArrowRight className="mt-1 h-4 w-4 shrink-0 text-slate-300 transition-colors group-hover:text-plum" />
              </div>
              <h2 className="mt-3 text-sm font-bold text-slate-900 group-hover:text-plum">
                {step.title}
              </h2>
              <p className="mt-1 text-sm leading-relaxed text-slate-500">{step.body}</p>
            </Card>
          </Link>
        ))}
      </div>

      <Card>
        <h2 className="text-sm font-bold text-slate-900">Need help?</h2>
        <p className="mt-2 text-sm leading-relaxed text-slate-500">
          If you have a question about your application, contact the admissions office quoting
          your application number.
        </p>
      </Card>
    </div>
  );
}
