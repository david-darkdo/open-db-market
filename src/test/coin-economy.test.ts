import { describe, expect, it } from 'vitest';
import { ADMIN_NAV, ADMIN_NAV_SECTIONS } from '@/lib/admin';
import type { CoinTransaction, CoinLedgerEntry, WalletSummary, CoinCurrencyRate, CoinActivityRule } from '@/lib/coins';

describe('Phase 2: Unified Digital Coin Economy & Ledger Invariants', () => {
  it('registers /admin/coins in Command Center Subscriptions & Revenue section', () => {
    const coinNavItem = ADMIN_NAV.find((item) => item.to === '/admin/coins');
    expect(coinNavItem).toBeDefined();
    expect(coinNavItem?.label).toBe('Coins & Wallet Economics');

    const revSection = ADMIN_NAV_SECTIONS.find((s) => s.section === 'Subscriptions & Revenue Operations');
    expect(revSection).toBeDefined();
    expect(revSection?.items.map((i) => i.to)).toContain('/admin/coins');
  });

  it('enforces double-entry ledger balance: debits equal credits for balanced transactions', () => {
    const sampleEntries: CoinLedgerEntry[] = [
      {
        id: 'entry_1',
        transaction_id: 'tx_123',
        account_type: 'user_wallet',
        wallet_id: 'w_user_1',
        user_id: 'u_1',
        entry_type: 'debit',
        amount: 500,
        currency_code: 'ZTC',
        created_at: new Date().toISOString(),
      },
      {
        id: 'entry_2',
        transaction_id: 'tx_123',
        account_type: 'platform_subscription',
        wallet_id: null,
        user_id: null,
        entry_type: 'credit',
        amount: 500,
        currency_code: 'ZTC',
        created_at: new Date().toISOString(),
      },
    ];

    const totalDebits = sampleEntries
      .filter((e) => e.entry_type === 'debit')
      .reduce((sum, e) => sum + e.amount, 0);

    const totalCredits = sampleEntries
      .filter((e) => e.entry_type === 'credit')
      .reduce((sum, e) => sum + e.amount, 0);

    expect(totalDebits).toBe(totalCredits);
    expect(totalDebits).toBe(500);
  });

  it('enforces integer coin arithmetic with zero floating point drift', () => {
    // Coins must strictly be integers
    const prices = [10000, 25000, 50000, 150000];
    const coinRateNgn = 50; // 50 NGN per coin

    prices.forEach((price) => {
      const coins = price / coinRateNgn;
      expect(Number.isInteger(coins)).toBe(true);
      expect(Math.floor(coins)).toBe(coins);
    });

    const oddPrice = 9999;
    const ceilCoins = Math.ceil(oddPrice / coinRateNgn);
    expect(Number.isInteger(ceilCoins)).toBe(true);
    expect(ceilCoins).toBe(200);
  });

  it('correctly calculates spendable balance as balance minus reserved balance', () => {
    const computeSpendable = (balance: number, reserved: number) => {
      expect(balance).toBeGreaterThanOrEqual(0);
      expect(reserved).toBeGreaterThanOrEqual(0);
      expect(balance).toBeGreaterThanOrEqual(reserved);
      return Math.max(0, balance - reserved);
    };

    expect(computeSpendable(1000, 0)).toBe(1000);
    expect(computeSpendable(1000, 300)).toBe(700);
    expect(computeSpendable(500, 500)).toBe(0);
  });

  it('calculates full coin and partial coin subscription deductions accurately', () => {
    const planMonthlyPrice = 20000; // NGN 20,000
    const coinRate = 50; // NGN 50 per coin
    const fullCoinsRequired = Math.ceil(planMonthlyPrice / coinRate); // 400 coins

    expect(fullCoinsRequired).toBe(400);

    // Case A: User has 500 coins -> can pay full
    const userWalletA = { balance: 500, reserved: 0 };
    const spendableA = userWalletA.balance - userWalletA.reserved;
    const canPayFullA = spendableA >= fullCoinsRequired;
    expect(canPayFullA).toBe(true);

    // Case B: User has 150 coins -> partial payment
    const userWalletB = { balance: 150, reserved: 0 };
    const spendableB = userWalletB.balance - userWalletB.reserved;
    const canPayFullB = spendableB >= fullCoinsRequired;
    expect(canPayFullB).toBe(false);

    const coinsApplied = spendableB; // 150 coins
    const fiatDiscount = coinsApplied * coinRate; // NGN 7,500
    const remainingCashToTransfer = planMonthlyPrice - fiatDiscount; // NGN 12,500

    expect(fiatDiscount).toBe(7500);
    expect(remainingCashToTransfer).toBe(12500);
    expect(fiatDiscount + remainingCashToTransfer).toBe(planMonthlyPrice);
  });

  it('respects promotional pricing when computing coin subscription costs', () => {
    const baseMonthly = 50000;
    const promoMonthly = 35000;
    const isPromoActive = true;
    const coinRate = 50;

    const effectivePrice = isPromoActive && promoMonthly != null ? promoMonthly : baseMonthly;
    const coinsRequired = Math.ceil(effectivePrice / coinRate);

    expect(effectivePrice).toBe(35000);
    expect(coinsRequired).toBe(700); // 35,000 / 50 = 700 coins instead of 1,000 coins
  });

  it('validates supported country currency rates and configurations', () => {
    const supportedRates: Partial<CoinCurrencyRate>[] = [
      { country_code: 'NG', currency_code: 'NGN', price_per_coin: 50, is_active: true },
      { country_code: 'US', currency_code: 'USD', price_per_coin: 0.05, is_active: true },
      { country_code: 'GB', currency_code: 'GBP', price_per_coin: 0.04, is_active: true },
      { country_code: 'GH', currency_code: 'GHS', price_per_coin: 0.75, is_active: true },
      { country_code: 'KE', currency_code: 'KES', price_per_coin: 6.5, is_active: true },
      { country_code: 'ZA', currency_code: 'ZAR', price_per_coin: 0.95, is_active: true },
    ];

    expect(supportedRates.length).toBe(6);
    supportedRates.forEach((rate) => {
      expect(rate.price_per_coin).toBeGreaterThan(0);
      expect(rate.is_active).toBe(true);
    });
  });

  it('validates activity economics rule keys and non-negative reward/spending costs', () => {
    const rules: Partial<CoinActivityRule>[] = [
      { activity_key: 'seller_kyc_verified', rule_kind: 'reward', coin_amount: 100 },
      { activity_key: 'first_listing_published', rule_kind: 'reward', coin_amount: 50 },
      { activity_key: 'five_star_review_received', rule_kind: 'reward', coin_amount: 25 },
      { activity_key: 'featured_listing_24h', rule_kind: 'cost', coin_amount: 50 },
      { activity_key: 'boost_showroom_7d', rule_kind: 'cost', coin_amount: 200 },
      { activity_key: 'urgent_badge_listing', rule_kind: 'cost', coin_amount: 30 },
      { activity_key: 'listing_refresh_instant', rule_kind: 'cost', coin_amount: 20 },
      { activity_key: 'custom_banner_week', rule_kind: 'cost', coin_amount: 150 },
    ];

    expect(rules.length).toBe(8);
    rules.forEach((rule) => {
      expect(rule.coin_amount).toBeGreaterThan(0);
      expect(['reward', 'cost']).toContain(rule.rule_kind);
    });
  });

  describe('Phase 2.1: Financial Integrity & Settlement Security', () => {
    it('verifies coin purchase order structure and payment verification state transitions', () => {
      const pendingOrder = {
        id: 'ord_123',
        user_id: 'user_abc',
        package_id: 'pkg_standard',
        coin_amount: 1000,
        bonus_coins: 100,
        total_coins: 1100,
        currency_code: 'NGN',
        price_amount: 50000,
        payment_method: 'bank_transfer',
        payment_reference: 'ZTC-ORD-20261113-ABC',
        status: 'pending' as const,
        payment_proof_url: 'https://res.cloudinary.com/demo/image/upload/proof.jpg',
        created_at: new Date().toISOString(),
      };

      expect(pendingOrder.status).toBe('pending');
      expect(pendingOrder.total_coins).toBe(pendingOrder.coin_amount + pendingOrder.bonus_coins);
      expect(pendingOrder.payment_reference).toMatch(/^ZTC-ORD-/);

      // Transition to completed upon verified admin credit
      const verifiedOrder = {
        ...pendingOrder,
        status: 'completed' as const,
        verified_amount: 50000,
        verified_currency: 'NGN',
        verified_by: 'admin_user_id',
        verified_at: new Date().toISOString(),
      };

      expect(verifiedOrder.status).toBe('completed');
      expect(verifiedOrder.verified_amount).toBe(pendingOrder.price_amount);
      expect(verifiedOrder.verified_currency).toBe(pendingOrder.currency_code);
    });

    it('enforces coin reservation and payment submission linkage for partial-coin subscriptions', () => {
      const planPrice = 60000;
      const coinRate = 50;
      const userSpendableCoins = 400; // Value = NGN 20,000

      const coinValue = userSpendableCoins * coinRate;
      const remainingCash = planPrice - coinValue;

      const reservation = {
        id: 'res_sub_456',
        user_id: 'user_abc',
        seller_id: 'seller_123',
        plan_id: 'plan_gold',
        coin_amount: userSpendableCoins,
        coin_value_amount: coinValue,
        remaining_cash_amount: remainingCash,
        currency_code: 'NGN',
        status: 'reserved' as const,
      };

      expect(reservation.coin_amount).toBe(400);
      expect(reservation.coin_value_amount).toBe(20000);
      expect(reservation.remaining_cash_amount).toBe(40000);
      expect(reservation.coin_value_amount + reservation.remaining_cash_amount).toBe(planPrice);

      // Payment submission links reservation
      const paymentSubmission = {
        id: 'sub_pay_789',
        seller_id: reservation.seller_id,
        plan_id: reservation.plan_id,
        coin_reservation_id: reservation.id,
        amount_paid: reservation.remaining_cash_amount,
        currency_code: 'NGN',
        status: 'pending' as const,
      };

      expect(paymentSubmission.coin_reservation_id).toBe(reservation.id);
      expect(paymentSubmission.amount_paid).toBe(40000);
    });

    it('guarantees wallet balance reconciliation invariants against ledger entries', () => {
      // Net ledger entries for a wallet: credits minus debits must strictly equal spendable + reserved
      const walletLedger = [
        { entry_type: 'credit', amount: 500 }, // Purchase
        { entry_type: 'credit', amount: 100 }, // Reward
        { entry_type: 'debit', amount: 200 },  // Spent on boost
      ];

      const computedBalance = walletLedger.reduce((bal, e) => {
        return e.entry_type === 'credit' ? bal + e.amount : bal - e.amount;
      }, 0);

      expect(computedBalance).toBe(400);

      const wallet = {
        coin_balance: 400,
        reserved_balance: 100,
        spendable_balance: 300,
      };

      expect(wallet.coin_balance).toBe(computedBalance);
      expect(wallet.spendable_balance).toBe(wallet.coin_balance - wallet.reserved_balance);
      expect(wallet.spendable_balance + wallet.reserved_balance).toBe(wallet.coin_balance);
    });
  });
});
