import { Link, Navigate } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import {
  ArrowRight,
  Briefcase,
  CalendarClock,
  ClipboardCheck,
  ClipboardList,
  CreditCard,
  FileSearch,
  FileText,
  GraduationCap,
  KeyRound,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { useProfile } from '@/auth/useProfile';
import { useAuth } from '@/auth/context';
import { ROLE_LABELS, STAFF_ROLES } from '@/auth/role';
import { useCurrentSession } from '@/hooks/usePortal';
import { supabase } from '@/lib/supabase';
import { Alert, Badge, Card, Spinner } from '@/components/ui';

interface ApplicationSummary {
  id: string;
  application_no: string;
  surname: string;
  first_name: string;
  status: string;
  proposed_class: string;
  exam_no: string | null;
  submitted_at: string;
}

interface DashboardCard {
  title: string;
  body: string;
  icon: LucideIcon;
  to: string;
}

interface JobApplication {
  id: string;
  full_name: string;
  job_title: string;
  department: string | null;
  employment_type: string;
  status: string;
  created_at: string;
  interview_at: string | null;
  interview_location: string | null;
  interview_notes: string | null;
  tests: number;
  attempt: {
    status: string;
    score: number | null;
    total: number | null;
    submitted_at: string | null;
  } | null;
}

interface MyResult {
  application_no: string;
  exam_no: string | null;
  class: string;
  scores: { subject: string; score: number; max: number }[];
  total: number | null;
  cutoff: number | null;
  outcome: string;
}

const JOB_STATUS_LABELS: Record<string, string> = {
  INVITED: 'Invited',
  TESTED: 'Test completed',
  SHORTLISTED: 'Shortlisted',
  INTERVIEW: 'Interview stage',
  OFFERED: 'Offer made',
  HIRED: 'Hired',
  REJECTED: 'Not successful',
};

function jobStatusTone(status: string): 'green' | 'amber' | 'blue' {
  if (status === 'HIRED' || status === 'OFFERED') return 'green';
  if (status === 'REJECTED') return 'amber';
  return 'blue';
}

const STATUS_LABELS: Record<string, string> = {
  SUBMITTED: 'Submitted',
  UNDER_REVIEW: 'Under review',
  APPROVED: 'Approved',
  ADMITTED: 'Admitted',
  REJECTED: 'Not successful',
  NOT_ADMITTED: 'Not admitted',
};

function statusLabel(status: string): string {
  return STATUS_LABELS[status] ?? status.replace('_', ' ').toLowerCase();
}

function statusTone(status: string): 'green' | 'amber' | 'blue' {
  if (status === 'ADMITTED' || status === 'APPROVED') return 'green';
  if (status === 'REJECTED' || status === 'NOT_ADMITTED') return 'amber';
  return 'blue';
}

const START_STEPS: DashboardCard[] = [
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
  const { session } = useAuth();
  const { portal, session: currentSession } = useCurrentSession();

  const apps = useQuery({
    queryKey: ['dashboard-applications', session?.user.id],
    enabled: Boolean(session?.user.id),
    queryFn: async (): Promise<ApplicationSummary[]> => {
      const { data, error } = await supabase
        .from('applications')
        .select('id, application_no, surname, first_name, status, proposed_class, exam_no, submitted_at')
        .order('submitted_at', { ascending: false })
        .limit(1);
      if (error) throw error;
      return (data ?? []) as ApplicationSummary[];
    },
  });

  const pinStatus = useQuery({
    queryKey: ['dashboard-pin-status', session?.user.id],
    enabled: Boolean(session?.user.id),
    queryFn: async (): Promise<{ has_unused_pin: boolean }> => {
      const { data, error } = await supabase.rpc('my_pin_status');
      if (error) throw error;
      return (data ?? { has_unused_pin: false }) as { has_unused_pin: boolean };
    },
  });

  const jobApps = useQuery({
    queryKey: ['dashboard-jobs', session?.user.id],
    enabled: Boolean(session?.user.id),
    queryFn: async (): Promise<JobApplication[]> => {
      const { data, error } = await supabase.rpc('my_job_applications');
      if (error) throw error;
      return (data ?? []) as JobApplication[];
    },
  });

  const myResult = useQuery({
    queryKey: ['dashboard-result', session?.user.id],
    enabled: Boolean(session?.user.id),
    queryFn: async (): Promise<MyResult | null> => {
      const { data, error } = await supabase.rpc('my_result');
      if (error) throw error;
      return (data ?? null) as MyResult | null;
    },
  });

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

  if (jobApps.isLoading) {
    return (
      <div className="flex items-center gap-3 text-sm text-slate-500">
        <Spinner /> Loading your dashboard…
      </div>
    );
  }

  const jobApplication = jobApps.data?.[0] ?? null;

  if (jobApplication) {
    const attempt = jobApplication.attempt;
    const stage = JOB_STATUS_LABELS[jobApplication.status] ?? jobApplication.status;
    const greetingName = jobApplication.full_name || profile.data?.full_name;
    const testBody =
      attempt?.status === 'SUBMITTED'
        ? `You scored ${attempt.score ?? 0} / ${attempt.total ?? 0}. You can review your paper.`
        : jobApplication.tests > 0
          ? 'Your test is ready. Open it to begin.'
          : 'The school has not published a test for this vacancy yet.';

    return (
      <div className="mx-auto max-w-4xl space-y-6">
        <div>
          <h1 className="text-2xl font-black tracking-tight text-plum">
            Welcome{greetingName ? `, ${greetingName}` : ''}
          </h1>
          <p className="mt-1 flex flex-wrap items-center gap-2 text-sm text-slate-500">
            {role ? ROLE_LABELS[role] : 'Applicant'}
            <Badge tone="blue">Job applicant</Badge>
            <Badge tone={jobStatusTone(jobApplication.status)}>{stage}</Badge>
          </p>
        </div>

        <Card className="space-y-2">
          <p className="text-xs font-bold uppercase tracking-wide text-slate-400">
            Your application
          </p>
          <h2 className="text-lg font-black text-slate-900">{jobApplication.job_title}</h2>
          <p className="text-sm text-slate-500">
            {jobApplication.department ?? '—'} · {jobApplication.employment_type}
          </p>
          <p className="text-sm text-slate-500">
            Current stage: <strong className="text-slate-900">{stage}</strong>
          </p>
          <p className="text-xs text-slate-400">
            Invited {new Date(jobApplication.created_at).toLocaleDateString()}
          </p>
        </Card>

        {jobApplication.interview_at && (
          <Card className="space-y-1.5 border-plum/30">
            <p className="flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide text-plum">
              <CalendarClock className="h-4 w-4" /> Interview scheduled
            </p>
            <p className="text-sm font-black text-slate-900">
              {new Date(jobApplication.interview_at).toLocaleString([], {
                dateStyle: 'full',
                timeStyle: 'short',
              })}
            </p>
            {jobApplication.interview_location && (
              <p className="text-sm text-slate-600">{jobApplication.interview_location}</p>
            )}
            {jobApplication.interview_notes && (
              <p className="text-sm leading-relaxed text-slate-500">
                {jobApplication.interview_notes}
              </p>
            )}
          </Card>
        )}

        <div className="grid gap-4 sm:grid-cols-2">
          <Link to="/exam" className="group block">
            <Card className="h-full p-5 transition-colors group-hover:border-plum/40 group-hover:bg-plum/5">
              <div className="flex items-start justify-between gap-3">
                <span className="flex h-9 w-9 items-center justify-center rounded-lg bg-plum/10 text-plum">
                  <ClipboardCheck className="h-5 w-5" />
                </span>
                <ArrowRight className="mt-1 h-4 w-4 shrink-0 text-slate-300 transition-colors group-hover:text-plum" />
              </div>
              <h2 className="mt-3 text-sm font-bold text-slate-900 group-hover:text-plum">
                Entrance test
              </h2>
              <p className="mt-1 text-sm leading-relaxed text-slate-500">{testBody}</p>
            </Card>
          </Link>

          <Card className="p-5">
            <span className="flex h-9 w-9 items-center justify-center rounded-lg bg-plum/10 text-plum">
              <Briefcase className="h-5 w-5" />
            </span>
            <h2 className="mt-3 text-sm font-bold text-slate-900">Need help?</h2>
            <p className="mt-1 text-sm leading-relaxed text-slate-500">
              Contact the school's HR office quoting the role you applied for.
            </p>
          </Card>
        </div>
      </div>
    );
  }

  const application = apps.data?.[0] ?? null;
  const greetingName = application
    ? [application.first_name, application.surname].filter(Boolean).join(' ')
    : profile.data?.full_name;
  const hasPin = Boolean(pinStatus.data?.has_unused_pin);
  const resultBody = myResult.data
    ? 'Your result is published. Open the public copy to view the breakdown.'
    : 'Your result appears here once the school publishes it.';

  const steps: DashboardCard[] = application
    ? [
        {
          title: 'Application status',
          body: `${statusLabel(application.status)} · ${application.proposed_class} · ${application.application_no}. Tap to track your admission progress.`,
          icon: ClipboardList,
          to: '/progress',
        },
        {
          title: 'Examination slip',
          body: application.exam_no
            ? `Exam number ${application.exam_no}. Print your slip and centre details.`
            : 'Your slip is available here once an examination number is issued.',
          icon: FileText,
          to: `/slip/${encodeURIComponent(application.application_no)}`,
        },
        {
          title: 'Sit the entrance examination',
          body: 'Take your computer-based papers and see your score.',
          icon: GraduationCap,
          to: '/exam',
        },
        {
          title: 'Check your result',
          body: resultBody,
          icon: FileSearch,
          to: '/results',
        },
      ]
    : hasPin
      ? [
          {
            title: 'Continue your application',
            body: 'Your registration PIN is ready. Enter it to complete and submit the application form.',
            icon: KeyRound,
            to: '/apply',
          },
          {
            title: 'Application status',
            body: 'Not submitted yet. Finish the form to start the admission process.',
            icon: ClipboardList,
            to: '/progress',
          },
          {
            title: 'Sit the entrance examination',
            body: 'Your papers appear here after you submit your application.',
            icon: GraduationCap,
            to: '/exam',
          },
          {
            title: 'Check your result',
            body: resultBody,
            icon: FileSearch,
            to: '/results',
          },
        ]
      : START_STEPS;

  const loading = apps.isLoading || pinStatus.isLoading || myResult.isLoading;

  return (
    <div className="mx-auto max-w-4xl space-y-6">
      <div>
        <h1 className="text-2xl font-black tracking-tight text-plum">
          Welcome{greetingName ? `, ${greetingName}` : ''}
        </h1>
        <p className="mt-1 flex flex-wrap items-center gap-2 text-sm text-slate-500">
          {role ? ROLE_LABELS[role] : 'Applicant'}
          {currentSession.data && <Badge tone="blue">Session {currentSession.data.name}</Badge>}
          {application && (
            <Badge tone={statusTone(application.status)}>{statusLabel(application.status)}</Badge>
          )}
          {!application && hasPin && <Badge tone="green">PIN ready</Badge>}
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

      {myResult.data && (
        <Card className="space-y-4">
          <div className="flex flex-wrap items-start justify-between gap-3">
            <div>
              <p className="text-xs font-bold uppercase tracking-wide text-slate-400">
                Your result
              </p>
              <h2 className="mt-1 text-lg font-black text-slate-900">
                {myResult.data.class} ·{' '}
                {myResult.data.exam_no ?? myResult.data.application_no}
              </h2>
            </div>
            <Badge tone={myResult.data.outcome === 'SUCCESSFUL' ? 'green' : 'amber'}>
              {myResult.data.outcome.replace('_', ' ')}
            </Badge>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead className="bg-slate-50 text-xs uppercase tracking-wide text-slate-400">
                <tr>
                  <th className="px-3 py-2 text-left font-bold">Subject</th>
                  <th className="px-3 py-2 text-right font-bold">Score</th>
                  <th className="px-3 py-2 text-right font-bold">Out of</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {myResult.data.scores.map((row) => (
                  <tr key={row.subject}>
                    <td className="px-3 py-2 text-slate-700">{row.subject}</td>
                    <td className="px-3 py-2 text-right font-bold tabular-nums">{row.score}</td>
                    <td className="px-3 py-2 text-right tabular-nums text-slate-400">{row.max}</td>
                  </tr>
                ))}
              </tbody>
              <tfoot>
                <tr className="border-t-2 border-slate-200">
                  <td className="px-3 py-2 font-bold text-slate-900">Total</td>
                  <td className="px-3 py-2 text-right font-black tabular-nums text-plum">
                    {myResult.data.total ?? '—'}
                  </td>
                  <td className="px-3 py-2 text-right text-xs text-slate-400">
                    cut-off {myResult.data.cutoff ?? '—'}
                  </td>
                </tr>
              </tfoot>
            </table>
          </div>
        </Card>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        {loading ? (
          <Card className="flex items-center gap-3 p-5 text-sm text-slate-500 sm:col-span-2">
            <Spinner /> Loading your dashboard…
          </Card>
        ) : (
          steps.map((step) => (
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
          ))
        )}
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
