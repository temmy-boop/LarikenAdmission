import type { ReactNode } from 'react';
import { Navigate, useLocation } from 'react-router-dom';
import { useAuth } from './context';
import { useProfile } from './useProfile';
import { canAccess } from './role';
import { FullPageLoader } from '@/components/ui';
import type { UserRole } from '@/types/database';

export function RequireAuth({ children }: { children: ReactNode }) {
  const { session, loading } = useAuth();
  const location = useLocation();

  if (loading) return <FullPageLoader label="Checking your session…" />;
  if (!session) {
    return <Navigate to="/login" replace state={{ from: location.pathname }} />;
  }
  return <>{children}</>;
}

export function RequireRole({
  roles,
  children,
}: {
  roles: readonly UserRole[];
  children: ReactNode;
}) {
  const { data, isLoading } = useProfile();

  if (isLoading) return <FullPageLoader label="Checking your access…" />;
  if (!data || !data.is_active || !canAccess(data.role, roles)) {
    return <Navigate to="/forbidden" replace />;
  }
  return <>{children}</>;
}
