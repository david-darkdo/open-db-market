import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  calculateCustomCoinPurchase,
  getPurchaseOrderCustomerStatusMeta,
  getTransactionActivityGroup,
  isEffectiveActiveRow,
} from '@/lib/coins';
import { PlanIcon } from '@/components/PlanIcon';

function readProjectFile(relPath: string): string {
  return fs.readFileSync(path.resolve(process.cwd(), relPath), 'utf8');
}

describe('Zitro Economy Spec 2 — Hardened Package 2 + Package 3 Contracts', () => {
  describe('Package 2: Country Eligibility, Rate Window Filtering & Purchase Bounds', () => {
    it('enforces Nigeria ₦50/coin rate within 20–4,000 coins (₦1,000–₦200,000)', () => {
      for (const [coins, amount] of [
        [20, 1000],
        [100, 5000],
        [700, 35000],
        [1000, 50000],
        [2000, 100000],
        [4000, 200000],
      ]) {
        expect(
          calculateCustomCoinPurchase({
            mode: 'by_coins',
            inputValue: coins,
            pricePerCoin: 50,
            minCoins: 20,
            maxCoins: 4000,
            currencySymbol: '₦',
          })
        ).toEqual({ valid: true, coins, amount });

        expect(
          calculateCustomCoinPurchase({
            mode: 'by_amount',
            inputValue: amount,
            pricePerCoin: 50,
            minCoins: 20,
            maxCoins: 4000,
            currencySymbol: '₦',
          })
        ).toEqual({ valid: true, coins, amount });
      }

      const aboveMax = calculateCustomCoinPurchase({
        mode: 'by_coins',
        inputValue: 4001,
        pricePerCoin: 50,
        minCoins: 20,
        maxCoins: 4000,
        currencySymbol: '₦',
      });
      expect(aboveMax.valid).toBe(false);
      expect(aboveMax.error).toMatch(/Maximum purchase is 4,000/i);
    });

    it('rejects inactive, future-dated, and closed effective-dated rate rows in client helpers', () => {
      const now = Date.parse('2026-12-19T19:00:00Z');
      expect(
        isEffectiveActiveRow({ is_active: true, effective_from: '2026-12-01T00:00:00Z', effective_to: null }, now)
      ).toBe(true);
      expect(
        isEffectiveActiveRow({ is_active: false, effective_from: '2026-12-01T00:00:00Z', effective_to: null }, now)
      ).toBe(false);
      expect(
        isEffectiveActiveRow({ is_active: true, effective_from: '2026-12-25T00:00:00Z', effective_to: null }, now)
      ).toBe(false);
      expect(
        isEffectiveActiveRow(
          { is_active: true, effective_from: '2026-12-01T00:00:00Z', effective_to: '2026-12-18T23:59:59Z' },
          now
        )
      ).toBe(false);
    });

    it('migration 0112 blocks client country overrides, unconfirmed personal wallets, and inactive markets', () => {
      const sql = readProjectFile('drizzle/migrations/0112_spec2_pkg2_country_eligibility_and_click_pricing.sql');
      expect(sql).toContain('BILLING_COUNTRY_CONFIRMATION_REQUIRED');
      expect(sql).toContain('COUNTRY_OVERRIDE_FORBIDDEN');
      expect(sql).toContain('COUNTRY_PURCHASES_INACTIVE');
      expect(sql).toContain('MAX_PURCHASE_EXCEEDED');
      expect(sql).toContain('confirm_wallet_billing_country');
      expect(sql).toContain('coin_click_pricing');
      expect(sql).toContain("'whatsapp_contact', 'website', 'social'");
      expect(sql).toContain('NULL, false');
    });
  });

  describe('Package 3: Zitro Wallet, Promote Listing, Campaign Studio, Buy Coins & Keep Showroom Active', () => {
    it('Wallet page implements clean Zitro Wallet hierarchy, Buy Coins/Activity links, and collapsed View Coin Breakdown', () => {
      const walletSrc = readProjectFile('src/routes/wallet.tsx');
      expect(walletSrc).toContain('Zitro Wallet');
      expect(walletSrc).toContain('Total Balance');
      expect(walletSrc).toContain('Buy Coins');
      expect(walletSrc).toContain('to="/wallet/purchase"');
      expect(walletSrc).toContain('Activity');
      expect(walletSrc).toContain('to="/activity"');
      expect(walletSrc).toContain('View Coin Breakdown');
      expect(walletSrc).toContain('const [breakdownOpen, setBreakdownOpen] = useState(false)');
      expect(walletSrc).toContain('Available Balance');
      expect(walletSrc).toContain('Reserved Balance');
      expect(walletSrc).toContain('Purchased Coins');
      expect(walletSrc).toContain('Promotional / Reward Coins');
      expect(walletSrc).toContain('Expired Coins');
      expect(walletSrc).not.toMatch(/marketplace subscriptions/i);
    });

    it('Promote Listing reuses existing PlanIcon zone logos, displays Coin Selected above tuner, and blocks inactive purchases', () => {
      const walletSrc = readProjectFile('src/routes/wallet.tsx');
      expect(walletSrc).toContain('Promote Listing');
      expect(walletSrc).toContain("import { PlanIcon } from '@/components/PlanIcon'");
      expect(walletSrc).toContain("selectedStepCoins === 1 ? 'Coin' : 'Coins'} Selected");
      expect(walletSrc).toContain('Refresh In:');
      expect(walletSrc).toContain('awaiting owner commercial activation');
      expect(typeof PlanIcon).toBe('function');

      // Campaign Studio landing remains minimal with Create Campaign gate and preserves Package 4 guard
      expect(walletSrc).toContain('Campaign Studio');
      expect(walletSrc).toContain('Create Campaign');
      expect(walletSrc).toContain('const [studioOpen, setStudioOpen] = useState(false)');
      expect(walletSrc).toContain('studioOpen && (');
      expect(walletSrc).toContain('createCampaignQuote');
      expect(walletSrc).toContain('launchCoinCampaign');
    });

    it('Buy Coins page shows amount editor immediately, removes Suggested Packages, uses Continue to Checkout & stable layout', () => {
      const purchaseSrc = readProjectFile('src/routes/wallet_.purchase.tsx');
      const routeTreeSrc = readProjectFile('src/routeTree.gen.ts');

      expect(purchaseSrc).toContain("createFileRoute('/wallet_/purchase')");
      expect(routeTreeSrc).toContain("fullPath: '/wallet/purchase'");
      expect(purchaseSrc).toContain('id="buy-coins-amount-input"');
      expect(purchaseSrc).not.toContain('showCustomInput');
      expect(purchaseSrc).not.toContain('Suggested Packages');
      expect(purchaseSrc).not.toContain('Quick-Purchase Shortcuts');
      expect(purchaseSrc).toContain('Continue to Checkout');
      expect(purchaseSrc).not.toContain('Continue to Bank Transfer');
      expect(purchaseSrc).toContain('tabular-nums');
      expect(purchaseSrc).toContain('FileDropzone');
      expect(purchaseSrc).toContain('Coins are credited only after verified bank settlement');
    });

    it('migrations 0113 & 0115 preserve Keep Showroom Active with zero automatic expiry and expired coin visibility', () => {
      const sql113 = readProjectFile('drizzle/migrations/0113_spec2_pkg3_promotion_tiers_campaigns_and_showroom_protection.sql');
      const sql114 = readProjectFile('drizzle/migrations/0115_spec2_pkg2_pkg3_hardening.sql');
      const activitySrc = readProjectFile('src/routes/activity.tsx');

      expect(sql113).toContain('coin_promotion_tiers');
      expect(sql113).toContain('CAMPAIGN_PRICING_NOT_CONFIGURED');
      expect(sql113).toContain('CAMPAIGN_EXECUTION_PENDING_PACKAGE4');
      expect(sql113).toContain('admin_set_keep_showroom_active');

      expect(sql114).toContain("'expired_coins', v_expired_coins");
      expect(sql114).toContain('keep_showroom_active_until = CASE WHEN coalesce(p_enabled, false) THEN v_explicit_until ELSE NULL END');
      expect(sql114).not.toContain('make_interval(days => p_standard_duration_days)');
      expect(sql114).toContain('admin_list_sellers_for_protection');

      // Ensure customer /activity never renders internal review notes or staff verification references
      expect(activitySrc).not.toContain('verification_notes');
      expect(activitySrc).not.toContain('bank_settlement_reference');
      expect(activitySrc).not.toContain('claimed_by');
    });

    it('organizes transactions into clear Activity groups and formats safe order status hints', () => {
      expect(getTransactionActivityGroup({ transaction_type: 'purchase', metadata: {} })).toBe('purchases');
      expect(getTransactionActivityGroup({ transaction_type: 'referral_reward', metadata: {} })).toBe('rewards');
      expect(getTransactionActivityGroup({ transaction_type: 'gift_received', metadata: {} })).toBe('gifts');
      expect(getTransactionActivityGroup({ transaction_type: 'promotion_spend', metadata: {} })).toBe('spent');
      expect(getTransactionActivityGroup({ transaction_type: 'reversal', metadata: {} })).toBe('other');

      const completed = getPurchaseOrderCustomerStatusMeta({
        status: 'completed',
        discrepancy_review_required: false,
        rejection_reason: null,
      });
      expect(completed.label).toBe('Credited');
      expect(completed.tone).toBe('emerald');
    });
  });
});
