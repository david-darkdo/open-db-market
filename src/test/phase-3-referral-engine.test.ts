import { describe, it, expect, beforeEach } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  normalizeReferralCodeInput,
  storeReferralAttribution,
  getStoredReferralAttribution,
  clearStoredReferralAttribution,
  formatMilestoneLabel,
  buildReferralShareMessage,
} from '@/lib/referrals';

const migrationPath = path.resolve(
  __dirname,
  '../../drizzle/migrations/0052_phase_3_referral_and_onboarding_engine.sql',
);
const migrationSql = fs.readFileSync(migrationPath, 'utf8');

describe('Phase 3 Referral, Business Onboarding, Attribution & Reward Engine', () => {
  describe('1. Referral Code & Share Link Utilities (src/lib/referrals.ts)', () => {
    beforeEach(() => {
      if (typeof window !== 'undefined' && window.localStorage) {
        window.localStorage.clear();
      }
    });

    it('normalizes referral code inputs (trims spaces, uppercases, strips non-alphanumeric except dash)', () => {
      expect(normalizeReferralCodeInput('  zm-8k4p2q  ')).toBe('ZM-8K4P2Q');
      expect(normalizeReferralCodeInput('zm-ab12cd!')).toBe('ZM-AB12CD');
      expect(normalizeReferralCodeInput('')).toBe('');
      expect(normalizeReferralCodeInput(null)).toBe('');
    });

    it('builds WhatsApp referral share links with prefilled invitation message and referral code', () => {
      const { shareText, whatsappUrl } = buildReferralShareMessage(
        'https://zitromarket.com/auth?ref=ZM-9X8Y7Z',
        'ZM-9X8Y7Z',
      );
      expect(shareText).toContain('https://zitromarket.com/auth?ref=ZM-9X8Y7Z');
      expect(shareText).toContain('ZM-9X8Y7Z');
      expect(whatsappUrl).toContain('https://wa.me/?text=');
      const decoded = decodeURIComponent(whatsappUrl.replace('https://wa.me/?text=', ''));
      expect(decoded).toContain('https://zitromarket.com/auth?ref=ZM-9X8Y7Z');
    });

    it('persists, reads, and clears pending pre-registration referral attribution in localStorage', () => {
      const saved = storeReferralAttribution('zm-test99', 'link', '/auth');
      expect(saved).not.toBeNull();
      expect(saved?.code).toBe('ZM-TEST99');
      expect(saved?.method).toBe('link');

      const readBack = getStoredReferralAttribution();
      expect(readBack?.code).toBe('ZM-TEST99');
      expect(readBack?.landingPath).toBe('/auth');

      const manualOverride = storeReferralAttribution('zm-manual', 'manual_code', '/auth');
      expect(manualOverride?.code).toBe('ZM-MANUAL');
      expect(getStoredReferralAttribution()?.method).toBe('manual_code');

      clearStoredReferralAttribution();
      expect(getStoredReferralAttribution()).toBeNull();
    });

    it('expires stale referral attributions older than the 14-day TTL', () => {
      const expiredPayload = {
        code: 'ZM-EXPIRE',
        method: 'link',
        landingPath: '/auth',
        capturedAt: Date.now() - 15 * 24 * 60 * 60 * 1000,
      };
      window.localStorage.setItem(
        'zitromarket:referral_attribution:v1',
        JSON.stringify(expiredPayload),
      );
      expect(getStoredReferralAttribution()).toBeNull();
    });

    it('formats milestone labels clearly', () => {
      expect(formatMilestoneLabel('registered')).toBe('Account Registered');
      expect(formatMilestoneLabel('profile_completed')).toBe('Business Profile Completed');
      expect(formatMilestoneLabel('onboarding_6_products')).toBe('6 Active Products Published');
      expect(formatMilestoneLabel('subscription_confirmed')).toBe('Confirmed Paid Subscription');
    });
  });

  describe('2. Migration 0052 Schema, Commercial Defaults & Security Hardening', () => {
    it('creates all 7 authoritative Phase 3 referral tables with RLS enabled', () => {
      const expectedTables = [
        'referral_codes',
        'referral_link_visits',
        'referral_attributions',
        'referral_milestones',
        'referral_reward_rules',
        'referral_rewards',
        'referral_audit_logs',
      ];
      for (const table of expectedTables) {
        expect(migrationSql).toContain(`CREATE TABLE IF NOT EXISTS public.${table}`);
        expect(migrationSql).toContain(`ALTER TABLE public.${table} ENABLE ROW LEVEL SECURITY;`);
      }
    });

    it('seeds all 8 commercial reward rules disabled and at 0 coins by default (no invented commercial values)', () => {
      const expectedRuleKeys = [
        'registered_referrer',
        'registered_referred_user',
        'profile_completed_referrer',
        'profile_completed_referred_user',
        'onboarding_6_products_referrer',
        'onboarding_6_products_referred_user',
        'subscription_confirmed_referrer',
        'subscription_confirmed_referred_user',
      ];
      for (const key of expectedRuleKeys) {
        expect(migrationSql).toContain(`'${key}'`);
      }
      expect(migrationSql).toContain(`0, false, 6, true, 0`);
    });

    it('enforces self-referral prohibition and one-referrer-per-user constraints at the database level', () => {
      expect(migrationSql).toContain(
        'CONSTRAINT referral_attributions_referred_user_uq UNIQUE (referred_user_id)',
      );
      expect(migrationSql).toContain(
        'CONSTRAINT referral_attributions_no_self_referral CHECK (referred_user_id <> referrer_user_id)',
      );
      expect(migrationSql).toContain('SELF_REFERRAL_FORBIDDEN');
    });

    it('enforces milestone idempotency and reward idempotency via unique constraints', () => {
      expect(migrationSql).toContain(
        'CONSTRAINT referral_milestones_user_key_uq UNIQUE (referred_user_id, milestone_key)',
      );
      expect(migrationSql).toContain(
        'CONSTRAINT referral_rewards_user_milestone_role_uq UNIQUE (referred_user_id, milestone_key, recipient_role)',
      );
      expect(migrationSql).toContain(
        'CONSTRAINT referral_rewards_idempotency_uq UNIQUE (idempotency_key)',
      );
    });

    it('credits referral and onboarding rewards into the existing unified Zitro Coin Wallet via public.credit_coins', () => {
      expect(migrationSql).toContain('public.credit_coins(');
      expect(migrationSql).toContain("'system_promotions'");
      expect(migrationSql).toContain("'referral_reward'");
      expect(migrationSql).toContain("'onboarding_reward'");
    });

    it('supports auditable reward reversals via admin_reverse_referral_reward without deleting ledger rows', () => {
      expect(migrationSql).toContain('CREATE OR REPLACE FUNCTION public.admin_reverse_referral_reward(');
      expect(migrationSql).toContain("'reversal'");
      expect(migrationSql).toContain("status = 'reversed'");
    });

    it('pins search_path = public, pg_temp on every SECURITY DEFINER function and revokes direct table writes', () => {
      const definerCount = (
        migrationSql.match(/SECURITY DEFINER\s+SET search_path = public, pg_temp/g) || []
      ).length;
      expect(definerCount).toBeGreaterThanOrEqual(19);
      expect(migrationSql).toContain('REVOKE ALL ON public.referral_codes FROM PUBLIC, anon, authenticated;');
      expect(migrationSql).toContain('REVOKE ALL ON public.referral_rewards FROM PUBLIC, anon, authenticated;');
    });

    it('strictly respects Phase 3 boundaries (no Phase 4 comments/gifting or Phase 5 marketer CRM tables)', () => {
      expect(migrationSql).not.toContain('CREATE TABLE IF NOT EXISTS public.marketers');
      expect(migrationSql).not.toContain('CREATE TABLE IF NOT EXISTS public.listing_comments');
    });
  });

  describe('3. Frontend Routes & Admin Command Center Integration', () => {
    it('registers /referrals and /admin/referrals in routeTree.gen.ts and navigation', () => {
      const routeTree = fs.readFileSync(path.resolve(__dirname, '../routeTree.gen.ts'), 'utf8');
      expect(routeTree).toContain("import { Route as ReferralsRouteImport } from './routes/referrals'");
      expect(routeTree).toContain(
        "import { Route as AdminReferralsRouteImport } from './routes/admin.referrals'",
      );

      const siteHeader = fs.readFileSync(
        path.resolve(__dirname, '../components/SiteHeader.tsx'),
        'utf8',
      );
      expect(siteHeader).toContain('to="/referrals"');
      expect(siteHeader).toContain('Referrals & Rewards');

      const adminLib = fs.readFileSync(path.resolve(__dirname, '../lib/admin.ts'), 'utf8');
      expect(adminLib).toContain("{ to: '/admin/referrals', label: 'Referrals & Onboarding' }");
    });
  });
});
