import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  buildMarketerAcquisitionLink,
  buildMarketersReportCsv,
  EARNING_STATUS_META,
  formatMarketerMoney,
  MILESTONE_LABELS,
  normalizeMarketerCodeInput,
  STAGE_META,
} from '@/lib/marketers';
import { ADMIN_NAV, ADMIN_NAV_SECTIONS } from '@/lib/admin';

const readRepoFile = (relPath: string) =>
  fs.readFileSync(path.resolve(__dirname, '../..', relPath), 'utf8');

const migration0055Sql = readRepoFile(
  'drizzle/migrations/0055_phase_5_marketer_acquisition_and_crm.sql'
);
const marketerRouteSrc = readRepoFile('src/routes/marketer.tsx');
const marketerModalSrc = readRepoFile(
  'src/components/marketer/MarketerBusinessDetailModal.tsx'
);
const adminMarketersSrc = readRepoFile('src/routes/admin.marketers.tsx');
const adminDrawerSrc = readRepoFile(
  'src/components/admin/AdminMarketerDetailDrawer.tsx'
);
const rootRouteSrc = readRepoFile('src/routes/__root.tsx');
const authRouteSrc = readRepoFile('src/routes/auth.tsx');
const authCallbackSrc = readRepoFile('src/routes/auth.callback.tsx');
const siteHeaderSrc = readRepoFile('src/components/SiteHeader.tsx');
const profileRouteSrc = readRepoFile('src/routes/profile.tsx');

describe('Phase 5 — Marketer Acquisition, Performance CRM & Admin Command Center', () => {
  describe('1. Migration 0055 Schema, Immutability & Financial Isolation Contracts', () => {
    it('defines all 13 core marketer tables with strict RLS enabled', () => {
      const expectedTables = [
        'marketer_profiles',
        'marketer_link_visits',
        'marketer_contracts',
        'marketer_compensation_rules',
        'marketer_user_attributions',
        'marketer_business_attributions',
        'marketer_milestones',
        'marketer_earnings',
        'marketer_payment_requests',
        'marketer_payouts',
        'marketer_fraud_flags',
        'marketer_crm_notes',
        'marketer_audit_logs',
      ];
      for (const tbl of expectedTables) {
        expect(migration0055Sql).toContain(
          `CREATE TABLE IF NOT EXISTS public.${tbl}`
        );
        expect(migration0055Sql).toContain(
          `ALTER TABLE public.${tbl} ENABLE ROW LEVEL SECURITY`
        );
      }
    });

    it('enforces single active 30-day contract, one marketer per business, and immutable payout/audit/earning snapshots', () => {
      expect(migration0055Sql).toContain('idx_marketer_contracts_one_active');
      expect(migration0055Sql).toContain(
        'seller_id uuid NOT NULL UNIQUE REFERENCES public.sellers(id)'
      );
      expect(migration0055Sql).toContain(
        'milestone_id uuid NOT NULL UNIQUE REFERENCES public.marketer_milestones(id)'
      );
      expect(migration0055Sql).toContain('trg_marketer_audit_immutable');
      expect(migration0055Sql).toContain('trg_marketer_payouts_immutable');
      expect(migration0055Sql).toContain('SNAPSHOT_IMMUTABLE');
    });

    it('keeps marketer cash economy completely isolated from Zitro Coins & referral rewards', () => {
      expect(migration0055Sql).not.toMatch(/INSERT INTO public\.wallets/i);
      expect(migration0055Sql).not.toMatch(
        /INSERT INTO public\.coin_transactions/i
      );
      expect(migration0055Sql).not.toMatch(
        /INSERT INTO public\.referral_rewards/i
      );
      expect(migration0055Sql).not.toMatch(
        /UPDATE public\.referral_attributions/i
      );
    });

    it('enforces zero hardcoded payout amounts and skips unconfigured rules cleanly', () => {
      expect(migration0055Sql).toContain('earning_skipped_unconfigured_rule');
      expect(migration0055Sql).toContain(
        'IF v_rule.id IS NULL OR NOT v_rule.is_enabled OR v_rule.amount IS NULL OR v_rule.amount <= 0 THEN'
      );
    });

    it('keeps private fraud flags strictly admin-only and excluded from marketer-facing queries', () => {
      expect(migration0055Sql).toContain('marketer_fraud_admin_only_read');
      expect(migration0055Sql).toContain("AND n.visibility = 'shared_with_marketer'");

      const marketerDashStart = migration0055Sql.indexOf(
        'CREATE OR REPLACE FUNCTION public.get_my_marketer_dashboard('
      );
      const marketerDashEnd = migration0055Sql.indexOf(
        'CREATE OR REPLACE FUNCTION public.list_my_marketer_businesses('
      );
      const dashSql = migration0055Sql.slice(
        marketerDashStart,
        marketerDashEnd
      );
      expect(dashSql).not.toContain('marketer_fraud_flags');

      const detailStart = migration0055Sql.indexOf(
        'CREATE OR REPLACE FUNCTION public.get_my_marketer_business_detail('
      );
      const detailEnd = migration0055Sql.indexOf(
        'CREATE OR REPLACE FUNCTION public.add_my_marketer_business_note('
      );
      const detailSql = migration0055Sql.slice(detailStart, detailEnd);
      expect(detailSql).not.toContain('marketer_fraud_flags');
    });

    it('locks payout requests with FOR UPDATE and guards all admin RPCs with is_admin()', () => {
      expect(migration0055Sql).toContain('FOR UPDATE');
      const adminFns = [
        'admin_search_accounts_for_marketer',
        'admin_assign_marketer',
        'admin_set_marketer_status',
        'admin_create_or_renew_marketer_contract',
        'admin_cancel_marketer_contract',
        'admin_update_marketer_compensation_rule',
        'admin_get_marketer_overview',
        'admin_get_marketer_detail',
        'admin_verify_attributed_business',
        'admin_review_marketer_milestone',
        'admin_review_marketer_earning',
        'admin_review_marketer_payment_request',
        'admin_complete_marketer_payout',
        'admin_review_marketer_fraud_flag',
        'admin_reassign_marketer_attribution',
        'admin_add_marketer_note',
      ];
      for (const fn of adminFns) {
        const idx = migration0055Sql.indexOf(
          `CREATE OR REPLACE FUNCTION public.${fn}(`
        );
        expect(idx).toBeGreaterThan(-1);
        const body = migration0055Sql.slice(idx, idx + 1500);
        expect(body).toContain('public.is_admin()');
        expect(migration0055Sql).toContain(
          `REVOKE ALL ON FUNCTION public.${fn}(`
        );
      }
    });
  });

  describe('2. Client Helpers, Taxonomy Labels & CSV Safety Contracts', () => {
    it('normalizes acquisition codes and builds clean onboarding URLs', () => {
      expect(normalizeMarketerCodeInput('  mkt-9a4b  ')).toBe('MKT-9A4B');
      expect(normalizeMarketerCodeInput('mkt!@#123')).toBe('MKT123');
      expect(buildMarketerAcquisitionLink('MKT-123456')).toContain(
        '/auth?mkt=MKT-123456'
      );
      expect(readRepoFile('src/lib/marketers.ts')).not.toMatch(
        /\.rpc\([\s\S]{0,180}\)\s*\.catch\(/
      );
    });

    it('covers all 9 CRM stages, all 9 earning states, and all 3 milestones', () => {
      expect(Object.keys(STAGE_META)).toHaveLength(9);
      expect(Object.keys(EARNING_STATUS_META)).toHaveLength(9);
      expect(Object.keys(MILESTONE_LABELS)).toEqual([
        'verified_registration',
        'six_published_products',
        'paid_subscription',
      ]);
      expect(formatMarketerMoney(15000, 'NGN')).toContain('15,000');
    });

    it('escapes spreadsheet formula prefixes safely in exported CSV reports', () => {
      const csv = buildMarketersReportCsv([
        {
          id: 'm1',
          user_id: 'u1',
          status: 'active',
          acquisition_code: 'MKT-SAFE',
          preferred_currency: 'NGN',
          assigned_at: '2026-11-16T00:00:00Z',
          display_name: '=cmd|calc',
          email: 'marketer@example.com',
          phone: null,
          current_contract_id: 'c1',
          current_period_number: 1,
          current_contract_status: 'active',
          current_contract_starts_at: '2026-11-16T00:00:00Z',
          current_contract_ends_at: '2026-12-16T00:00:00Z',
          current_contract_currency: 'NGN',
          total_businesses: 5,
          verified_businesses: 3,
          six_products_count: 2,
          paid_subs_count: 1,
          total_earned: 25000,
          unpaid_obligation: 10000,
          open_flags_count: 0,
        },
      ]);
      expect(csv).toContain(`"'=cmd|calc"`);
      expect(csv).toContain('"MKT-SAFE"');
    });
  });

  describe('3. Navigation, Global Attribution & Role-Gated UI Surfaces', () => {
    it('wires global ?mkt= attribution capture across __root, /auth, and /auth/callback', () => {
      expect(rootRouteSrc).toContain('captureMarketerFromCurrentUrl');
      expect(rootRouteSrc).toContain('syncPendingMarketerAttribution');
      expect(authRouteSrc).toContain("mkt?: string");
      expect(authRouteSrc).toContain('marketer_code');
      expect(authCallbackSrc).toContain('syncPendingMarketerAttribution');
    });

    it('gates /marketer shortcuts cleanly to assigned marketers in navigation', () => {
      expect(siteHeaderSrc).toContain('marketerAccess?.is_marketer');
      expect(siteHeaderSrc).toContain('to="/marketer"');
      expect(profileRouteSrc).toContain('marketerAccess?.is_marketer');
      expect(profileRouteSrc).toContain('to="/marketer"');
    });

    it('registers /admin/marketers inside Command Center navigation and routes', () => {
      expect(ADMIN_NAV.some((item) => item.to === '/admin/marketers')).toBe(
        true
      );
      expect(
        ADMIN_NAV_SECTIONS.some((sec) =>
          sec.items.some((item) => item.to === '/admin/marketers')
        )
      ).toBe(true);
    });

    it('implements complete Marketer Dashboard and Admin Command Center components', () => {
      expect(marketerRouteSrc).toContain("createFileRoute('/marketer')");
      expect(marketerRouteSrc).toContain('Marketer Access Required');
      expect(marketerModalSrc).toContain('fetchMyMarketerBusinessDetail');
      expect(adminMarketersSrc).toContain(
        "createFileRoute('/admin/marketers')"
      );
      expect(adminMarketersSrc).toContain('Private Admin Governance Queue');
      expect(adminDrawerSrc).toContain('adminCreateOrRenewMarketerContract');
      expect(adminDrawerSrc).toContain(
        'adminUpdateMarketerCompensationRule'
      );
    });
  });
});
