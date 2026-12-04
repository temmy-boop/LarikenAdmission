import { Link, useSearchParams } from 'react-router-dom';
import { ArrowRight, LockKeyhole } from 'lucide-react';
import { Badge, Card } from '@/components/ui';
import { ThemeToggle } from '@/components/ui/ThemeToggle';
import { useCurrentSession, useSchoolContext, useSettings } from '@/hooks/usePortal';

function formatNaira(value: number): string {
  return new Intl.NumberFormat('en-NG', {
    style: 'currency',
    currency: 'NGN',
    maximumFractionDigits: 0,
  }).format(value);
}

export default function Landing() {
  const settings = useSettings();
  const { portal, session } = useCurrentSession();
  const [params] = useSearchParams();
  const slug = params.get('school');
  const context = useSchoolContext(slug);

  const school = settings.data;
  const brand = context.data;
  const schoolName = brand?.name ?? school?.school_name ?? 'Lariken International College';
  const tagline = brand?.tagline ?? 'Cambridge International School';
  const logoUrl = brand?.logo_url ?? '/brand/crest.png';
  const admissionsOpen = Boolean(portal.data?.admissions_open) && session.data?.status === 'OPEN';

  return (
    <div className="min-h-screen bg-slate-50">
      <header className="border-b border-slate-200 bg-white">
        <div className="mx-auto flex h-16 max-w-5xl items-center justify-between gap-3 px-4 sm:px-6">
          <Link to="/" className="flex min-w-0 items-center gap-2 sm:gap-3">
            <img
              src={logoUrl}
              alt=""
              className="h-9 w-9 shrink-0 object-contain sm:h-10 sm:w-10"
            />
            <div className="min-w-0">
              <p className="truncate text-[13px] font-bold leading-tight text-plum sm:text-sm">
                {schoolName}
              </p>
              <p className="truncate text-[10px] font-semibold uppercase tracking-wide text-slate-400 sm:text-[11px]">
                {tagline}
              </p>
            </div>
          </Link>
          <div className="flex shrink-0 items-center gap-2 sm:gap-3">
            <ThemeToggle className="h-8 w-8 sm:h-9 sm:w-9" />
            <Link
              to="/login"
              className="whitespace-nowrap rounded-lg border border-slate-200 px-3 py-1.5 text-xs font-semibold text-plum hover:bg-slate-50 sm:border-0 sm:px-0 sm:py-0 sm:text-sm sm:hover:bg-transparent sm:hover:underline"
            >
              <span className="hidden sm:inline">Staff sign in</span>
              <span className="sm:hidden">Sign in</span>
            </Link>
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-5xl px-4 py-8 sm:px-6 sm:py-12 lg:py-20">
        <div className="grid gap-10 lg:grid-cols-[1.15fr_0.85fr] lg:items-center">
          <div>
            <Badge tone={admissionsOpen ? 'green' : 'amber'}>
              {admissionsOpen ? 'Admissions open' : 'Admissions closed'}
            </Badge>

            <h1 className="mt-5 text-3xl font-black leading-tight tracking-tight text-plum sm:text-5xl">
              Apply to {school?.short_name ?? 'Lariken College'}
            </h1>

            <p className="mt-4 max-w-xl text-base leading-relaxed text-slate-600">
              Create an application, pay the registration fee securely, sit the entrance
              examination and track your admission status — all in one place.
            </p>

            <div className="mt-8 flex flex-wrap items-center gap-3">
              <Link
                to="/apply"
                className="inline-flex h-12 items-center gap-2 rounded-lg bg-plum px-6 text-sm font-bold text-white shadow-sm transition-colors hover:bg-plum-light"
              >
                Start an application
                <ArrowRight className="h-4 w-4" />
              </Link>
              <Link
                to="/results"
                className="inline-flex h-12 items-center gap-2 rounded-lg border border-slate-200 bg-white px-6 text-sm font-bold text-slate-700 shadow-sm transition-colors hover:bg-slate-50"
              >
                Check my result
              </Link>
            </div>

            <p className="mt-4 flex items-center gap-2 text-xs text-slate-400">
              <LockKeyhole className="h-3.5 w-3.5" />
              Candidate results require your examination number and date of birth.
            </p>
          </div>

          <Card>
            <p className="text-xs font-bold uppercase tracking-wide text-slate-400">
              {session.data ? `Session ${session.data.name}` : 'Current session'}
            </p>

            <dl className="mt-4 space-y-4">
              <div className="flex items-baseline justify-between gap-4 border-b border-slate-100 pb-3">
                <dt className="text-sm text-slate-500">Registration PIN</dt>
                <dd className="text-lg font-black text-plum">
                  {session.data ? formatNaira(session.data.pin_price) : '—'}
                </dd>
              </div>
              <div className="flex items-baseline justify-between gap-4 border-b border-slate-100 pb-3">
                <dt className="text-sm text-slate-500">Application fee</dt>
                <dd className="text-sm font-bold text-slate-700">
                  {session.data
                    ? session.data.application_fee === 0
                      ? 'Included in PIN'
                      : formatNaira(session.data.application_fee)
                    : '—'}
                </dd>
              </div>
              <div className="flex items-baseline justify-between gap-4">
                <dt className="text-sm text-slate-500">Entrance exam</dt>
                <dd className="text-sm font-bold text-slate-700">
                  {session.data?.exam_date ?? 'To be announced'}
                </dd>
              </div>
            </dl>

            <p className="mt-6 rounded-lg bg-slate-50 px-3 py-2 text-xs leading-relaxed text-slate-500">
              Applications open in the portal. Payment is handled by Paystack; no card details
              are stored by the school.
            </p>
          </Card>
        </div>
      </main>

      <footer className="border-t border-slate-200 bg-white">
        <div className="mx-auto max-w-5xl px-4 py-8 sm:px-6">
          <div className="flex flex-col items-center gap-6 text-center sm:flex-row sm:items-start sm:justify-between sm:text-left">
            <div className="flex flex-col items-center gap-2 text-center sm:flex-row sm:items-start sm:text-left">
              <img src={logoUrl} alt="" className="h-9 w-9 shrink-0 object-contain" />
              <div className="min-w-0">
                <p className="text-sm font-bold text-plum">{schoolName}</p>
                <p className="mt-1 text-xs text-slate-500">{tagline}</p>
              </div>
            </div>

            <div className="grid w-full gap-5 text-xs text-slate-500 sm:w-auto sm:grid-cols-2 sm:gap-10 sm:text-left">
              <div className="mx-auto max-w-xs sm:mx-0">
                <p className="text-[10px] font-bold uppercase tracking-[0.14em] text-slate-400">
                  Visit
                </p>
                <p className="mt-1 leading-relaxed">
                  {school?.address ??
                    'Harmony Gold Estate, Opp. Olonde Estate, Ologuneru, Ibadan, Oyo State.'}
                </p>
              </div>
              <div className="mx-auto max-w-xs sm:mx-0">
                <p className="text-[10px] font-bold uppercase tracking-[0.14em] text-slate-400">
                  Contact
                </p>
                <p className="mt-1 leading-relaxed">
                  {school?.phone ?? '08034015600, 07066063262, 09060003940'}
                </p>
                <p className="mt-1 break-all">
                  {school?.email ?? 'internationalexams@larikencollege.com'}
                </p>
              </div>
            </div>
          </div>

          <div className="mt-6 space-y-1 border-t border-slate-100 pt-4 text-center text-[11px] text-slate-400">
            <p>Admissions portal</p>
            <p>© {new Date().getFullYear()} {schoolName}.</p>
            <p>All rights reserved.</p>
          </div>
        </div>
      </footer>
    </div>
  );
}
