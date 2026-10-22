import { useEffect } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { getSellerSubscriptionStateFn } from '@/lib/subscription.functions';
import { supabase } from '@/integrations/supabase/client';
import { resolveActiveSubscription } from '@/lib/subscription-state';

async function fetchSellerSubscriptionState(userId: string, sellerId: string) {
  try {
    const res = await getSellerSubscriptionStateFn({ data: sellerId ? { sellerId } : undefined });
    if (res && typeof res === 'object') return res;
  } catch (serverFnErr) {
    console.warn('[subscription] serverFn fallback to direct client query:', serverFnErr);
  }

  if (typeof supabase?.from !== 'function') {
    return null;
  }

  try {
    const nowIso = new Date().toISOString();
    const [{ data: seller }, { data: activeSubs }, { data: subs }] = await Promise.all([
      supabase
        .from('sellers')
        .select('id, owner_id, mode, status, plan_id, storefronts(country_code, state, city)')
        .eq('id', sellerId)
        .maybeSingle(),
      supabase
        .from('seller_subscriptions')
        .select('id, seller_id, plan_id, status, starts_at, expires_at, plans(*, plan_entitlements(*))')
        .eq('seller_id', sellerId)
        .eq('status', 'active')
        .lte('starts_at', nowIso)
        .or(`expires_at.is.null,expires_at.gt.${nowIso}`)
        .order('expires_at', { ascending: false, nullsFirst: false })
        .limit(1),
      supabase
        .from('payment_submissions')
        .select('id, reference, amount, currency_code, status, processing_started_at, auto_activate_at, proof_media_id, plans(name, code, target_mode), receiving_bank_accounts(*)')
        .eq('seller_id', sellerId)
        .in('status', ['processing', 'pending'])
        .order('created_at', { ascending: false })
        .limit(1),
    ]);

    const activeSubscription = activeSubs?.[0] ?? null;
    const relatedPlan = (activeSubscription as any)?.plans;
    let activePlan = Array.isArray(relatedPlan) ? relatedPlan[0] ?? null : relatedPlan ?? null;
    const activePlanId = activeSubscription?.plan_id ?? null;

    if (activePlanId && !activePlan) {
      const { data: p } = await supabase.from('plans').select('*, plan_entitlements(*)').eq('id', activePlanId).maybeSingle();
      activePlan = p ?? null;
    }

    if (activePlan?.target_mode && seller?.mode && activePlan.target_mode !== seller.mode) {
      activePlan = null;
    }

    return {
      authenticated: true,
      seller: seller ?? null,
      activeSubscription,
      activePlanId: activeSubscription?.plan_id ?? (activePlan ? activePlan.id : null),
      activePlan,
      processingSubmission: subs?.[0] ?? null,
    };
  } catch (clientErr) {
    console.error('[subscription] client fallback query error:', clientErr);
    return {
      authenticated: true,
      seller: null,
      activeSubscription: null,
      activePlanId: null,
      activePlan: null,
      processingSubmission: null,
    };
  }
}

/** Both subscription surfaces observe this same account-scoped cache entry. */
export function useSubscriptionState(userId: string | undefined, sellerId: string | undefined) {
  const qc = useQueryClient();
  const query = useQuery({
    queryKey: ['seller-subscription-state', userId, sellerId],
    enabled: Boolean(userId && sellerId),
    queryFn: () => fetchSellerSubscriptionState(userId!, sellerId!),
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
