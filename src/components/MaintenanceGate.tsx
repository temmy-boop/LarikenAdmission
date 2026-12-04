import type { ReactNode } from 'react';
import { useLocation } from 'react-router-dom';
import { useAuth } from '@/auth/context';
import { useProfile } from '@/auth/useProfile';
import { useMaintenance } from '@/hooks/useMaintenance';
import { FullPageLoader } from '@/components/ui';
import Maintenance from '@/pages/Maintenance';

const AUTH_PATHS = ['/login', '/auth/callback', '/reset-password'];

/** Blocks the portal for everyone except the owner while maintenance is on. */
export function MaintenanceGate({ children }: { children: ReactNode }) {
  const location = useLocation();
  const maintenance = useMaintenance();
  const { session } = useAuth();
  const profile = useProfile();

  if (!maintenance.data?.on) return <>{children}</>;
  if (AUTH_PATHS.includes(location.pathname)) return <>{children}</>;
  if (profile.data?.role === 'SUPER_ADMIN') return <>{children}</>;
  if (session && profile.isLoading) return <FullPageLoader label="Checking portal status…" />;

  return <Maintenance message={maintenance.data.message} />;
}
