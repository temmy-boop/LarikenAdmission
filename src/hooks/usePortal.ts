import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase';
import type { AdmissionSession, PortalState, SchoolSettings } from '@/types/database';

export function useSettings() {
  return useQuery({
    queryKey: ['settings'],
    staleTime: 5 * 60_000,
    queryFn: async (): Promise<SchoolSettings | null> => {
      const { data, error } = await supabase
        .from('settings')
        .select(
          'id, school_name, short_name, address, phone, email, website, logo_url, primary_color, accent_color, registrar_name, registrar_title',
        )
        .eq('id', 1)
        .maybeSingle();
      if (error) throw error;
      return (data as SchoolSettings | null) ?? null;
    },
  });
}

export function usePortalState() {
  return useQuery({
    queryKey: ['portal-state'],
    staleTime: 30_000,
    queryFn: async (): Promise<PortalState | null> => {
      const { data, error } = await supabase
        .from('portal_state')
        .select('id, current_session_id, admissions_open')
        .eq('id', 1)
        .maybeSingle();
      if (error) throw error;
      return (data as PortalState | null) ?? null;
    },
  });
}

export function useCurrentSession() {
  const portal = usePortalState();
  const sessionId = portal.data?.current_session_id ?? null;

  const session = useQuery({
    queryKey: ['session', sessionId],
    enabled: Boolean(sessionId),
    staleTime: 30_000,
    queryFn: async (): Promise<AdmissionSession | null> => {
      const { data, error } = await supabase
        .from('sessions')
        .select(
          'id, name, status, application_fee, pin_price, pin_required, form_prefix, opens_at, closes_at, exam_date, results_published',
        )
        .eq('id', sessionId)
        .maybeSingle();
      if (error) throw error;
      return (data as AdmissionSession | null) ?? null;
    },
  });

  return { portal, session };
}
