import { useEffect } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { getSellerSubscriptionStateFn } from '@/lib/subscription.functions';
import { supabase } from '@/integrations/supabase/client';
import { resolveActiveSubscription } from '@/lib/subscription-state';

/** Both subscription surfaces observe this same account-scoped cache entry. */
export function useSubscriptionState(userId: string | undefined, sellerId: string | undefined) {
  const qc = useQueryClient();
  const query = useQuery({
    queryKey: ['seller-subscription-state', userId, sellerId],
    enabled: Boolean(userId && sellerId),
    queryFn: () => getSellerSubscriptionStateFn({ data: sellerId ? { sellerId } : undefined }),
    staleTime: 0,
    // Polling also covers approvals when database change streaming is unavailable.
    refetchInterval: 4000,
  });

  useEffect(() => {
    if (!userId || !sellerId) return;
    const channel = supabase.channel(`subscription-display:${userId}:${sellerId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'seller_subscriptions', filter: `seller_id=eq.${sellerId}` }, () => {
        void qc.invalidateQueries({ queryKey: ['seller-subscription-state', userId, sellerId] });
      })
      .subscribe();
    return () => { void supabase.removeChannel(channel); };
  }, [qc, userId, sellerId]);

  const active = resolveActiveSubscription(query.data, userId ? sellerId : undefined);
  return { ...query, ...active };
}