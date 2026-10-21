export type SubscriptionPlan = {
  id: string;
  icon_key?: string | null;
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

/** A legacy seller plan or a payment receipt is never proof of activation. */
export function resolveActiveSubscription(
  state: { seller?: { id: string } | null; activeSubscription?: SubscriptionRecord | null; activePlan?: SubscriptionPlan | null } | null | undefined,
  sellerId: string | undefined,
  now = Date.now(),
) {
  const subscription = state?.activeSubscription;
  if (!sellerId || state?.seller?.id !== sellerId || !subscription
    || (subscription.seller_id && subscription.seller_id !== sellerId)
    || subscription.status !== 'active'
    || !(Date.parse(subscription.starts_at) <= now)
    || (subscription.expires_at !== null && !(Date.parse(subscription.expires_at) > now))) {
    return { activeSubscription: null, activePlanId: null, activePlan: null };
  }
  const nested = Array.isArray(subscription.plans) ? subscription.plans[0] : subscription.plans;
  const activePlan = state?.activePlan?.id === subscription.plan_id ? state.activePlan
    : nested?.id === subscription.plan_id ? nested : null;
  return { activeSubscription: subscription, activePlanId: subscription.plan_id, activePlan };
}