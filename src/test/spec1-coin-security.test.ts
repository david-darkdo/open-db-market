import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  calculateBankVerificationDiscrepancy,
  calculateCustomCoinPurchase,
  describeCoinTransaction,
} from '@/lib/coins';

describe('Zitro Coin Spec 1: 1:1 Accounting, Purchases, Discrepancy, Lots & Security', () => {
  describe('1:1 Whole-Coin Custom Purchase Calculator', () => {
    it('computes exact NGN multiples at ₦50/coin with zero bonus and no max cap', () => {
      const sample = calculateCustomCoinPurchase({
        mode: 'by_amount',
        inputValue: 7500,
        pricePerCoin: 50,
        minCoins: 20,
        currencySymbol: '₦',
      });
      expect(sample).toEqual({ valid: true, coins: 150, amount: 7500 });

      const large = calculateCustomCoinPurchase({
        mode: 'by_coins',
        inputValue: 3000,
        pricePerCoin: 50,
        minCoins: 20,
        currencySymbol: '₦',
      });
      expect(large).toEqual({ valid: true, coins: 3000, amount: 150000 });
    });

    it('rejects non-divisible fiat amounts without silent rounding or flooring', () => {
      const res = calculateCustomCoinPurchase({
        mode: 'by_amount',
        inputValue: 7525,
        pricePerCoin: 50,
        minCoins: 20,
        currencySymbol: '₦',
      });
      expect(res.valid).toBe(false);
      expect(res.error).toMatch(/exact multiple/i);
    });

    it('enforces 20-coin minimum purchase', () => {
      const belowMin = calculateCustomCoinPurchase({
        mode: 'by_coins',
        inputValue: 19,
        pricePerCoin: 50,
        minCoins: 20,
        currencySymbol: '₦',
      });
      expect(belowMin.valid).toBe(false);
      expect(belowMin.error).toMatch(/Minimum purchase is 20/i);
    });

    it('supports fractional fiat rate ($0.10/coin for US) without floating point drift', () => {
      const validUsd = calculateCustomCoinPurchase({
        mode: 'by_amount',
        inputValue: 10,
        pricePerCoin: 0.1,
        minCoins: 20,
        currencySymbol: '$',
      });
      expect(validUsd).toEqual({ valid: true, coins: 100, amount: 10 });

      const badUsd = calculateCustomCoinPurchase({
        mode: 'by_amount',
        inputValue: 10.05,
        pricePerCoin: 0.1,
        minCoins: 20,
        currencySymbol: '$',
      });
      expect(badUsd.valid).toBe(false);
    });
  });

  describe('Bank Verification Discrepancy, Flooring & Dual Review Thresholds', () => {
    it('floors verified bank amounts into whole coins and preserves uncredited fiat remainder', () => {
      const preview = calculateBankVerificationDiscrepancy({
        expectedAmount: 7500,
        expectedCoins: 150,
        lockedRatePerCoin: 50,
        verifiedAmount: 7535,
        currencyCode: 'NGN',
      });
      expect(preview.calculatedCoins).toBe(150);
      expect(preview.uncreditedFiatRemainder).toBe(35);
      expect(preview.discrepancyCoins).toBe(0);
      expect(preview.discrepancyReviewRequired).toBe(false);
      expect(preview.requiresSecondReview).toBe(false);
    });

    it('triggers non-blocking review flag only when absolute discrepancy exceeds 20 coins', () => {
      const withinThreshold = calculateBankVerificationDiscrepancy({
        expectedAmount: 7500,
        expectedCoins: 150,
        lockedRatePerCoin: 50,
        verifiedAmount: 6500, // 130 coins => -20
        currencyCode: 'NGN',
      });
      expect(withinThreshold.discrepancyCoins).toBe(-20);
      expect(withinThreshold.discrepancyReviewRequired).toBe(false);

      const aboveThreshold = calculateBankVerificationDiscrepancy({
        expectedAmount: 7500,
        expectedCoins: 150,
        lockedRatePerCoin: 50,
        verifiedAmount: 9000, // 180 coins => +30
        currencyCode: 'NGN',
      });
      expect(aboveThreshold.discrepancyCoins).toBe(30);
      expect(aboveThreshold.discrepancyReviewRequired).toBe(true);
    });

    it('requires independent second review for NGN purchases >= 100,000', () => {
      const largeOrder = calculateBankVerificationDiscrepancy({
        expectedAmount: 100000,
        expectedCoins: 2000,
        lockedRatePerCoin: 50,
        verifiedAmount: 100000,
        currencyCode: 'NGN',
      });
      expect(largeOrder.requiresSecondReview).toBe(true);
    });
  });

  describe('Ledger Transaction Descriptions', () => {
    it('describes legacy_cleanup and coin_expiry accurately with correct direction', () => {
      const cleanup = describeCoinTransaction({
        transaction_type: 'legacy_cleanup',
        user_id: 'u1',
        beneficiary_user_id: null,
        reference: 'cleanup_1',
        metadata: { direction: 'debit' },
        status: 'completed',
      });
      expect(cleanup.label).toBe('Legacy Balance Cleanup');
      expect(cleanup.isCredit).toBe(false);

      const expiry = describeCoinTransaction({
        transaction_type: 'coin_expiry',
        user_id: 'u1',
        beneficiary_user_id: null,
        reference: 'exp_1',
        metadata: {},
        status: 'completed',
      });
      expect(expiry.label).toBe('Promotional Coin Expiry');
      expect(expiry.isCredit).toBe(false);
    });
  });

  describe('Spec 1 SQL Migrations (0100–0104, 0108) & Frontend Guardrails', () => {
    const m0100 = fs.readFileSync(path.resolve('drizzle/migrations/0100_spec1_p0_security_hotfixes.sql'), 'utf8');
    const m0101 = fs.readFileSync(path.resolve('drizzle/migrations/0101_spec1_isolated_legacy_cleanup.sql'), 'utf8');
    const m0102 = fs.readFileSync(path.resolve('drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql'), 'utf8');
    const m0103 = fs.readFileSync(path.resolve('drizzle/migrations/0103_spec1_purchase_lifecycle_discrepancy_and_slas.sql'), 'utf8');
    const m0104 = fs.readFileSync(path.resolve('drizzle/migrations/0104_spec1_security_definer_auth_hardening.sql'), 'utf8');
    const m0108 = fs.readFileSync(path.resolve('drizzle/migrations/0108_spec1_closure_proof_queue_and_cron_fix.sql'), 'utf8');

    it('0100 removes vulnerable auto-activation and receipt policies and fixes reconcile_wallet auth', () => {
      expect(m0100).toContain('payment_submission_security_guard');
      expect(m0100).toContain('REVOKE ALL ON FUNCTION public.run_payment_auto_approval_worker()');
      expect(m0100).toContain('REVOKE ALL ON FUNCTION public.process_pending_referral_rewards(integer)');
      expect(m0100).toContain("status = 'proof_submitted'");
    });

    it('0101 isolates legacy cleanup, freezes failed reward 0b1bddc3, configures NG=50 active and US=0.10 inactive', () => {
      expect(m0101).toContain('0b1bddc3-a763-472e-a2fe-8d27bde05e84');
      expect(m0101).toContain('is_legacy_frozen = true');
      expect(m0101).toContain('legacy_archived_no_replay');
      expect(m0101).toContain("'legacy_cleanup'");
      expect(m0101).toContain("'NG'");
      expect(m0101).toContain("'US'");
    });

    it('0102 enforces 1 wallet per account, 90d free-coin expiry, FIFO lot consumption, and 500-coin same-country purchased gifts', () => {
      expect(m0102).toContain('CREATE TABLE IF NOT EXISTS public.coin_lots');
      expect(m0102).toContain('ORDER BY is_purchased ASC, expires_at ASC NULLS LAST');
      expect(m0102).toContain('FREE_COINS_NOT_GIFTABLE');
      expect(m0102).toContain('SAME_COUNTRY_GIFT_ONLY');
      expect(m0102).toContain('ACTION_LIMIT_EXCEEDED');
      expect(m0102).toContain('DAILY_ISSUANCE_LIMIT_EXCEEDED');
    });

    it('0103 enforces unique bank reference, independent 2nd review constraint, 3-rejection hold, and SLA cron jobs', () => {
      expect(m0103).toContain('upper(btrim(bank_settlement_reference))');
      expect(m0103).toContain('verified_by <> first_reviewed_by');
      expect(m0103).toContain('uncredited_fiat_remainder');
      expect(m0103).toContain('purchase_hold = true');
      expect(m0103).toContain('process_coin_order_slas');
    });

    it('0104 hardens SECURITY DEFINER caller trust with _is_trusted_backend()', () => {
      expect(m0104).toContain('CREATE OR REPLACE FUNCTION public._is_trusted_backend()');
      expect(m0104).toContain('NOT public._is_trusted_backend()');
      expect(m0104).not.toContain("current_user IN ('postgres'");
      expect(m0104).not.toContain("current_user NOT IN ('postgres'");
    });

    it('0108 fixes proof queue RPC, payment_reviewer isolation, reservation expiry cron, and proof submission notifications', () => {
      expect(m0108).toContain('CREATE OR REPLACE FUNCTION public.admin_list_coin_purchase_orders');
      expect(m0108).toContain('public.is_payment_reviewer()');
      expect(m0108).toContain("AND g.role = 'support' AND g.is_active = true");
      expect(m0108).toContain('CREATE OR REPLACE FUNCTION public.release_expired_coin_reservations()');
      expect(m0108).toContain('NOT public._is_trusted_backend()');
      expect(m0108).toContain("'coin_purchase_proof_submitted'");
    });

    it('uses admin_list_coin_purchase_orders RPC cleanly without non-existent profiles.email embeds', () => {
      const coinsSrc = fs.readFileSync(path.resolve('src/lib/coins.ts'), 'utf8');
      const adminCoinsSrc = fs.readFileSync(path.resolve('src/routes/admin.coins.tsx'), 'utf8');
      const coinsFnSrc = fs.readFileSync(path.resolve('src/lib/coins.functions.ts'), 'utf8');
      const adminIndexSrc = fs.readFileSync(path.resolve('src/routes/admin.index.tsx'), 'utf8');

      expect(coinsSrc).toContain("supabase.rpc('admin_list_coin_purchase_orders'");
      expect(coinsSrc).not.toContain('profiles:user_id(display_name, email)');
      expect(adminCoinsSrc).toContain('isOrdersError');
      expect(adminCoinsSrc).toContain("isUuid ? q.or");
      expect(coinsFnSrc).toContain("rpc('get_my_coin_admin_access')");
      expect(adminIndexSrc).toContain('Coin Purchase Proofs');
    });

    it('removes stale copy and retires /subscription customer checkout in favor of /wallet', () => {
      const m0111 = fs.readFileSync(
        path.resolve('drizzle/migrations/0111_spec2_pkg1_retire_subscription_checkout_and_10coin_rule.sql'),
        'utf8'
      );
      const subSrc = fs.readFileSync(path.resolve('src/routes/subscription.tsx'), 'utf8');
      const subFnSrc = fs.readFileSync(path.resolve('src/lib/subscription.functions.ts'), 'utf8');
      const headerSrc = fs.readFileSync(path.resolve('src/components/SiteHeader.tsx'), 'utf8');
      const profileSrc = fs.readFileSync(path.resolve('src/routes/profile.tsx'), 'utf8');
      const walletSrc = fs.readFileSync(path.resolve('src/routes/wallet.tsx'), 'utf8');
      const referralsSrc = fs.readFileSync(path.resolve('src/routes/referrals.tsx'), 'utf8');
      const authSrc = fs.readFileSync(path.resolve('src/routes/auth.tsx'), 'utf8');
      const giftSrc = fs.readFileSync(path.resolve('src/components/CoinGiftModal.tsx'), 'utf8');

      expect(m0111).toContain("activity_key = 'subscription_coin_contribution'");
      expect(m0111).toContain('SUBSCRIPTION_CHECKOUT_RETIRED');
      expect(m0111).toContain('DROP POLICY IF EXISTS "owner creates submission" ON public.payment_submissions');

      expect(subSrc).not.toContain('createPaymentSubmissionFn');
      expect(subSrc).not.toContain('reserveCoinsForSubscription');
      expect(subSrc).not.toContain("'1012345678'");
      expect(subSrc).toContain('/wallet');
      expect(subFnSrc).toContain('SUBSCRIPTION_CHECKOUT_RETIRED');

      expect(headerSrc).not.toContain('to="/subscription"');
      expect(profileSrc).not.toContain('to="/subscription"');
      expect(walletSrc).not.toContain('to="/subscription"');
      expect(referralsSrc).not.toContain('/subscription');

      expect(authSrc).not.toContain('+100 bonus Zitro Coins');
      expect(giftSrc).not.toContain('50000');
      expect(giftSrc).toContain('max={500}');
    });
  });
});
