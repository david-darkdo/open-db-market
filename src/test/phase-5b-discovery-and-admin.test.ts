// @vitest-environment node
import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  computeCategorySectionQuotas,
  allocateThreeSectionDiscoveryPool,
  normalizeMarketplaceSearchQuery,
  editDistance,
  parseContextualMeasurements,
  KNOWN_LOCATION_DEFINITIONS,
  SERVICE_INTENT_KEYWORDS,
  SHOWROOM_INTENT_KEYWORDS,
} from '@/lib/discovery';

describe('Phase 5B — Marketplace Discovery Intelligence & Admin Control System', () => {
  describe('1. 30% / 30% / 40% Category Cohort Quota Engine', () => {
    it('computes exact integer quotas summing to total across all collection sizes', () => {
      // 1 item: single item allocated to exactly one section
      const q1 = computeCategorySectionQuotas(1, 'cat-1', 0);
      expect(q1.total).toBe(1);
      expect(q1.topCount + q1.middleCount + q1.extendedCount).toBe(1);

      // 2 items: 2 items allocated across sections summing to 2
      const q2 = computeCategorySectionQuotas(2, 'cat-1', 0);
      expect(q2.total).toBe(2);
      expect(q2.topCount + q2.middleCount + q2.extendedCount).toBe(2);

      // 3 items: 3 items allocated across sections summing to 3
      const q3 = computeCategorySectionQuotas(3, 'cat-1', 0);
      expect(q3.total).toBe(3);
      expect(q3.topCount + q3.middleCount + q3.extendedCount).toBe(3);

      // 10 items: 3 top (30%), 3 middle (30%), 4 extended (40%)
      const q10 = computeCategorySectionQuotas(10, 'cat-1', 0);
      expect(q10.total).toBe(10);
      expect(q10.topCount).toBe(3);
      expect(q10.middleCount).toBe(3);
      expect(q10.extendedCount).toBe(4);
      expect(q10.topCount + q10.middleCount + q10.extendedCount).toBe(10);

      // 100 items: 30 top (30%), 30 middle (30%), 40 extended (40%)
      const q100 = computeCategorySectionQuotas(100, 'cat-1', 0);
      expect(q100.total).toBe(100);
      expect(q100.topCount).toBe(30);
      expect(q100.middleCount).toBe(30);
      expect(q100.extendedCount).toBe(40);
      expect(q100.topCount + q100.middleCount + q100.extendedCount).toBe(100);
    });

    it('allocates and interleaves candidates into three distinct sections with seller cooldown', () => {
      // Mock candidates across 3 categories with multiple sellers
      const mockItems = [
        // Category A: 10 items from 5 sellers
        ...Array.from({ length: 10 }, (_, i) => ({
          id: `a-${i}`,
          categoryKey: 'Tiles',
          sellerKey: `seller-${i % 5}`,
          qualityScore: 10 - i * 0.5,
          locationTier: 1,
        })),
        // Category B: 6 items from 3 sellers
        ...Array.from({ length: 6 }, (_, i) => ({
          id: `b-${i}`,
          categoryKey: 'Doors',
          sellerKey: `seller-${(i % 3) + 5}`,
          qualityScore: 9 - i * 0.5,
          locationTier: 2,
        })),
        // Category C: 4 items from 2 sellers
        ...Array.from({ length: 4 }, (_, i) => ({
          id: `c-${i}`,
          categoryKey: 'Sanitary Ware',
          sellerKey: `seller-${(i % 2) + 8}`,
          qualityScore: 8 - i * 0.5,
          locationTier: 3,
        })),
      ];

      const allocation = allocateThreeSectionDiscoveryPool(
        mockItems,
        (item) => item,
        {
          seed: 'test-seed-1',
          sellerCooldownTarget: 5,
          maxPerSellerInShortWindow: 2,
          categoryCooldownTarget: 3,
          maxPerCategoryInWindow: 2,
        }
      );

      expect(allocation.stream.length).toBe(mockItems.length);
      expect(allocation.sections.top.length).toBeGreaterThan(0);
      expect(allocation.sections.middle.length).toBeGreaterThan(0);
      expect(allocation.sections.extended.length).toBeGreaterThan(0);

      // Verify no duplicates across the stream
      const ids = allocation.stream.map((i) => i.id);
      expect(new Set(ids).size).toBe(mockItems.length);

      // Verify category quotas are tracked
      expect(allocation.quotas.length).toBe(3);
      for (const q of allocation.quotas) {
        expect(q.topCount + q.middleCount + q.extendedCount).toBe(q.total);
      }
    });
  });

  describe('2. Natural-Language Location Extraction & Entity Intent Inference', () => {
    it('extracts explicit sovereign country mentions from query and strips them from cleanedQuery', () => {
      const qChina = normalizeMarketplaceSearchQuery('Electric motorcycle in China');
      expect(qChina.parsedLocationHint).not.toBeNull();
      expect(qChina.parsedLocationHint?.countryCode).toBe('CN');
      expect(qChina.parsedLocationHint?.countryName).toBe('China');
      expect(qChina.inferredLocation).toBe('China');
      expect(qChina.cleanedQuery.toLowerCase()).toContain('electric motorcycle');
      expect(qChina.cleanedQuery.toLowerCase()).not.toContain('in china');

      const qGermany = normalizeMarketplaceSearchQuery('solar inverter from germany');
      expect(qGermany.parsedLocationHint).not.toBeNull();
      expect(qGermany.parsedLocationHint?.countryCode).toBe('DE');
      expect(qGermany.parsedLocationHint?.countryName).toBe('Germany');
    });

    it('extracts Nigerian commercial cities and districts accurately', () => {
      const qAbuja = normalizeMarketplaceSearchQuery('porcelain tiles in abuja');
      expect(qAbuja.parsedLocationHint).not.toBeNull();
      expect(qAbuja.parsedLocationHint?.countryCode).toBe('NG');
      expect(qAbuja.parsedLocationHint?.cityName).toBe('Abuja');

      const qDeiDei = normalizeMarketplaceSearchQuery('security door dei-dei');
      expect(qDeiDei.parsedLocationHint).not.toBeNull();
      expect(qDeiDei.parsedLocationHint?.cityName).toBe('Dei-Dei');

      const qLekki = normalizeMarketplaceSearchQuery('kitchen cabinet in lekki');
      expect(qLekki.parsedLocationHint).not.toBeNull();
      expect(qLekki.parsedLocationHint?.cityName).toBe('Lekki');
      expect(qLekki.parsedLocationHint?.stateName).toBe('Lagos');
    });

    it('extracts international commercial cities added in migration 0056', () => {
      const qDubai = normalizeMarketplaceSearchQuery('luxury chandeliers in dubai');
      expect(qDubai.parsedLocationHint).not.toBeNull();
      expect(qDubai.parsedLocationHint?.countryCode).toBe('AE');
      expect(qDubai.parsedLocationHint?.cityName).toBe('Dubai');

      const qBerlin = normalizeMarketplaceSearchQuery('industrial valves in berlin');
      expect(qBerlin.parsedLocationHint).not.toBeNull();
      expect(qBerlin.parsedLocationHint?.countryCode).toBe('DE');
      expect(qBerlin.parsedLocationHint?.cityName).toBe('Berlin');
    });

    it('infers entity search tabs based on intent keywords', () => {
      // Service intent keywords
      const qPlumber = normalizeMarketplaceSearchQuery('emergency plumber in maitama');
      expect(qPlumber.inferredEntityTab).toBe('services');

      const qTiler = normalizeMarketplaceSearchQuery('bathroom tiler and installer');
      expect(qTiler.inferredEntityTab).toBe('services');

      // Provider intent keywords
      const qArtisan = normalizeMarketplaceSearchQuery('solar technician in abuja');
      expect(qArtisan.inferredEntityTab).toBe('providers');

      // Showroom intent keywords
      const qShowroom = normalizeMarketplaceSearchQuery('oniks tiles showroom');
      expect(qShowroom.inferredEntityTab).toBe('showrooms');

      // Goods/Products intent defaults to null
      const qGoods = normalizeMarketplaceSearchQuery('60x120 vitrified porcelain tiles');
      expect(qGoods.inferredEntityTab).toBeNull();
    });
  });

  describe('3. Location Hierarchy Architecture & Autocomplete', () => {
    it('contains comprehensive location definitions with sovereign country codes and coordinates', () => {
      expect(KNOWN_LOCATION_DEFINITIONS.length).toBeGreaterThan(30);

      const codes = new Set(KNOWN_LOCATION_DEFINITIONS.map((d) => d.countryCode));
      expect(codes.has('NG')).toBe(true);
      expect(codes.has('CN')).toBe(true);
      expect(codes.has('DE')).toBe(true);
      expect(codes.has('AE')).toBe(true);
      expect(codes.has('TR')).toBe(true);
      expect(codes.has('ZA')).toBe(true);
      expect(codes.has('FR')).toBe(true);
      expect(codes.has('CA')).toBe(true);
    });

    it('exports location search and resolution server functions', () => {
      const searchFuncs = fs.readFileSync(path.resolve('src/lib/search.functions.ts'), 'utf8');
      expect(searchFuncs).toContain('export const resolveLocationQueryFn');
      expect(searchFuncs).toContain('export const listCountriesFn');
      expect(searchFuncs).toContain('export const searchProductsV2Fn');
      expect(searchFuncs).toContain('export const searchServicesV2Fn');
      expect(searchFuncs).toContain('export const searchProvidersV2Fn');
      expect(searchFuncs).toContain('export const searchShowroomsV2Fn');
    });
  });

  describe('4. Discovery Refresh Hierarchy & Precedence Rules', () => {
    it('defines refresh policy hierarchy where admin override takes top precedence', () => {
      const migrationPath = path.resolve(
        'drizzle/migrations/0056_discovery_intelligence_and_admin_control.sql'
      );
      const sql = fs.readFileSync(migrationPath, 'utf8');

      // 1. Verify seller_refresh_interval_hours function hierarchy
      expect(sql).toContain('seller_refresh_interval_hours');
      expect(sql).toContain('refresh_interval_override_hours');
      expect(sql).toContain('discovery_default_refresh_interval_hours');

      // 2. Verify non-destructive refresh guarantees
      expect(sql).toContain('last_discovery_refresh_at = v_now');
      expect(sql).not.toContain('published_at = NOW()');

      // 3. Verify pg_cron bugfix in expire_due_seller_subscriptions
      expect(sql).toContain("app.subscription_activation");
    });

    it('exports admin refresh policy management server functions', () => {
      const adminFuncs = fs.readFileSync(path.resolve('src/lib/admin.functions.ts'), 'utf8');
      expect(adminFuncs).toContain('export const adminSetSellerRefreshPolicyFn');
      expect(adminFuncs).toContain('export const adminTriggerSellerRefreshFn');
    });
  });

  describe('5. Admin Command Center & Subscription Lifecycle', () => {
    it('exports all 9 required admin management and oversight functions', () => {
      const adminFuncs = fs.readFileSync(path.resolve('src/lib/admin.functions.ts'), 'utf8');
      expect(adminFuncs).toContain('export const adminListAccountsV2Fn');
      expect(adminFuncs).toContain('export const adminGetAccountDetailFn');
      expect(adminFuncs).toContain('export const adminUpdateAccountProfileFn');
      expect(adminFuncs).toContain('export const adminSetSellerNicheFn');
      expect(adminFuncs).toContain('export const adminUpdateListingTaxonomyFn');
      expect(adminFuncs).toContain('export const adminCancelSellerSubscriptionFn');
      expect(adminFuncs).toContain('export const adminSetSellerRefreshPolicyFn');
      expect(adminFuncs).toContain('export const adminTriggerSellerRefreshFn');
      expect(adminFuncs).toContain('export const adminGetDiscoveryOversightFn');
    });

    it('verifies that admin_cancel_seller_subscription supports both immediate and period_end modes', () => {
      const migrationPath = path.resolve(
        'drizzle/migrations/0056_discovery_intelligence_and_admin_control.sql'
      );
      const sql = fs.readFileSync(migrationPath, 'utf8');

      expect(sql).toContain('admin_cancel_seller_subscription');
      expect(sql).toContain("p_mode text DEFAULT 'immediate'::text");
      expect(sql).toContain("cancel_at_period_end = true");
      expect(sql).toContain("status = 'cancelled'");
    });

    it('verifies that AdminAccountDetailDrawer and AdminDiscoveryOversight components exist', () => {
      const drawerPath = path.resolve('src/components/admin/AdminAccountDetailDrawer.tsx');
      const oversightPath = path.resolve('src/components/admin/AdminDiscoveryOversight.tsx');

      expect(fs.existsSync(drawerPath)).toBe(true);
      expect(fs.existsSync(oversightPath)).toBe(true);

      const drawerContent = fs.readFileSync(drawerPath, 'utf8');
      expect(drawerContent).toContain('admin_update_account_profile');
      expect(drawerContent).toContain('admin_set_seller_niche');
      expect(drawerContent).toContain('admin_update_listing_taxonomy');
      expect(drawerContent).toContain('admin_cancel_seller_subscription');
      expect(drawerContent).toContain('admin_set_seller_refresh_policy');
      expect(drawerContent).toContain('admin_trigger_seller_refresh');

      const oversightContent = fs.readFileSync(oversightPath, 'utf8');
      expect(oversightContent).toContain('category_distribution');
      expect(oversightContent).toContain('location_distribution');
      expect(oversightContent).toContain('missing_locations');
      expect(oversightContent).toContain('taxonomy_mismatches');
      expect(oversightContent).toContain('SIMULATION_LOCATIONS');
    });
  });

  describe('6. Public Feed and Search Route Parameter Integration', () => {
    it('verifies index.tsx supports country, state, city parameters and strips defaults', () => {
      const indexPath = path.resolve('src/routes/index.tsx');
      const indexContent = fs.readFileSync(indexPath, 'utf8');

      expect(indexContent).toContain("country: z.string().default('').catch('')");
      expect(indexContent).toContain("country: ''");
      expect(indexContent).toContain('Discovery Region:');
      expect(indexContent).toContain('Worldwide');
      expect(indexContent).toContain('Nigeria 🇳🇬');
      expect(indexContent).toContain('China 🇨🇳');
      expect(indexContent).toContain('Germany 🇩🇪');
      expect(indexContent).toContain('UAE 🇦🇪');
    });

    it('verifies search.tsx supports country filter and query location override chip', () => {
      const searchPath = path.resolve('src/routes/search.tsx');
      const searchContent = fs.readFileSync(searchPath, 'utf8');

      expect(searchContent).toContain("country: z.string().default('').catch('')");
      expect(searchContent).toContain("country: ''");
      expect(searchContent).toContain('Location from query:');
      expect(searchContent).toContain('Clear location override');
      expect(searchContent).toContain('Country: {search.country}');
    });
  });
});
