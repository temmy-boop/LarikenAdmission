import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/lib/supabase';
import { env } from '@/lib/env';

/**
 * The owner can switch to live Paystack keys from the Super Admin portal,
 * so the public key is read from the database first and the build-time env
 * is only a fallback.
 */
export function usePaystackPublicKey() {
  return useQuery({
    queryKey: ['paystack-public-key'],
    staleTime: 5 * 60_000,
    queryFn: async (): Promise<string> => {
      const { data, error } = await supabase.rpc('paystack_public_key');
      if (error) return env.paystackPublicKey;
      return String(data || env.paystackPublicKey || '');
    },
  });
}
