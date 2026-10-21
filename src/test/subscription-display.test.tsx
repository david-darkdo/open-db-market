import { act, renderHook, waitFor, cleanup } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { resolveActiveSubscription } from '../lib/subscription-state';

const mocks = vi.hoisted(() => ({ read: vi.fn(), change: undefined as (() => void) | undefined }));
vi.mock('@/lib/subscription.functions', () => ({ getSellerSubscriptionStateFn: mocks.read }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: {
  channel: () => {
    const channel = { on: (_event: unknown, _filter: unknown, callback: () => void) => { mocks.change = callback; return channel; }, subscribe: () => channel };
    return channel;
  },
  removeChannel: vi.fn(),
} }));
import { useSubscriptionState } from '../lib/use-subscription-state';

const now = Date.parse('2026-10-21T22:48:00Z');
const plan = { id: 'purchased-plan', icon_key: 'crown' };
function state(status = 'active', expires_at: string | null = '2099-11-21T22:48:00Z') {
  return { seller: { id: 'seller' }, activePlan: plan, activeSubscription: {
    seller_id: 'seller', plan_id: plan.id, status, starts_at: '2026-10-20T22:48:00Z', expires_at, plans: null,
  } };
}
afterEach(() => { cleanup(); vi.clearAllMocks(); mocks.change = undefined; });

describe('Genuine subscription activation display', () => {
  it.each(['product', 'service'])('resolves the configured %s plan from plan_id when the nested relation is null', (mode) => {
    const configuredPlan = { ...plan, target_mode: mode, icon_key: mode === 'service' ? 'scissors' : 'crown' };
    const result = resolveActiveSubscription({ ...state(), activePlan: configuredPlan }, 'seller', now);
    expect(result.activePlanId).toBe('purchased-plan');
    expect(result.activePlan).toEqual(configuredPlan);
  });
  it.each(['pending', 'processing', 'rejected', 'expired', 'cancelled'])('does not mark a %s subscription active', (status) => {
    expect(resolveActiveSubscription(state(status), 'seller', now).activePlanId).toBeNull();
  });
  it('does not mark an expired active row active', () => {
    expect(resolveActiveSubscription(state('active', '2026-10-21T22:47:59Z'), 'seller', now).activePlanId).toBeNull();
  });
  it('does not mark an absent subscription or legacy seller plan active', () => {
    expect(resolveActiveSubscription({ seller: { id: 'seller' }, activePlan: plan }, 'seller', now).activePlanId).toBeNull();
  });
  it('does not use a different account subscription', () => {
    expect(resolveActiveSubscription(state(), 'another-seller', now).activePlanId).toBeNull();
  });
  it('does not use a mismatched resolved plan', () => {
    expect(resolveActiveSubscription({ ...state(), activePlan: { id: 'other-plan', icon_key: 'gem' } }, 'seller', now).activePlan).toBeNull();
  });
  it('supports nested plans returned as an array', () => {
    const input = state();
    expect(resolveActiveSubscription({ ...input, activePlan: null, activeSubscription: { ...input.activeSubscription, plans: [plan] } }, 'seller', now).activePlan).toEqual(plan);
  });
  it('does not mark future activation active', () => {
    const input = state();
    expect(resolveActiveSubscription({ ...input, activeSubscription: { ...input.activeSubscription, starts_at: '2026-10-22T00:00:00Z' } }, 'seller', now).activePlanId).toBeNull();
  });
  it.each(['product', 'service'])('reactively updates both %s observers only after confirmed activation', async (mode) => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    mocks.read.mockResolvedValue({ seller: { id: 'seller' }, activeSubscription: null, activePlan: plan, processingSubmission: { status: 'processing' } });
    const wrapper = ({ children }: { children: React.ReactNode }) => <QueryClientProvider client={qc}>{children}</QueryClientProvider>;
    const first = renderHook(() => useSubscriptionState('user', 'seller'), { wrapper });
    const second = renderHook(() => useSubscriptionState('user', 'seller'), { wrapper });
    await waitFor(() => expect(first.result.current.data).toBeDefined());
    expect(first.result.current.activePlanId).toBeNull();
    expect(second.result.current.activePlanId).toBeNull();
    const configuredPlan = { ...plan, icon_key: mode === 'service' ? 'scissors' : 'crown' };
    mocks.read.mockResolvedValue({ ...state(), activePlan: configuredPlan, processingSubmission: null });
    act(() => { mocks.change?.(); });
    await waitFor(() => expect(first.result.current.activePlanId).toBe('purchased-plan'));
    expect(second.result.current.activePlan).toEqual(configuredPlan);
    qc.clear();
  });
});