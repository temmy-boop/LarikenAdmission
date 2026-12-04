import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase';

export interface MaintenanceState {
  on: boolean;
  message: string;
}

export function useMaintenance() {
  return useQuery({
    queryKey: ['maintenance'],
    staleTime: 30_000,
    refetchOnWindowFocus: true,
    queryFn: async (): Promise<MaintenanceState> => {
      const { data, error } = await supabase.rpc('public_maintenance_mode');
      if (error) return { on: false, message: '' };
      return data as MaintenanceState;
    },
  });
}
