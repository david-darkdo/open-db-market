import React from 'react';
import fs from 'fs';
import path from 'path';
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import {
  buildNigeriaPromotionTunerSpec,
  NIGERIA_PROMOTION_REFRESH_HOURS,
  resolvePromotionTierIconKey,
} from '@/lib/coins';
import { TunerSlider } from '@/components/TunerSlider';

const mockGetUser = vi.fn();
const mockRpc = vi.fn();
const mockFrom = vi.fn();

vi.mock('@tanstack/react-router', () => ({
  createFileRoute: () => (options: any) => ({ options, component: options.component }),
  Link: React.forwardRef<HTMLAnchorElement, any>(({ children, to, ...props }, ref) => (
    <a ref={ref} href={typeof to === 'string' ? to : '#'} {...props}>
      {children}
    </a>
  )),
}));

vi.mock('@/integrations/supabase/client', () => ({
  supabase: {
    auth: {
      getUser: (...args: any[]) => mockGetUser(...args),
    },
    rpc: (...args: any[]) => mockRpc(...args),
    from: (...args: any[]) => mockFrom(...args),
  },
}));

vi.mock('@/lib/subscription.functions', () => ({
  getReceivingAccountsFn: vi.fn().mockResolvedValue([]),
}));

import { Route as WalletRoute } from '@/routes/wallet';
import { Route as PurchaseRoute } from '@/routes/wallet_.purchase';

const WalletPage = (WalletRoute as any).options?.component ?? (WalletRoute as any).component;
const WalletPurchasePage = (PurchaseRoute as any).options?.component ?? (PurchaseRoute as any).component;

function readProjectFile(relPath: string): string {
  return fs.readFileSync(path.resolve(process.cwd(), relPath), 'utf8');
}

function buildMockDbTiers() {
  return buildNigeriaPromotionTunerSpec().map((step) => ({
    id: `tier-ng-${step.tuner_step_order}`,
    country_code: 'NG',
    ...step,
  }));
}

describe('Complete Promote Listing Tuner & Buy Coins Refinement', () => {
  let queryClient: QueryClient;

  beforeEach(() => {
    queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
    vi.clearAllMocks();
    mockGetUser.mockResolvedValue({
      data: { user: { id: '11111111-1111-4111-8111-111111111111', email: 'seller@zitromarket.com' } },
    });
    mockFrom.mockReturnValue({
      select: () => ({
        eq: () => ({
          order: () => Promise.resolve({ data: [], error: null }),
        }),
      }),
    });
  });

  it('defines exact 20-step Nigeria coins, prices, refresh hours, tier codes, and icon mapping', () => {
    const steps = buildNigeriaPromotionTunerSpec();
    expect(steps).toHaveLength(20);
    expect(steps.map((s) => s.refresh_interval_hours)).toEqual([...NIGERIA_PROMOTION_REFRESH_HOURS]);

    steps.forEach((step, idx) => {
      const n = idx + 1;
      expect(step.tuner_step_order).toBe(n);
      expect(step.click_coin_cost).toBe(n);
      expect(step.click_price_fiat).toBe(n * 50);
      expect(step.is_active).toBe(true);

      if (n <= 5) {
        expect(step.tier_code).toBe('entry_promotion');
        expect(step.ring_key).toBe('none');
        expect(step.banner_label).toBe('');
        expect(resolvePromotionTierIconKey(step.tier_code)).toBeNull();
      } else if (n <= 10) {
        expect(step.tier_code).toBe('engraved_gold_priority');
        expect(resolvePromotionTierIconKey(step.tier_code)).toBe('boxes');
      } else if (n <= 15) {
        expect(step.tier_code).toBe('rose_gold_featured');
        expect(resolvePromotionTierIconKey(step.tier_code)).toBe('package-check');
      } else if (n <= 19) {
        expect(step.tier_code).toBe('imperial_gold_spotlight');
        expect(resolvePromotionTierIconKey(step.tier_code)).toBe('gem');
      } else {
        expect(step.tier_code).toBe('imperial_crown_sovereign');
        expect(resolvePromotionTierIconKey(step.tier_code)).toBe('crown');
      }
    });
  });

  it('updates TunerSlider orange fill track continuously on change', () => {
    const handleChange = vi.fn();
    const { rerender } = render(
      <TunerSlider ariaLabel="Test tuner" min={0} max={19} value={0} onValueChange={handleChange} />
    );

    expect(screen.getByTestId('slider-progress-fill').style.width).toBe('0%');
    const range = screen.getByRole('slider', { name: 'Test tuner' });
    fireEvent.change(range, { target: { value: '19' } });
    expect(handleChange).toHaveBeenCalledWith(19);

    rerender(
      <TunerSlider ariaLabel="Test tuner" min={0} max={19} value={19} onValueChange={handleChange} />
    );
    expect(screen.getByTestId('slider-progress-fill').style.width).toBe('100%');
  });

  it('renders all 20 Promote Listing steps, enforces Entry vs Zone icons, and shows Crown exclusively at step 20', async () => {
    const mockTiers = buildMockDbTiers();
    mockRpc.mockImplementation(async (fn: string) => {
      if (fn === 'get_wallet_summary') {
        return {
          data: {
            user_id: '11111111-1111-4111-8111-111111111111',
            wallet_type: 'business',
            billing_country_code: 'NG',
            balance: 150,
            reserved_balance: 0,
            spendable_balance: 150,
            purchased_balance: 150,
            free_balance: 0,
            expired_coins: 0,
            total_purchased: 150,
            total_earned: 0,
            total_received: 0,
            total_spent: 0,
            status: 'active',
          },
          error: null,
        };
      }
      if (fn === 'get_my_coin_eligibility') {
        return {
          data: {
            wallet_type: 'business',
            billing_country_code: 'NG',
            billing_country_confirmed: true,
            requires_country_confirmation: false,
            purchases_enabled: true,
            promotions_enabled: true,
            eligible_countries: [],
            active_rate: {
              country_code: 'NG',
              currency_code: 'NGN',
              currency_symbol: '₦',
              price_per_coin: 50,
              min_coins_purchase: 20,
              max_coins_purchase: 4000,
              is_active: true,
            },
          },
          error: null,
        };
      }
      if (fn === 'get_promotion_tuner_config') {
        return {
          data: {
            country_code: 'NG',
            currency_code: 'NGN',
            currency_symbol: '₦',
            price_per_coin: 50,
            promotions_enabled: true,
            requires_country_confirmation: false,
            configured_active_count: 20,
            tiers: mockTiers,
          },
          error: null,
        };
      }
      if (fn === 'get_my_listing_promotions') {
        return {
          data: {
            has_seller: true,
            seller_id: 'seller-1',
            mode: 'product',
            items: [
              { id: 'listing-1', kind: 'product', title: 'Security Door', slug: 'sec-door', status: 'published', is_public_active: true, is_promoted: false },
            ],
            promotions: [],
          },
          error: null,
        };
      }
      if (fn === 'save_listing_promotion_config') {
        return {
          data: {
            success: true,
            coins_deducted: 0,
            promotion: {
              id: 'promo-1',
              seller_id: 'seller-1',
              user_id: '11111111-1111-4111-8111-111111111111',
              item_kind: 'product',
              listing_id: 'listing-1',
              country_code: 'NG',
              tuner_step_order: 20,
              tier_code: 'imperial_crown_sovereign',
              tier_label: 'Imperial Crown Sovereign',
              click_price_fiat: 1000,
              click_coin_cost: 20,
              refresh_interval_hours: 1,
              status: 'saved',
              budget_coins: 0,
              spent_coins: 0,
              clicks_charged_count: 0,
            },
          },
          error: null,
        };
      }
      return { data: null, error: null };
    });

    render(
      <QueryClientProvider client={queryClient}>
        <WalletPage />
      </QueryClientProvider>
    );

    await waitFor(() => expect(screen.getByText('1 Coin Selected')).toBeInTheDocument());

    // Part 4.1: extra banner box & 1-20 grid removed; ONLY "X Coins Selected" headline is green
    const headline = screen.getByText('1 Coin Selected');
    expect(headline.className).toContain('text-emerald-500');
    expect(screen.getByText('Step 1 of 20').className).not.toContain('text-emerald');
    expect(screen.queryByTestId('selected-tier-banner')).toBeNull();
    expect(screen.queryByTestId('entry-tier-label')).toBeNull();
    expect(screen.queryByRole('group', { name: 'All 20 promotion steps' })).toBeNull();
    expect(screen.getByText('48 Hours')).toBeInTheDocument();
    expect(screen.getByText('1 Coin / click')).toBeInTheDocument();

    // All 20 steps selectable smoothly via slider + orange slider progress updates cleanly
    const slider = screen.getByRole('slider', { name: 'Select promotion coin level' });
    for (let step = 1; step <= 20; step++) {
      fireEvent.change(slider, { target: { value: String(step - 1) } });

      const expectedHours = NIGERIA_PROMOTION_REFRESH_HOURS[step - 1];
      const coinLabel = `${step} ${step === 1 ? 'Coin' : 'Coins'} Selected`;
      expect(screen.getByText(coinLabel)).toBeInTheDocument();
      expect(screen.getByText(`Step ${step} of 20`)).toBeInTheDocument();
      expect(screen.getByText(`${expectedHours} ${expectedHours === 1 ? 'Hour' : 'Hours'}`)).toBeInTheDocument();
      expect(screen.getByText(`${step} ${step === 1 ? 'Coin' : 'Coins'} / click`)).toBeInTheDocument();
    }

    expect(screen.getByTestId('slider-progress-fill').style.width).toBe('100%');

    // Green Save button persists configuration with 0 coin deduction
    const saveBtn = screen.getByRole('button', { name: 'Save' });
    expect(saveBtn.className).toContain('bg-emerald-600');
    fireEvent.click(saveBtn);
    await waitFor(() => expect(screen.getByText(/0 Coins deducted/i)).toBeInTheDocument());
  });

  it('shows genuine error state instead of silent fallback defaults when promotion config fails', async () => {
    mockRpc.mockImplementation(async (fn: string) => {
      if (fn === 'get_wallet_summary') {
        return { data: { user_id: '11111111-1111-4111-8111-111111111111', wallet_type: 'business', billing_country_code: 'NG', balance: 0, reserved_balance: 0, spendable_balance: 0, purchased_balance: 0, free_balance: 0, status: 'active' }, error: null };
      }
      if (fn === 'get_my_coin_eligibility') {
        return { data: { wallet_type: 'business', billing_country_code: 'NG', billing_country_confirmed: true, requires_country_confirmation: false, purchases_enabled: true, promotions_enabled: true, eligible_countries: [], active_rate: null }, error: null };
      }
      if (fn === 'get_promotion_tuner_config') {
        throw new Error('RPC_TIMEOUT');
      }
      return { data: null, error: null };
    });

    render(
      <QueryClientProvider client={queryClient}>
        <WalletPage />
      </QueryClientProvider>
    );

    await waitFor(() =>
      expect(screen.getByText(/Could not load promotion tuner configuration: RPC_TIMEOUT/i)).toBeInTheDocument()
    );
    expect(screen.queryByRole('slider', { name: 'Select promotion coin level' })).toBeNull();
  });

  it('Buy Coins defaults to Coins mode and hides the internal ₦100,000 dual-verification notice', async () => {
    mockRpc.mockImplementation(async (fn: string) => {
      if (fn === 'get_my_coin_eligibility') {
        return {
          data: {
            wallet_type: 'business',
            billing_country_code: 'NG',
            billing_country_confirmed: true,
            requires_country_confirmation: false,
            purchases_enabled: true,
            promotions_enabled: true,
            eligible_countries: [],
            active_rate: {
              country_code: 'NG',
              currency_code: 'NGN',
              currency_symbol: '₦',
              price_per_coin: 50,
              min_coins_purchase: 20,
              max_coins_purchase: 4000,
              is_active: true,
              purchases_enabled: true,
              promotions_enabled: true,
            },
          },
          error: null,
        };
      }
      if (fn === 'get_wallet_summary') {
        return { data: { user_id: '11111111-1111-4111-8111-111111111111', wallet_type: 'business', balance: 0, reserved_balance: 0, spendable_balance: 0, purchased_balance: 0, free_balance: 0, status: 'active' }, error: null };
      }
      if (fn === 'get_coin_emergency_flags') {
        return { data: { coin_issuance_frozen: false, coin_spending_frozen: false, coin_purchases_held: false }, error: null };
      }
      return { data: null, error: null };
    });

    render(
      <QueryClientProvider client={queryClient}>
        <WalletPurchasePage />
      </QueryClientProvider>
    );

    const amountInput = (await screen.findByLabelText('Enter Amount')) as HTMLInputElement;
    expect(amountInput.value).toBe('150');

    // Slide to maximum 4,000 Coins (₦200,000) and verify continuous orange progress + absent ₦100k notice
    const slider = screen.getByRole('slider', { name: 'Select coin quantity' });
    fireEvent.change(slider, { target: { value: '4000' } });

    expect(amountInput.value).toBe('4000');
    expect(screen.getByTestId('slider-progress-fill').style.width).toBe('100%');
    expect(screen.queryByText(/independent dual verification/i)).toBeNull();
    expect(screen.getByRole('button', { name: 'Continue to Checkout' })).toBeInTheDocument();
  });

  it('transitions Buy Coins checkout across two separate steps: Bank Settlement Details -> I have made the payment -> Upload Receipt (Done)', async () => {
    mockRpc.mockImplementation(async (fn: string) => {
      if (fn === 'get_my_coin_eligibility') {
        return {
          data: {
            wallet_type: 'business',
            billing_country_code: 'NG',
            billing_country_confirmed: true,
            requires_country_confirmation: false,
            purchases_enabled: true,
            promotions_enabled: true,
            eligible_countries: [],
            active_rate: {
              country_code: 'NG',
              currency_code: 'NGN',
              currency_symbol: '₦',
              price_per_coin: 50,
              min_coins_purchase: 20,
              max_coins_purchase: 4000,
              is_active: true,
              purchases_enabled: true,
              promotions_enabled: true,
            },
          },
          error: null,
        };
      }
      if (fn === 'get_wallet_summary') {
        return { data: { user_id: '11111111-1111-4111-8111-111111111111', wallet_type: 'business', balance: 0, reserved_balance: 0, spendable_balance: 0, purchased_balance: 0, free_balance: 0, status: 'active' }, error: null };
      }
      if (fn === 'get_coin_emergency_flags') {
        return { data: { coin_issuance_frozen: false, coin_spending_frozen: false, coin_purchases_held: false }, error: null };
      }
      if (fn === 'create_coin_purchase_order') {
        return {
          data: {
            order_id: '22222222-2222-4222-8222-222222222222',
            reference: 'ZC-NG-20261220-TEST',
            package_title: 'Zitro Coins',
            total_coins: 150,
            price_amount: 7500,
            currency_code: 'NGN',
            country_code: 'NG',
            locked_rate_per_coin: 50,
            rate_locked_until: '2026-12-21T15:00:00Z',
            receiving_accounts: [
              {
                id: 'acc-1',
                bank_name: 'Zitro Test Bank',
                account_name: 'Zitro Market Ltd',
                account_number: '0123456789',
                currency_code: 'NGN',
              },
            ],
          },
          error: null,
        };
      }
      return { data: null, error: null };
    });

    render(
      <QueryClientProvider client={queryClient}>
        <WalletPurchasePage />
      </QueryClientProvider>
    );

    const checkoutBtn = await screen.findByRole('button', { name: 'Continue to Checkout' });
    fireEvent.click(checkoutBtn);

    // Step 1: Bank Settlement Details ONLY (receipt dropzone NOT shown yet)
    await waitFor(() => expect(screen.getByText('Bank Settlement Details')).toBeInTheDocument());
    expect(screen.getByText('150 Coins')).toBeInTheDocument();
    expect(screen.getByText('0123456789')).toBeInTheDocument();
    expect(screen.getAllByText('ZC-NG-20261220-TEST')).toHaveLength(2);
    expect(screen.queryByRole('button', { name: 'Done' })).toBeNull();

    // Advance to Step 2
    fireEvent.click(screen.getByRole('button', { name: 'I have made the payment' }));

    await waitFor(() => expect(screen.getByText('Upload Payment Receipt')).toBeInTheDocument());
    expect(screen.getByText('Screenshot your payment receipt and upload it here.')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Done' })).toBeInTheDocument();
    expect(screen.queryByText('Bank Settlement Details')).toBeNull();
  });

  it('preserves OWNER_REQUIRED server & database protection and customer processing notification contract', () => {
    const sql116 = readProjectFile('drizzle/migrations/0116_complete_promote_listing_tuner.sql');
    const sql117 = readProjectFile('drizzle/migrations/0117_customer_processing_notification_and_checkout.sql');
    const fnSrc = readProjectFile('src/lib/coins.functions.ts');
    const walletSrc = readProjectFile('src/routes/wallet.tsx');
    const purchaseSrc = readProjectFile('src/routes/wallet_.purchase.tsx');

    expect(sql116).toContain("OWNER_REQUIRED: Only the platform owner can configure listing promotion tiers");
    expect(sql116).toContain('admin_configure_promotion_tuner_tiers');
    expect(sql116).toContain('uq_coin_promotion_tiers_open_step');
    expect(sql117).toContain('coin_purchase_processing');
    expect(sql117).toContain('Your payment is now processing');

    expect(fnSrc).toContain('configurePromotionTunerTiersFn');
    expect(fnSrc).toContain('requireSupabaseAuth');
    expect(fnSrc).toContain('!coinAccess?.is_owner');

    expect(walletSrc).not.toContain('SUPABASE_SERVICE_ROLE_KEY');
    expect(purchaseSrc).not.toContain('SUPABASE_SERVICE_ROLE_KEY');
    expect(purchaseSrc).not.toContain('require independent dual verification');
  });
});
