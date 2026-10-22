import React from 'react';
import { render, screen } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { describe, expect, it, vi, beforeEach } from 'vitest';

const { mockPlans, mockAccounts } = vi.hoisted(() => ({
  mockPlans: [
    {
      id: 'plan-1',
      name: 'Starter Merchant',
      description: 'Starter test plan',
      amount_monthly: 0,
      currency_code: 'NGN',
      icon_key: 'package',
      plan_entitlements: [{ key: 'max_active_listings', int_value: 3 }],
      benefits: ['Benefit 1'],
    },
    {
      id: 'plan-2',
      name: 'Platinum Merchant',
      description: 'Platinum test plan',
      amount_monthly: 35000,
      currency_code: 'NGN',
      icon_key: 'building',
      plan_entitlements: [{ key: 'max_active_listings', int_value: 150 }],
      benefits: ['Benefit 2'],
    },
  ],
  mockAccounts: [
    {
      id: 'acc-1',
      bank_name: 'Zenith Bank',
      account_name: 'Zitro Market',
      account_number: '1234567890',
      currency_code: 'NGN',
      instructions: 'Pay here',
    },
  ],
}));

// Mock auth
const mockAuth = vi.fn();
vi.mock('@/lib/auth', () => ({
  useAuth: () => mockAuth(),
}));

// Mock seller
const mockSeller = vi.fn();
vi.mock('@/lib/seller', () => ({
  useMySeller: () => mockSeller(),
  uploadMedia: vi.fn(),
}));

// Mock only Link and useNavigate, keeping createFileRoute intact
vi.mock('@tanstack/react-router', async (importOriginal) => {
  const actual = await importOriginal<Record<string, any>>();
  return {
    ...actual,
    Link: React.forwardRef<HTMLAnchorElement, any>(({ children, to, ...props }, ref) => (
      <a ref={ref} href={typeof to === 'string' ? to : '#'} {...props}>
        {children}
      </a>
    )),
    useNavigate: () => vi.fn(),
  };
});

// Mock server fns
vi.mock('@/lib/subscription.functions', () => ({
  getAvailablePlansFn: vi.fn().mockResolvedValue(mockPlans),
  getReceivingAccountsFn: vi.fn().mockResolvedValue(mockAccounts),
  createPaymentSubmissionFn: vi.fn(),
}));

// Mock subscription state hook
const mockSubState = vi.fn();
vi.mock('@/lib/use-subscription-state', () => ({
  useSubscriptionState: () => mockSubState(),
}));

// Import the Route / Component
import { Route } from '../routes/subscription';
const SubscriptionPage = (Route as any).options?.component ?? (Route as any).component;

describe('SubscriptionPage rendering', () => {
  let queryClient: QueryClient;

  beforeEach(() => {
    queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
    mockSubState.mockReturnValue({
      data: null,
      refetch: vi.fn(),
      activeSubscription: null,
      activePlan: null,
      activePlanId: null,
      isPending: false,
      error: null,
    });
  });

  it('renders loading state when auth or seller is loading', () => {
    mockAuth.mockReturnValue({ user: null, loading: true });
    mockSeller.mockReturnValue({ data: null, isLoading: true });

    render(
      <QueryClientProvider client={queryClient}>
        <SubscriptionPage />
      </QueryClientProvider>
    );

    expect(screen.getByText(/Loading subscription details/i)).toBeDefined();
  });

  it('renders sign in prompt when user is not logged in', () => {
    mockAuth.mockReturnValue({ user: null, loading: false });
    mockSeller.mockReturnValue({ data: null, isLoading: false });

    render(
      <QueryClientProvider client={queryClient}>
        <SubscriptionPage />
      </QueryClientProvider>
    );

    expect(screen.getByText(/Sign in to your Zitro Market account/i)).toBeDefined();
  });

  it('renders open showroom prompt when user has no seller', () => {
    mockAuth.mockReturnValue({ user: { id: 'u1' }, loading: false });
    mockSeller.mockReturnValue({ data: null, isLoading: false });

    render(
      <QueryClientProvider client={queryClient}>
        <SubscriptionPage />
      </QueryClientProvider>
    );

    expect(screen.getByText(/Open Your Showroom First/i)).toBeDefined();
  });

  it('renders available plans for product merchant', async () => {
    mockAuth.mockReturnValue({ user: { id: 'u1' }, loading: false });
    mockSeller.mockReturnValue({ data: { id: 's1', mode: 'product' }, isLoading: false });
    mockSubState.mockReturnValue({
      data: {
        seller: { id: 's1', mode: 'product' },
        activeSubscription: {
          id: 'sub-1',
          seller_id: 's1',
          plan_id: 'plan-2',
          status: 'active',
          starts_at: '2026-10-21T00:00:00Z',
          expires_at: '2026-11-20T00:00:00Z',
        },
        activePlan: {
          id: 'plan-2',
          name: 'Platinum Merchant',
          amount_monthly: 35000,
          currency_code: 'NGN',
          icon_key: 'building',
          plan_entitlements: [{ key: 'max_active_listings', int_value: 150 }],
        },
        activePlanId: 'plan-2',
      },
      refetch: vi.fn(),
      activeSubscription: {
        id: 'sub-1',
        seller_id: 's1',
        plan_id: 'plan-2',
        status: 'active',
        starts_at: '2026-10-21T00:00:00Z',
        expires_at: '2026-11-20T00:00:00Z',
      },
      activePlan: {
        id: 'plan-2',
        name: 'Platinum Merchant',
        amount_monthly: 35000,
        currency_code: 'NGN',
        icon_key: 'building',
        plan_entitlements: [{ key: 'max_active_listings', int_value: 150 }],
      },
      activePlanId: 'plan-2',
      isPending: false,
      error: null,
    });

    render(
      <QueryClientProvider client={queryClient}>
        <SubscriptionPage />
      </QueryClientProvider>
    );

    expect(screen.getByText(/Product Seller Subscriptions/i)).toBeDefined();
  });
});
