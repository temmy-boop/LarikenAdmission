import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase';
import { env } from '@/lib/env';

/**
 * Checkout key for a school. Test/live is decided server-side by the school's
 * paystack_mode; the build-time env key is only a fallback.
 */
export function usePaystackPublicKey(slug?: string | null) {
  return useQuery({
    queryKey: ['paystack-public-key', slug ?? 'default'],
    staleTime: 60_000,
    queryFn: async (): Promise<string> => {
      const { data, error } = await supabase.rpc('school_paystack_public_key', {
        p_slug: slug ?? null,
      });
      if (error) return env.paystackPublicKey;
      return String(data || env.paystackPublicKey || '');
    },
  });
}
