import { Link, NavLink, Outlet, useNavigate } from 'react-router-dom';
import {
  LayoutDashboard,
  LogOut,
  ShieldCheck,
  FileText,
  ClipboardList,
  ClipboardCheck,
  KeyRound,
  CalendarDays,
  History,
  MapPin,
  BarChart3,
  MessageSquare,
  CreditCard,
  type LucideIcon,
} from 'lucide-react';
import { supabase } from '@/lib/supabase';
import { useAuth } from '@/auth/context';
import { useProfile } from '@/auth/useProfile';
import { ADMIN_ROLES, CANDIDATE_ROLES, ROLE_LABELS, STAFF_ROLES } from '@/auth/role';
import { useSettings } from '@/hooks/usePortal';
import { Badge, Spinner } from '@/components/ui';
import { ThemeToggle } from '@/components/ui/ThemeToggle';
import { cn } from '@/lib/cn';
import type { UserRole } from '@/types/database';

interface NavItem {
  to: string;
  label: string;
  icon: LucideIcon;
  roles: readonly UserRole[] | null;
}

const NAV_GROUPS: { title?: string; items: NavItem[] }[] = [
  {
    items: [
      { to: '/dashboard', label: 'Dashboard', icon: LayoutDashboard, roles: CANDIDATE_ROLES },
      { to: '/progress', label: 'My application', icon: FileText, roles: ['APPLICANT'] },
      { to: '/admin', label: 'Admin', icon: ShieldCheck, roles: STAFF_ROLES },
    ],
  },
  {
    title: 'Admissions',
    items: [
      { to: '/admin/applications', label: 'Applications', icon: ClipboardList, roles: STAFF_ROLES },
      { to: '/admin/pins', label: 'PINs', icon: KeyRound, roles: ADMIN_ROLES },
      { to: '/admin/sessions', label: 'Sessions', icon: CalendarDays, roles: ADMIN_ROLES },
      { to: '/admin/centres', label: 'Exam centres', icon: MapPin, roles: STAFF_ROLES },
    ],
  },
  {
    title: 'Examinations',
    items: [
      { to: '/admin/exams', label: 'Examinations', icon: ClipboardCheck, roles: STAFF_ROLES },
      { to: '/admin/sittings', label: 'Sittings', icon: CalendarDays, roles: STAFF_ROLES },
      { to: '/admin/reports', label: 'Reports', icon: BarChart3, roles: STAFF_ROLES },
    ],
  },
  {
    title: 'Account',
    items: [
      { to: '/admin/subscription', label: 'Subscription', icon: CreditCard, roles: STAFF_ROLES },
      { to: '/admin/notifications', label: 'Notifications', icon: MessageSquare, roles: STAFF_ROLES },
      { to: '/admin/audit', label: 'Audit log', icon: History, roles: ADMIN_ROLES },
    ],
  },
];

export function AppShell() {
  const navigate = useNavigate();
  const { session } = useAuth();
  const profile = useProfile();
  const settings = useSettings();
  const role = profile.data?.role ?? null;

  const schoolName = settings.data?.school_name ?? 'Lariken International College';
  const displayName = profile.data?.full_name || session?.user.email || 'Account';

  async function signOut() {
    await supabase.auth.signOut();
    navigate('/login', { replace: true });
  }

  return (
    <div className="flex min-h-screen bg-slate-50">
      <aside className="hidden w-64 shrink-0 flex-col border-r border-slate-200 bg-white lg:flex">
        <div className="flex h-16 items-center gap-3 border-b border-slate-100 px-5">
          <img src="/brand/crest.png" alt="Lariken crest" className="h-10 w-10 object-contain" />
          <div className="min-w-0">
            <p className="truncate text-sm font-bold text-plum">{schoolName}</p>
            <p className="text-[11px] font-semibold uppercase tracking-wide text-slate-400">
              Admissions
            </p>
          </div>
        </div>

        <nav className="flex-1 space-y-4 overflow-y-auto p-3">
          {NAV_GROUPS.map((group, index) => {
            const items = group.items.filter(
              (item) => !item.roles || (role && item.roles.includes(role)),
            );
            if (items.length === 0) return null;

            return (
              <div key={group.title ?? `group-${index}`} className="space-y-1">
                {group.title && (
                  <p className="px-3 pb-1 pt-2 text-[10px] font-bold uppercase tracking-[0.14em] text-slate-400">
                    {group.title}
                  </p>
                )}
                {items.map((item) => (
                  <NavLink
                    key={item.to}
                    to={item.to}
                    className={({ isActive }) =>
                      cn(
                        'flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
                        isActive
                          ? 'bg-plum/10 text-plum'
                          : 'text-slate-600 hover:bg-slate-100 hover:text-slate-900',
                      )
                    }
                  >
                    <item.icon className="h-4 w-4" />
                    {item.label}
                  </NavLink>
                ))}
              </div>
            );
          })}
        </nav>

        <div className="border-t border-slate-100 p-3">
          <button
            type="button"
            onClick={signOut}
            className="flex w-full items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium text-slate-600 hover:bg-slate-100"
          >
            <LogOut className="h-4 w-4" />
            Sign out
          </button>
        </div>
      </aside>

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="flex h-16 items-center justify-between gap-4 border-b border-slate-200 bg-white px-4 sm:px-6">
          <Link to="/dashboard" className="flex items-center gap-2 lg:hidden">
            <img src="/brand/crest.png" alt="Lariken crest" className="h-7 w-7 object-contain" />
            <span className="text-sm font-bold text-plum">{schoolName}</span>
          </Link>

          <div className="ml-auto flex items-center gap-3">
            {role && <Badge tone="blue">{ROLE_LABELS[role]}</Badge>}
            <ThemeToggle />
            <div className="text-right">
              <p className="max-w-[180px] truncate text-sm font-semibold text-slate-800">
                {displayName}
              </p>
              <p className="max-w-[180px] truncate text-xs text-slate-400">{session?.user.email}</p>
            </div>
            {profile.isLoading && <Spinner className="text-slate-400" />}
          </div>
        </header>

        <main className="flex-1 p-4 sm:p-6 lg:p-8">
          <Outlet />
        </main>
      </div>
    </div>
  );
}
