import { describe, expect, it } from 'vitest';
import { resolveActiveSubscription } from '@/lib/subscription-state';

describe('resolveActiveSubscription', () => {
  const now = Date.parse('2026-10-21T22:48:00Z');
  const basePlan = { id: 'plan-prod-1', name: 'Platinum Merchant', icon_key: 'building', target_mode: 'product' };
  const baseState = (status = 'active', expires_at: string | null = '2099-11-21T22:48:00Z') => ({
    seller: { id: 'seller-prod', mode: 'product' },
    activePlan: basePlan,
    activePlanId: basePlan.id,
    activeSubscription: {
      seller_id: 'seller-prod',
      plan_id: basePlan.id,
      status,
      starts_at: '2026-10-20T22:48:00Z',
      expires_at,
      plans: null,
    },
  });

  it('resolves active subscription and plan for product merchant', () => {
    const result = resolveActiveSubscription(baseState(), 'seller-prod', now);
    expect(result.activePlanId).toBe('plan-prod-1');
    expect(result.activePlan?.icon_key).toBe('building');
    expect(result.activeSubscription?.status).toBe('active');
  });

  it('resolves active subscription and plan for service provider', () => {
    const servicePlan = { id: 'plan-serv-1', name: 'Master Contractor', icon_key: 'hard-hat', target_mode: 'service' };
    const serviceState = {
      seller: { id: 'seller-serv', mode: 'service' },
      activePlan: servicePlan,
      activePlanId: servicePlan.id,
      activeSubscription: {
        seller_id: 'seller-serv',
        plan_id: servicePlan.id,
        status: 'active',
        starts_at: '2026-10-20T22:48:00Z',
        expires_at: '2099-11-21T22:48:00Z',
        plans: null,
      },
    };
    const result = resolveActiveSubscription(serviceState, 'seller-serv', now);
    expect(result.activePlanId).toBe('plan-serv-1');
    expect(result.activePlan?.icon_key).toBe('hard-hat');
    expect(result.activeSubscription?.status).toBe('active');
  });

  it('blocks non-active subscription statuses', () => {
    for (const status of ['pending', 'processing', 'rejected', 'expired', 'cancelled']) {
      const result = resolveActiveSubscription(baseState(status), 'seller-prod', now);
      expect(result.activePlanId).toBeNull();
      expect(result.activePlan).toBeNull();
      expect(result.activeSubscription).toBeNull();
    }
  });

  it('blocks expired active subscription rows', () => {
    const result = resolveActiveSubscription(baseState('active', '2026-10-21T22:47:59Z'), 'seller-prod', now);
    expect(result.activePlanId).toBeNull();
    expect(result.activePlan).toBeNull();
  });

  it('allows active subscriptions with nullable expires_at (indefinite/lifetime)', () => {
    const result = resolveActiveSubscription(baseState('active', null), 'seller-prod', now);
    expect(result.activePlanId).toBe('plan-prod-1');
    expect(result.activePlan?.icon_key).toBe('building');
  });

  it('blocks subscription when mode mismatches seller mode', () => {
    const mismatchState = {
      seller: { id: 'seller-prod', mode: 'product' },
      activePlan: { id: 'plan-serv-1', target_mode: 'service', icon_key: 'hard-hat' },
      activePlanId: 'plan-serv-1',
      activeSubscription: {
        seller_id: 'seller-prod',
        plan_id: 'plan-serv-1',
        status: 'active',
        starts_at: '2026-10-20T22:48:00Z',
        expires_at: null,
        plans: null,
      },
    };
    const result = resolveActiveSubscription(mismatchState, 'seller-prod', now);
    expect(result.activePlanId).toBeNull();
    expect(result.activePlan).toBeNull();
  });

  it('supports server-verified legacy plan when no subscription rows exist', () => {
    const legacyPlan = { id: 'legacy-p', target_mode: 'product', icon_key: 'crown' };
    const legacyState = {
      seller: { id: 'seller-prod', mode: 'product' },
      activeSubscription: null,
      activePlan: legacyPlan,
      activePlanId: 'legacy-p',
    };
    const result = resolveActiveSubscription(legacyState, 'seller-prod', now);
    expect(result.activePlanId).toBe('legacy-p');
    expect(result.activePlan).toEqual(legacyPlan);
  });

  it('blocks unverified legacy plan without matching activePlanId', () => {
    const legacyState = {
      seller: { id: 'seller-prod', mode: 'product' },
      activeSubscription: null,
      activePlan: { id: 'legacy-p', target_mode: 'product', icon_key: 'crown' },
      activePlanId: null,
    };
    const result = resolveActiveSubscription(legacyState, 'seller-prod', now);
    expect(result.activePlanId).toBeNull();
    expect(result.activePlan).toBeNull();
  });
});
