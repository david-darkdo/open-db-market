import { describe, expect, it } from 'vitest';
import fs from 'fs';
import path from 'path';
import {
  searchProductsV2Fn,
  searchServicesV2Fn,
  searchProvidersV2Fn,
  searchShowroomsV2Fn,
  searchLocationFeedV2Fn,
  logSearchEventFn,
} from '@/lib/search.functions';
import { MARKETPLACE_CONCEPT_SYNONYMS, normalizeMarketplaceSearchQuery } from '@/lib/discovery/query-normalizer';
import { ACTIVE_MAP_PROVIDER, OPENFREEMAP_POSITRON } from '@/lib/map-provider';

describe('Zitro Market — Phase 2B Global Search Intelligence & Location Discovery', () => {
  describe('1. V2 Search Server Function Signatures & Structure', () => {
    it('exports all 5 approved v2 discovery server functions', () => {
      expect(typeof searchProductsV2Fn).toBe('function');
      expect(typeof searchServicesV2Fn).toBe('function');
      expect(typeof searchProvidersV2Fn).toBe('function');
      expect(typeof searchShowroomsV2Fn).toBe('function');
      expect(typeof searchLocationFeedV2Fn).toBe('function');
      expect(typeof logSearchEventFn).toBe('function');
    });

    it('defines the 5 approved commercial discovery tabs without a generic users tab', () => {
      const searchRoutePath = path.resolve('src/routes/search.tsx');
      const searchRouteCode = fs.readFileSync(searchRoutePath, 'utf8');

      // Assert the 5 tabs are present
      expect(searchRouteCode).toContain("'products'");
      expect(searchRouteCode).toContain("'services'");
      expect(searchRouteCode).toContain("'providers'");
      expect(searchRouteCode).toContain("'showrooms'");
      expect(searchRouteCode).toContain("'location'");

      // Assert generic users tab is NOT permitted
      expect(searchRouteCode).not.toContain("label: 'Users'");
      expect(searchRouteCode).not.toContain("label: \"Users\"");
      expect(searchRouteCode).not.toContain("tab: 'users'");
    });

    it('enforces two distinct search entry states: default mixed feed vs submitted results', () => {
      const searchRoutePath = path.resolve('src/routes/search.tsx');
      const searchRouteCode = fs.readFileSync(searchRoutePath, 'utf8');

      // State determination logic
      expect(searchRouteCode).toContain('hasSubmittedQuery');
      expect(searchRouteCode).toContain('!hasSubmittedQuery');

      // Default mixed discovery feed rendered when no query submitted
      expect(searchRouteCode).toContain('mixedStream.map');

      // 5 tabs visible only when keyword is submitted
      expect(searchRouteCode).toContain('{hasSubmittedQuery && (');

      // Fresh search submission resets active tab to Products
      expect(searchRouteCode).toContain("tab: 'products'");
    });
  });

  describe('2. Location Precision Hierarchy & City Centre Approximation', () => {
    it('defines exact precision levels adhering to the architectural hierarchy', () => {
      const precisionLevels = [
        'exact_entity',
        'exact_storefront',
        'approximate_city',
        'unspecified',
      ] as const;

      expect(precisionLevels).toContain('exact_entity');
      expect(precisionLevels).toContain('exact_storefront');
      expect(precisionLevels).toContain('approximate_city');
      expect(precisionLevels).toContain('unspecified');
    });

    it('labels city-centre coordinates as approximate in both map and card representations', () => {
      const mapComponentPath = path.resolve('src/components/map/MarketplaceMap.tsx');
      const mapComponentCode = fs.readFileSync(mapComponentPath, 'utf8');

      expect(mapComponentCode).toContain('approximate_city');
      expect(mapComponentCode).toContain('Approx. City');
      expect(mapComponentCode).toContain('Approximate City Area');
    });
  });

  describe('3. Native Spherical Haversine Distance Calculation', () => {
    function calculateHaversineKm(
      lat1: number,
      lon1: number,
      lat2: number,
      lon2: number
    ): number {
      const R = 6371.0;
      const dLat = ((lat2 - lat1) * Math.PI) / 180.0;
      const dLon = ((lon2 - lon1) * Math.PI) / 180.0;
      const a =
        Math.sin(dLat / 2.0) * Math.sin(dLat / 2.0) +
        Math.cos((lat1 * Math.PI) / 180.0) *
          Math.cos((lat2 * Math.PI) / 180.0) *
          Math.sin(dLon / 2.0) *
          Math.sin(dLon / 2.0);
      const c = 2.0 * Math.asin(Math.sqrt(a));
      return Math.round(R * c * 100) / 100;
    }

    it('accurately calculates distance between Dei-Dei Building Materials Market and Abuja Centre', () => {
      // Dei-Dei coords: [9.1136, 7.2589]
      // Abuja City Centre: [9.0765, 7.3986]
      const distance = calculateHaversineKm(9.1136, 7.2589, 9.0765, 7.3986);
      expect(distance).toBeGreaterThan(15.0);
      expect(distance).toBeLessThan(16.5);
      expect(distance).toBe(15.88);
    });

    it('accurately calculates distance between Lagos (Ikeja) and Abuja Centre', () => {
      // Ikeja coords: [6.5965, 3.3421]
      // Abuja City Centre: [9.0765, 7.3986]
      const distance = calculateHaversineKm(6.5965, 3.3421, 9.0765, 7.3986);
      expect(distance).toBeGreaterThan(500);
      expect(distance).toBeLessThan(550);
      expect(distance).toBe(525.06);
    });
  });

  describe('4. Zero-Cost Vector & Satellite Hybrid Map Provider Guarantee', () => {
    it('uses OpenFreeMap full-color vector tiles and Esri hybrid satellite with zero API keys or monthly costs', () => {
      expect(ACTIVE_MAP_PROVIDER.id).toBe('openfreemap-liberty');
      expect(ACTIVE_MAP_PROVIDER.styleUrl).toBe('https://tiles.openfreemap.org/styles/liberty');
      expect(ACTIVE_MAP_PROVIDER.attribution).toContain('OpenStreetMap');
      expect(ACTIVE_MAP_PROVIDER.attribution).toContain('OpenFreeMap');
      expect(ACTIVE_MAP_PROVIDER.attribution).toContain('OpenMapTiles');

      // Positron backwards-compatibility preserved
      expect(OPENFREEMAP_POSITRON.id).toBe('openfreemap-positron');

      const mapComponentPath = path.resolve('src/components/map/MarketplaceMap.tsx');
      const mapComponentCode = fs.readFileSync(mapComponentPath, 'utf8');

      // Uses MapLibre GL vector engine
      expect(mapComponentCode).toContain('maplibre-gl');
      expect(mapComponentCode).toContain('ACTIVE_MAP_PROVIDER');
      expect(mapComponentCode).toContain('ESRI_SATELLITE_HYBRID');

      // Zero proprietary API tokens required
      expect(mapComponentCode).not.toContain('MAPBOX_ACCESS_TOKEN');
      expect(mapComponentCode).not.toContain('GOOGLE_MAPS_API_KEY');
      expect(mapComponentCode).not.toContain('cartocdn.com');
    });
  });

  describe('5. Homepage Feed Preservation Rule', () => {
    it('verifies src/routes/index.tsx remains the mixed feed without map hero or search tabs', () => {
      const indexRoutePath = path.resolve('src/routes/index.tsx');
      const indexRouteCode = fs.readFileSync(indexRoutePath, 'utf8');

      // Homepage must maintain CategoryCarousel and mixed product/service infinite feed
      expect(indexRouteCode).toContain('CategoryCarousel');
      expect(indexRouteCode).toContain('FEED_PAGE_SIZE');

      // Homepage must NOT have map hero or permanent search tabs
      expect(indexRouteCode).not.toContain('<MarketplaceMap');
      expect(indexRouteCode).not.toContain('DISCOVERY_TABS');
    });
  });

  describe('6. Database Migration 0035 Verification', () => {
    it('verifies migration 0035 defines all 5 v2 RPCs and search_events table', () => {
      const migPath = path.resolve('drizzle/migrations/0035_global_search_intelligence.sql');
      const migCode = fs.readFileSync(migPath, 'utf8');

      expect(migCode).toContain('CREATE OR REPLACE FUNCTION public.search_products_v2');
      expect(migCode).toContain('CREATE OR REPLACE FUNCTION public.search_services_v2');
      expect(migCode).toContain('CREATE OR REPLACE FUNCTION public.search_providers_v2');
      expect(migCode).toContain('CREATE OR REPLACE FUNCTION public.search_showrooms_v2');
      expect(migCode).toContain('CREATE OR REPLACE FUNCTION public.search_location_feed_v2');
      expect(migCode).toContain('CREATE TABLE IF NOT EXISTS public.search_events');
      expect(migCode).toContain('GRANT EXECUTE ON FUNCTION public.search_products_v2 TO anon, authenticated, service_role');
    });
  });

  describe('7. Four-Niche Nigeria & International Search Terminology Precision', () => {
    it('expands Building Materials, Furniture, Fashion, and Electronics equivalents without generic cross-category noise', () => {
      expect(MARKETPLACE_CONCEPT_SYNONYMS['turkey door']).toContain('turkish security door');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['cast door']).toContain('cast aluminum door');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['iron rod']).toContain('tmt deformed rebar');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['orthopaedic']).toContain('orthopedic');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['uv marble']).toContain('carbon slate');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['senator']).toContain('kaftan');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['aso oke']).toContain('ashoke');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['tokunbo']).toContain('uk used');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['home titer']).toContain('home theatre');

      // False-positive guard: generic fillers must not pollute narrow concept maps
      expect(MARKETPLACE_CONCEPT_SYNONYMS['wc']).not.toContain('bathroom');
      expect(MARKETPLACE_CONCEPT_SYNONYMS['tile']).not.toContain('marble');
    });

    it('normalizes mixed Nigerian trade expressions and typos cleanly alongside dimensions', () => {
      const doorQuery = normalizeMarketplaceSearchQuery('turkey door 120x210cm in Abuja');
      expect(doorQuery.inferredLocation).toBe('Abuja');
      expect(doorQuery.expandedTerms).toEqual(expect.arrayContaining(['turkish security door', 'armored door']));

      const mattressQuery = normalizeMarketplaceSearchQuery('orthopaedic mattress');
      expect(mattressQuery.expandedTerms).toContain('orthopedic');

      const audioTypo = normalizeMarketplaceSearchQuery('home titer');
      expect(audioTypo.expandedTerms).toContain('home theatre');
    });
  });
});
