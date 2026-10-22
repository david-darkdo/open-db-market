export type SubscriptionPlan = {
  id: string;
  icon_key?: string | null;
  target_mode?: string | null;
  [key: string]: any;
};

export type SubscriptionRecord = {
  seller_id?: string;
  plan_id: string;
  status: string;
  starts_at: string;
  expires_at: string | null;
  plans?: SubscriptionPlan | SubscriptionPlan[] | null;
};

/**
 * Resolves the currently active subscription and plan for a seller.
 * A legacy seller plan or a payment receipt is never proof of activation:
 * only a valid active row (or a server-verified legacy active plan) proves activation.
 */
export function resolveActiveSubscription(
  state: {
    seller?: { id: string; mode?: string } | null;
    activeSubscription?: SubscriptionRecord | null;
    activePlan?: SubscriptionPlan | null;
    activePlanId?: string | null;
  } | null | undefined,
  sellerId: string | undefined,
  now = Date.now(),
) {
  const subscription = state?.activeSubscription;
  if (!sellerId || state?.seller?.id !== sellerId) {
    return { activeSubscription: null, activePlanId: null, activePlan: null };
  }

  if (
    subscription
    && (!subscription.seller_id || subscription.seller_id === sellerId)
    && subscription.status === 'active'
    && (Date.parse(subscription.starts_at) <= now)
    && (subscription.expires_at === null || Date.parse(subscription.expires_at) > now)
  ) {
    const nested = Array.isArray(subscription.plans) ? subscription.plans[0] : subscription.plans;
    const activePlan = state?.activePlan?.id === subscription.plan_id ? state.activePlan
      : nested?.id === subscription.plan_id ? nested : null;

    if (activePlan && state.seller.mode && activePlan.target_mode && activePlan.target_mode !== state.seller.mode) {
      return { activeSubscription: null, activePlanId: null, activePlan: null };
    }

    return { activeSubscription: subscription, activePlanId: subscription.plan_id, activePlan: activePlan ?? nested };
  }

  if (!subscription && state?.activePlan && state?.activePlanId && state.activePlan.id === state.activePlanId) {
    if (state.seller.mode && state.activePlan.target_mode && state.activePlan.target_mode !== state.seller.mode) {
      return { activeSubscription: null, activePlanId: null, activePlan: null };
    }
    return { activeSubscription: null, activePlanId: state.activePlanId, activePlan: state.activePlan };
  }

  return { activeSubscription: null, activePlanId: null, activePlan: null };
}
