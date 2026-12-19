import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  calculateCustomCoinPurchase,
  getPurchaseOrderCustomerStatusMeta,
  getTransactionActivityGroup,
  isEffectiveActiveRow,
} from '@/lib/coins';
import { getRingStyle, PROMOTIONAL_RING_STYLES } from '@/components/MetallicPromotionRing';

function readProjectFile(relPath: string): string {
  return fs.readFileSync(path.resolve(process.cwd(), relPath), 'utf8');
}

describe('Zitro Economy Spec 2 — Combined Package 2 + Package 3 Contracts', () => {
  describe('Package 2: Country Eligibility, Rate Window Filtering & Purchase Bounds', () => {
    it('enforces Nigeria ₦50/coin rate within 20–4,000 coins (₦1,000–₦200,000)', () => {
      const minOk = calculateCustomCoinPurchase({
        mode: 'by_coins',
        inputValue: 20,
        pricePerCoin: 50,
        minCoins: 20,
        maxCoins: 4000,
        currencySymbol: '₦',
      });
      expect(minOk).toEqual({ valid: true, coins: 20, amount: 1000 });

      const maxOk = calculateCustomCoinPurchase({
        mode: 'by_amount',
        inputValue: 200000,
        pricePerCoin: 50,
        minCoins: 20,
        maxCoins: 4000,
        currencySymbol: '₦',
      });
      expect(maxOk).toEqual({ valid: true, coins: 4000, amount: 200000 });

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
      const now = Date.parse('2026-12-19T09:00:00Z');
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
      // Unapproved Nigeria click costs remain NULL / is_active = false
      expect(sql).toContain('NULL, false');
    });
  });

  describe('Package 3: Tuner, Campaign Studio, Keep Showroom Active & Three-Section Wallet', () => {
    it('migration 0113 seeds 20 NG promotion tuner steps with 48h & 1h endpoints and null unapproved coin costs', () => {
      const sql = readProjectFile('drizzle/migrations/0113_spec2_pkg3_promotion_tiers_campaigns_and_showroom_protection.sql');
      expect(sql).toContain('coin_promotion_tiers');
      expect(sql).toContain('generate_series(1, 20)');
      expect(sql).toContain('WHEN s.step_num = 1 THEN 48');
      expect(sql).toContain('WHEN s.step_num = 20 THEN 1');
      expect(sql).toContain('CAMPAIGN_PRICING_NOT_CONFIGURED');
      expect(sql).toContain('CAMPAIGN_EXECUTION_PENDING_PACKAGE4');
      expect(sql).toContain('admin_set_keep_showroom_active');
      expect(sql).toContain('keep_showroom_active');
      expect(sql).not.toContain("THEN '/subscription'");
    });

    it('routes /wallet uses 3 primary sections, /wallet/purchase has volume slider & FileDropzone, and /activity masks internal notes', () => {
      const walletSrc = readProjectFile('src/routes/wallet.tsx');
      const purchaseSrc = readProjectFile('src/routes/wallet_.purchase.tsx');
      const routeTreeSrc = readProjectFile('src/routeTree.gen.ts');
      const activitySrc = readProjectFile('src/routes/activity.tsx');

      expect(walletSrc).toContain('wallet-overview-heading');
      expect(walletSrc).toContain('promotion-tuner-heading');
      expect(walletSrc).toContain('campaign-studio-heading');
      expect(walletSrc).toContain('to="/wallet/purchase"');
      expect(walletSrc).toContain('to="/activity"');
      expect(walletSrc).not.toMatch(/marketplace subscriptions/i);

      expect(purchaseSrc).toContain("createFileRoute('/wallet_/purchase')");
      expect(routeTreeSrc).toContain("fullPath: '/wallet/purchase'");
      expect(purchaseSrc).toContain('FileDropzone');
      expect(purchaseSrc).toContain('Bank verification is in progress');
      expect(purchaseSrc).toContain('Coins are credited only after verified bank settlement');

      // Ensure customer /activity never renders internal review notes or staff verification references
      expect(activitySrc).not.toContain('verification_notes');
      expect(activitySrc).not.toContain('bank_settlement_reference');
      expect(activitySrc).not.toContain('claimed_by');
    });

    it('MetallicPromotionRing registry covers every ring key referenced in 0113', () => {
      for (const ringKey of ['classic_gold', 'engraved_gold', 'rose_gold', 'gold_dark']) {
        expect(PROMOTIONAL_RING_STYLES.some((s) => s.key === ringKey)).toBe(true);
        const style = getRingStyle(ringKey);
        expect(style).toBeTruthy();
        expect(style?.frameClass).toBeTruthy();
      }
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
