import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  generateGiftIdempotencyKey,
  mapSocialRpcError,
} from '@/lib/social';
import { formatRelativeActivityTime } from '@/lib/notifications';
import { describeCoinTransaction } from '@/lib/coins';

const migration0053Path = path.resolve(
  __dirname,
  '../../drizzle/migrations/0053_phase_3_remediation_and_phase_4_social_engine.sql',
);
const migration0053Sql = fs.readFileSync(migration0053Path, 'utf8');

const siteHeaderPath = path.resolve(__dirname, '../components/SiteHeader.tsx');
const siteHeaderSrc = fs.readFileSync(siteHeaderPath, 'utf8');

describe('Phase 3 Remediation & Phase 4 Social / Notification Engine', () => {
  describe('1. Migration 0053 Security & Financial Integrity Contracts', () => {
    it('exists on disk and revokes EXECUTE from PUBLIC, anon, authenticated on trigger and internal functions', () => {
      const hardenedTriggers = [
        'trg_referral_listing_milestone()',
        'trg_referral_profile_milestone()',
        'trg_referral_subscription_milestone()',
        'handle_new_user()',
        'handle_profile_wallet_creation()',
        'hook_payment_submission_coin_settlement()',
        'audit_coin_config_change()',
        'prevent_coin_ledger_mutation()',
        'prevent_coin_transaction_mutation()',
        'notification_guard()',
      ];

      for (const fnSig of hardenedTriggers) {
        expect(migration0053Sql).toContain(`'public.${fnSig}'`);
      }
      expect(migration0053Sql).toContain(
        "EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated;', v_sig);",
      );

      expect(migration0053Sql).toContain(
        'REVOKE ALL ON FUNCTION public.spend_coins_for_activity(uuid, text, uuid, jsonb) FROM PUBLIC, anon;',
      );
      expect(migration0053Sql).toContain(
        'REVOKE ALL ON FUNCTION public.set_payment_auto_approval_config(boolean, integer, integer, integer, integer) FROM PUBLIC, anon;',
      );
    });

    it('preserves existing referral_reward_rules commercial values without resetting amounts', () => {
      // Ensure 0053 does not blindly reset commercial rule amounts to 0
      expect(migration0053Sql).not.toMatch(/UPDATE\s+public\.referral_reward_rules\s+SET\s+reward_coins\s*=\s*0/i);
    });

    it('creates isolated Phase 4 tables with RLS enabled', () => {
      const tables = [
        'notification_preferences',
        'notification_delivery_logs',
        'listing_comments',
        'listing_comment_reports',
        'coin_gifts',
        'social_moderation_audit_logs',
      ];
      for (const tbl of tables) {
        expect(migration0053Sql).toContain(`ALTER TABLE public.${tbl} ENABLE ROW LEVEL SECURITY;`);
      }
    });

    it('enforces 1-level reply nesting, idempotent double-entry coin gifting, and mandatory notification delivery', () => {
      expect(migration0053Sql).toContain('NESTED_REPLY_FORBIDDEN');
      expect(migration0053Sql).toContain('SELF_GIFT_FORBIDDEN');
      expect(migration0053Sql).toContain("RAISE EXCEPTION 'INSUFFICIENT_COINS");
      expect(migration0053Sql).toContain('coin_gifts_no_self_gift');
      expect(migration0053Sql).toContain('ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications');
      expect(migration0053Sql).toContain('IF NOT coalesce(p_is_mandatory, false)');
    });
  });

  describe('2. Social & Gifting Client Helpers (src/lib/social.ts)', () => {
    it('maps structured database RPC error codes to clear user-facing copy', () => {
      expect(mapSocialRpcError({ message: 'INSUFFICIENT_COINS: Need 100 Coins, only 20 available' }, 'Fallback')).toBe(
        'Need 100 Coins, only 20 available. Top up Zitro Coins in your Wallet first.',
      );
      expect(mapSocialRpcError({ message: 'SELF_GIFT_FORBIDDEN: Own comment' }, 'Fallback')).toBe(
        'You cannot send a coin gift to your own comment.',
      );
      expect(mapSocialRpcError({ message: 'NESTED_REPLY_FORBIDDEN: Only 1 level' }, 'Fallback')).toBe(
        'Replies are grouped one level beneath each comment.',
      );
      expect(mapSocialRpcError({ message: 'INVALID_GIFT_AMOUNT: Too high' }, 'Fallback')).toBe(
        'Please choose between 1 and 50,000 Zitro Coins.',
      );
      expect(mapSocialRpcError(null, 'Fallback')).toBe('Fallback');
    });

    it('generates distinct idempotency keys anchored to the target comment', () => {
      const cid = '12345678-90ab-cdef-1234-567890abcdef';
      const k1 = generateGiftIdempotencyKey(cid);
      const k2 = generateGiftIdempotencyKey(cid);
      expect(k1.startsWith('gift_12345678_')).toBe(true);
      expect(k1.length).toBeGreaterThanOrEqual(20);
      expect(k1).not.toBe(k2);
    });
  });

  describe('3. Coin Transaction Formatting & Activity Time (src/lib/coins.ts, src/lib/notifications.ts)', () => {
    const userA = 'aaaa1111-0000-0000-0000-000000000001';
    const userB = 'bbbb2222-0000-0000-0000-000000000002';

    it('classifies gift_sent, gift_received, and gift reversals accurately per side', () => {
      const sent = describeCoinTransaction(
        {
          transaction_type: 'gift_sent',
          user_id: userA,
          beneficiary_user_id: null,
          reference: 'Gift on listing comment',
          metadata: { recipient_display_name: 'Ada Store', note: 'Super helpful reply!' },
          status: 'completed',
        },
        userA,
      );
      expect(sent.label).toBe('Coin Gift Sent');
      expect(sent.isCredit).toBe(false);
      expect(sent.detail).toContain('To Ada Store');
      expect(sent.detail).toContain('"Super helpful reply!"');

      const received = describeCoinTransaction(
        {
          transaction_type: 'gift_received',
          user_id: userB,
          beneficiary_user_id: userB,
          reference: null,
          metadata: { sender_display_name: 'Buyer One' },
          status: 'completed',
        },
        userB,
      );
      expect(received.label).toBe('Coin Gift Received');
      expect(received.isCredit).toBe(true);
      expect(received.detail).toContain('From Buyer One');

      const reversalDebit = describeCoinTransaction(
        {
          transaction_type: 'reversal',
          user_id: userB,
          beneficiary_user_id: userB,
          reference: 'Reversed coin gift',
          metadata: { direction: 'debit' },
          status: 'reversed',
        },
        userB,
      );
      expect(reversalDebit.isCredit).toBe(false);

      const reversalCredit = describeCoinTransaction(
        {
          transaction_type: 'reversal',
          user_id: userA,
          beneficiary_user_id: userA,
          reference: 'Refunded coin gift',
          metadata: { direction: 'credit' },
          status: 'completed',
        },
        userA,
      );
      expect(reversalCredit.isCredit).toBe(true);
    });

    it('formats relative notification timestamps cleanly', () => {
      const nowIso = new Date().toISOString();
      const tenMinAgo = new Date(Date.now() - 10 * 60 * 1000).toISOString();
      expect(formatRelativeActivityTime(nowIso)).toBe('Just now');
      expect(formatRelativeActivityTime(tenMinAgo)).toBe('10m ago');
    });
  });

  describe('4. Header Notification Bell Integration', () => {
    it('mounts NotificationBellMenu in SiteHeader without introducing a duplicate bell icon in the top bar', () => {
      expect(siteHeaderSrc).toContain('<NotificationBellMenu />');
      expect(siteHeaderSrc).toContain('to="/activity"');
      // Only NotificationBellMenu + optional mobile menu link to /activity exist; no placeholder "Notifications coming soon" toast
      expect(siteHeaderSrc).not.toContain('coming soon');
    });
  });
});
