import { Navigate } from 'react-router-dom';
import { ClipboardList, CreditCard, FileSearch, GraduationCap } from 'lucide-react';
import { useProfile } from '@/auth/useProfile';
import { ROLE_LABELS, STAFF_ROLES } from '@/auth/role';
import { useCurrentSession } from '@/hooks/usePortal';
import { Alert, Badge, Card, Spinner } from '@/components/ui';

const STEPS = [
  {
    title: 'Buy a registration PIN',
    body: 'Pay the registration fee with Paystack. Your PIN arrives by email and WhatsApp.',
    icon: CreditCard,
  },
  {
    title: 'Complete your application',
    body: 'Fill the JSS 1 application form, upload your passport and submit.',
    icon: ClipboardList,
  },
  {
    title: 'Sit the entrance examination',
    body: 'Your examination number and centre are issued after submission.',
    icon: GraduationCap,
  },
  {
    title: 'Check your result',
    body: 'Results are published here and at the public result checker.',
    icon: FileSearch,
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
          <Card key={step.title} className="p-5">
            <span className="flex h-9 w-9 items-center justify-center rounded-lg bg-plum/10 text-plum">
              <step.icon className="h-5 w-5" />
            </span>
            <h2 className="mt-3 text-sm font-bold text-slate-900">{step.title}</h2>
            <p className="mt-1 text-sm leading-relaxed text-slate-500">{step.body}</p>
          </Card>
        ))}
      </div>

      <Card>
        <h2 className="text-sm font-bold text-slate-900">What happens next</h2>
        <p className="mt-2 text-sm leading-relaxed text-slate-500">
          This is the Phase 1 foundation. The application form, PIN purchase, payment
          verification, examination and result modules are being built on top of it. Your
          account, role and session are already live.
        </p>
      </Card>
    </div>
  );
}
