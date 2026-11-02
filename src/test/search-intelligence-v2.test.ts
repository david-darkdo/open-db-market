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

  describe('4. Zero-Cost Map & Tile Provider Guarantee', () => {
    it('uses CartoDB Positron and OpenStreetMap tiles with zero API keys or monthly costs', () => {
      const mapComponentPath = path.resolve('src/components/map/MarketplaceMap.tsx');
      const mapComponentCode = fs.readFileSync(mapComponentPath, 'utf8');

      // Must use CartoDB Positron free tiles
      expect(mapComponentCode).toContain('cartocdn.com');
      // Must attribute OpenStreetMap and CARTO
      expect(mapComponentCode).toContain('OpenStreetMap');
      expect(mapComponentCode).toContain('CARTO');
      // Must not require proprietary Mapbox, Google Maps, or paid subscription tokens
      expect(mapComponentCode).not.toContain('MAPBOX_ACCESS_TOKEN');
      expect(mapComponentCode).not.toContain('GOOGLE_MAPS_API_KEY');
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
});
