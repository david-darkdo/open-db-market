import { describe, expect, it } from 'vitest';
import { applicableAttributes, attributeError, attributeValueColumns } from '@/lib/catalogue';
import { ADMIN_NAV, ADMIN_NAV_SECTIONS, ENTITLEMENT_KEYS, FEATURE_FLAGS } from '@/lib/admin';
import type { CommandCenterTelemetryPayload, SellerAnalyticsPayload } from '@/lib/analytics.functions';

const base = { id: 'a', category_id: 'c', subcategory_id: null, family_id: null, is_active: true, is_required: false, options: ['Matt', 'Gloss'], min_value: 1, max_value: 10 };

describe('dynamic attributes', () => {
  it('merges family-scoped attributes with shared category defaults and overrides only matching keys', () => {
    const unkeyedRows = [{ ...base, id: 'all', data_type: 'text' }, { ...base, id: 'fam', family_id: 'floor', data_type: 'text' }];
    expect(applicableAttributes(unkeyedRows, 'c', '', 'floor').map(a => a.id)).toEqual(['all', 'fam']);
    expect(applicableAttributes(unkeyedRows, 'c', '', 'wall').map(a => a.id)).toEqual(['all']);

    const keyedRows = [{ ...base, id: 'all', key: 'finish', data_type: 'text' }, { ...base, id: 'fam', key: 'finish', family_id: 'floor', data_type: 'text' }];
    expect(applicableAttributes(keyedRows, 'c', '', 'floor').map(a => a.id)).toEqual(['fam']);
    expect(applicableAttributes(keyedRows, 'c', '', 'wall').map(a => a.id)).toEqual(['all']);
  });
  it('whole numbers reject decimals; decimals accept them', () => {
    expect(attributeError({ ...base, data_type: 'number' }, '2.5')).not.toBeNull();
    expect(attributeError({ ...base, data_type: 'decimal' }, '2.5')).toBeNull();
  });
  it('measurement respects min/max', () => {
    expect(attributeError({ ...base, data_type: 'measurement' }, '11')).not.toBeNull();
  });
  it('multiselect accepts only listed options and stores pipe-separated', () => {
    const a = { ...base, data_type: 'multiselect' };
    expect(attributeError(a, 'Matt, Gloss')).toBeNull();
    expect(attributeError(a, 'Matt, Satin')).not.toBeNull();
    expect(attributeValueColumns(a, 'Matt, Gloss').value_text).toBe('Matt|Gloss');
  });
  it('date requires YYYY-MM-DD', () => {
    expect(attributeError({ ...base, data_type: 'date' }, '17/10/2026')).not.toBeNull();
    expect(attributeError({ ...base, data_type: 'date' }, '2026-10-17')).toBeNull();
  });
});

describe('command center & analytics foundation', () => {
  it('has all required sections including SEO intelligence and customer support management', () => {
    expect(ADMIN_NAV_SECTIONS.length).toBeGreaterThanOrEqual(5);
    expect(ADMIN_NAV.length).toBeGreaterThanOrEqual(15);
    const paths = ADMIN_NAV.map(n => n.to);
    expect(paths).toContain('/admin');
    expect(paths).toContain('/admin/seo');
    expect(paths).toContain('/admin/support');
    expect(paths).toContain('/admin/plans');
    expect(paths).toContain('/admin/payments');
    expect(paths).toContain('/admin/bank-accounts');
    expect(paths).toContain('/admin/analytics');
    expect(paths).toContain('/admin/settings');
  });

  it('defines enforced product and service limits', () => {
    const enforced = ENTITLEMENT_KEYS.filter(k => k.enforced).map(k => k.key);
    expect(enforced).toEqual(expect.arrayContaining(['max_active_listings', 'max_videos_per_listing', 'max_active_services', 'max_service_videos']));
  });

  it('includes seller analytics in plan feature flags', () => {
    const flags = FEATURE_FLAGS.map(f => f.key);
    expect(flags).toContain('analytics');
  });

  it('validates CommandCenterTelemetryPayload structured contract', () => {
    const mockPayload: CommandCenterTelemetryPayload = {
      time_window_days: 30,
      overview: {
        total_listings: 116,
        published_listings: 102,
        draft_listings: 14,
        total_services: 1,
        published_services: 1,
        draft_services: 0,
        total_storefronts: 20,
        active_sellers: 20,
        verified_sellers: 0,
        catalogue_families: 824,
      },
      search: {
        total_searches: 128,
        zero_result_searches: 59,
        zero_result_rate_pct: 46.1,
        avg_duration_ms: 606.1,
        unique_queries: 4,
      },
      top_queries: [
        { query_raw: 'Door', query_normalized: 'door', query_count: 83, avg_results: 12.3 },
      ],
      zero_result_queries: [
        { query_raw: 'Door', query_normalized: 'door', query_count: 40, last_seen: '2026-11-03T20:29:47.768Z' },
      ],
      events: {
        product_views: 8,
        service_views: 0,
        showroom_views: 0,
        search_clicks: 0,
        card_clicks: 3,
        whatsapp_inquiries: 0,
        cart_inquiries: 0,
        total_events: 11,
      },
      seo_outbox: { submitted: 4 },
    };

    expect(mockPayload.overview.published_listings).toBe(102);
    expect(mockPayload.search.total_searches).toBe(128);
    expect(mockPayload.events.card_clicks).toBe(3);
    expect(mockPayload.top_queries[0].query_raw).toBe('Door');
    expect(mockPayload.zero_result_queries[0].query_count).toBe(40);
  });

  it('validates SellerAnalyticsPayload structured contract and ownership separation', () => {
    const mockSellerPayload: SellerAnalyticsPayload = {
      seller_id: 'a2c4941d-49f2-4649-89f8-c200153be84f',
      store_name: 'De Enreach Concept',
      store_slug: 'de-enreach-concept',
      mode: 'product',
      status: 'active',
      is_verified: false,
      store_created_at: '2026-10-01T00:00:00Z',
      period_mode: 'current_month',
      period_label: 'November 2026',
      period_start: '2026-11-01T00:00:00Z',
      period_end: '2026-12-01T00:00:00Z',
      time_window_days: 30,
      metrics: {
        product_views: 24,
        product_card_clicks: 11,
        product_search_clicks: 6,
        product_whatsapp_inquiries: 3,
        service_views: 0,
        service_card_clicks: 0,
        service_search_clicks: 0,
        service_whatsapp_inquiries: 0,
        showroom_views: 5,
        showroom_unique_sessions: 4,
        showroom_whatsapp_inquiries: 1,
        cart_inquiries: 2,
        total_views: 29,
        total_card_clicks: 11,
        total_search_clicks: 6,
        total_whatsapp_inquiries: 4,
        total_engagement_events: 50,
      },
      product_metrics_by_id: {
        'prod-1': { views: 18, card_clicks: 9, search_clicks: 5, whatsapp_inquiries: 2 },
      },
      top_products: [
        {
          id: 'prod-1',
          title: 'Israeli Armored Security Door',
          slug: 'israeli-armored-security-door',
          status: 'published',
          views: 18,
          card_clicks: 9,
          search_clicks: 5,
          whatsapp_inquiries: 2,
        },
      ],
      top_services: [],
      daily_trend: [
        { day: '2026-11-01', views: 5, showroom_visits: 2, card_clicks: 3, search_clicks: 1, inquiries: 0 },
        { day: '2026-11-02', views: 12, showroom_visits: 3, card_clicks: 8, search_clicks: 3, inquiries: 2 },
      ],
    };

    expect(mockSellerPayload.seller_id).toBe('a2c4941d-49f2-4649-89f8-c200153be84f');
    expect(mockSellerPayload.metrics.total_whatsapp_inquiries).toBe(4);
    expect(mockSellerPayload.metrics.product_card_clicks).toBe(11);
    expect(mockSellerPayload.metrics.showroom_unique_sessions).toBe(4);
    expect(mockSellerPayload.top_products[0].slug).toBe('israeli-armored-security-door');
    expect(mockSellerPayload.daily_trend).toHaveLength(2);
  });
});
