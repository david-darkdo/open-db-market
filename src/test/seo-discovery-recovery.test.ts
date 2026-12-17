import { describe, expect, it } from 'vitest';
import { diversifyMarketplaceStream } from '../lib/discovery/diversify';
import {
  buildLocationLandingCopy,
  buildLocationLandingHead,
  type LocationLandingData,
} from '../lib/location-seo.functions';
import { clearSitemapInventoryCache, parseSitemapPartitionName } from '../lib/sitemap.server';

function makeLocationData(overrides: Partial<LocationLandingData> = {}): LocationLandingData {
  return {
    found: true,
    status: 200,
    page_level: 'location_category',
    canonical_path: '/l/nigeria/abuja/tiles-and-slabs',
    country: {
      code: 'NG',
      name: 'Nigeria',
      slug: 'nigeria',
      currency_code: 'NGN',
      is_discovery_enabled: true,
    },
    location: {
      entity_type: 'city',
      entity_id: 'b3b79611-9b8d-44d6-a037-b76bc97acee5',
      name: 'Abuja',
      slug: 'abuja',
      latitude: 9.05785,
      longitude: 7.49508,
      region_name: 'Abuja (FCT)',
      region_slug: 'fct-abuja',
      metro_city_name: null,
      metro_city_slug: null,
    },
    category: {
      id: 'cat-1',
      name: 'Tiles & Slabs',
      slug: 'tiles-and-slabs',
    },
    subcategory: null,
    eligibility: {
      is_indexable: true,
      ineligible_reason: null,
      eligible_count: 25,
      distinct_sellers: 3,
      min_amount: 8500,
      max_amount: 65000,
      currency_code: 'NGN',
      threshold_min_listings: 3,
      threshold_min_sellers: 1,
    },
    pagination: {
      page: 1,
      limit: 24,
      total: 25,
      has_more: true,
    },
    listings: [],
    showrooms: [],
    related_subcategories: [],
    related_locations: [],
    parent_links: [],
    ...overrides,
  };
}

describe('Zitro SEO & Discovery Recovery', () => {
  it('differentiates Abuja FCT and Dei-Dei Building Materials Market copy cleanly', () => {
    const abuja = buildLocationLandingCopy(makeLocationData());
    const deiDei = buildLocationLandingCopy(
      makeLocationData({
        canonical_path: '/l/nigeria/dei-dei/tiles-and-slabs',
        location: {
          entity_type: 'city',
          entity_id: 'd31d3100-c576-4a58-a22d-c45bd9e7fe36',
          name: 'Dei-Dei',
          slug: 'dei-dei',
          latitude: 9.1136,
          longitude: 7.2589,
          region_name: 'Abuja (FCT)',
          region_slug: 'fct-abuja',
          metro_city_name: 'Abuja',
          metro_city_slug: 'abuja',
        },
      })
    );

    expect(abuja.h1).toBe('Tiles & Slabs in Abuja');
    expect(abuja.h1).not.toBe(deiDei.h1);
    expect(deiDei.h1).toContain('Dei-Dei Building Materials Market');
    expect(abuja.seoTitle).not.toBe(deiDei.seoTitle);
    expect(abuja.description).not.toBe(deiDei.description);
    expect(deiDei.intro).toContain('Dei-Dei International Building Materials Market');
    expect(abuja.intro).toContain('Abuja FCT');
  });

  it('emits noindex, follow for single-seller location_subcategory pages marked ineligible', () => {
    const thinSub = makeLocationData({
      page_level: 'location_subcategory',
      canonical_path: '/l/nigeria/dei-dei/sanitary-ware-and-bathrooms/wc-toilets',
      subcategory: {
        id: 'sub-1',
        name: 'WC Toilets',
        slug: 'wc-toilets',
      },
      eligibility: {
        is_indexable: false,
        ineligible_reason: 'below_seller_threshold',
        eligible_count: 8,
        distinct_sellers: 1,
        min_amount: 45000,
        max_amount: 180000,
        currency_code: 'NGN',
        threshold_min_listings: 3,
        threshold_min_sellers: 2,
      },
    });

    const head = buildLocationLandingHead(thinSub);
    const robotsMeta = (head.meta ?? []).find((m: any) => m.name === 'robots') as { content?: string } | undefined;
    expect(robotsMeta?.content).toBe('noindex, follow');
  });

  it('diversifies large pools rapidly without O(N^2) stalls or adjacent duplicate sellers', () => {
    const items = Array.from({ length: 800 }, (_, i) => ({
      id: `item-${i}`,
      seller_id: `seller-${i % 18}`,
      category_id: `cat-${i % 12}`,
      subcategory_id: `sub-${i % 24}`,
      quality_score: (i % 5) + 5,
      published_at: new Date(Date.now() - i * 60_000).toISOString(),
    }));

    const t0 = performance.now();
    const result = diversifyMarketplaceStream(items, { seed: 'recovery-bench' });
    const elapsedMs = performance.now() - t0;

    expect(result.length).toBe(800);
    expect(elapsedMs).toBeLessThan(350);

    const uniqueIds = new Set(result.map((r) => r.id));
    expect(uniqueIds.size).toBe(800);

    for (let i = 1; i < 40; i++) {
      expect(result[i].seller_id).not.toBe(result[i - 1].seller_id);
    }
  });

  it('supports sitemap partition parsing and cache reset cleanly', () => {
    clearSitemapInventoryCache();
    expect(parseSitemapPartitionName('locations-1.xml')).toEqual({ kind: 'locations', shard: 1 });
    expect(parseSitemapPartitionName('products-1.xml')).toEqual({ kind: 'products', shard: 1 });
    expect(parseSitemapPartitionName('showrooms-1.xml')).toEqual({ kind: 'showrooms', shard: 1 });
  });
});
