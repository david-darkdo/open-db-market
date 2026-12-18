import fs from 'node:fs';
import path from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { canonicalizeRequestRedirect, shouldRunSeoDispatch } from '../server';
import {
  INDEXNOW_ENDPOINTS,
  INDEXNOW_MAX_RETRIES,
  computeIndexNowBackoffSeconds,
  parseRetryAfterSeconds,
  prepareIndexNowUrlBatch,
  submitIndexNowBatch,
  validateAndNormalizeIndexNowUrl,
} from '../lib/indexnow.server';
import { buildProductJsonLd } from '../lib/structured-data';

describe('Search Discovery Assurance & Recovery Contracts (§9)', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('redirects www and http host variants to canonical https://zitromarket.com in a single hop', () => {
    expect(canonicalizeRequestRedirect(new URL('http://zitromarket.com/'))).toBe(
      'https://zitromarket.com/'
    );
    expect(canonicalizeRequestRedirect(new URL('http://www.zitromarket.com/'))).toBe(
      'https://zitromarket.com/'
    );
    expect(canonicalizeRequestRedirect(new URL('https://www.zitromarket.com/c/doors/?page=2'))).toBe(
      'https://zitromarket.com/c/doors?page=2'
    );
    expect(canonicalizeRequestRedirect(new URL('https://zitromarket.com/p/turkish-door/?ref=bing'))).toBe(
      'https://zitromarket.com/p/turkish-door?ref=bing'
    );

    // Already canonical, API routes, localhost, and workers.dev preview hosts must NOT redirect
    expect(canonicalizeRequestRedirect(new URL('https://zitromarket.com/'))).toBeNull();
    expect(canonicalizeRequestRedirect(new URL('https://zitromarket.com/c/doors'))).toBeNull();
    expect(canonicalizeRequestRedirect(new URL('https://zitromarket.com/api/cron/seo-dispatch/'))).toBeNull();
    expect(canonicalizeRequestRedirect(new URL('http://localhost:3000/p/test'))).toBeNull();
    expect(canonicalizeRequestRedirect(new URL('http://localhost:3000/p/test/'))).toBe(
      'http://localhost:3000/p/test'
    );
    expect(canonicalizeRequestRedirect(new URL('https://zitro-market.workers.dev/'))).toBeNull();
  });

  it('cascades IndexNow across 3 gateways on HTTP 429 and halts immediately on permanent 403', async () => {
    const mockFetch = vi
      .fn()
      .mockResolvedValueOnce(
        new Response('rate limited', { status: 429, headers: { 'Retry-After': '1800' } })
      )
      .mockResolvedValueOnce(new Response('rate limited', { status: 429 }))
      .mockResolvedValueOnce(new Response('', { status: 202 }));

    vi.stubGlobal('fetch', mockFetch);

    const okResult = await submitIndexNowBatch(['https://zitromarket.com/p/armored-door-abuja'], {
      enforceCooldown: false,
      keyOverride: 'testindexnowkey123',
    });

    expect(mockFetch).toHaveBeenCalledTimes(3);
    expect(mockFetch.mock.calls.map((c) => c[0])).toEqual([...INDEXNOW_ENDPOINTS]);
    expect(okResult.accepted).toBe(true);
    expect(okResult.httpStatus).toBe(202);
    expect(okResult.endpointUsed).toBe('https://yandex.com/indexnow');

    // All gateways returning 429 preserves Retry-After metadata for DB backoff scheduling
    const throttledFetch = vi.fn().mockImplementation(
      () => new Response('too many requests', { status: 429, headers: { 'Retry-After': '2400' } })
    );
    vi.stubGlobal('fetch', throttledFetch);

    const throttled = await submitIndexNowBatch(['https://zitromarket.com/p/ceramic-floor-tile'], {
      enforceCooldown: false,
      keyOverride: 'testindexnowkey123',
    });
    expect(throttledFetch).toHaveBeenCalledTimes(3);
    expect(throttled.accepted).toBe(false);
    expect(throttled.httpStatus).toBe(429);
    expect(throttled.retryAfterSeconds).toBe(2400);

    // Permanent 403 stops failover immediately
    const forbiddenFetch = vi.fn().mockResolvedValueOnce(new Response('forbidden', { status: 403 }));
    vi.stubGlobal('fetch', forbiddenFetch);

    const forbidden = await submitIndexNowBatch(['https://zitromarket.com/p/test-forbidden'], {
      enforceCooldown: false,
      keyOverride: 'testindexnowkey123',
    });
    expect(forbiddenFetch).toHaveBeenCalledTimes(1);
    expect(forbidden.accepted).toBe(false);
    expect(forbidden.httpStatus).toBe(403);
  });

  it('computes adaptive Retry-After headers and 429-aware exponential backoff safely', () => {
    expect(INDEXNOW_MAX_RETRIES).toBe(12);
    expect(parseRetryAfterSeconds('120')).toBe(120);
    expect(parseRetryAfterSeconds('999999')).toBe(43_200);
    expect(parseRetryAfterSeconds('0')).toBeNull();
    expect(parseRetryAfterSeconds(null)).toBeNull();

    const nowMs = Date.parse('2026-12-17T20:00:00Z');
    expect(parseRetryAfterSeconds('Thu, 17 Dec 2026 20:10:00 GMT', nowMs)).toBe(600);

    expect(computeIndexNowBackoffSeconds(1, 429)).toBe(900);
    expect(computeIndexNowBackoffSeconds(2, 429)).toBe(1800);
    expect(computeIndexNowBackoffSeconds(6, 429)).toBe(28_800);
    expect(computeIndexNowBackoffSeconds(1, 503)).toBe(60);
    expect(computeIndexNowBackoffSeconds(4, 503)).toBe(480);
  });

  it('filters private routes and normalizes IndexNow URL batches strictly to canonical SITE_ORIGIN', () => {
    expect(validateAndNormalizeIndexNowUrl('https://www.zitromarket.com/p/item')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('http://zitromarket.com/p/item')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('/admin/seo')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('/search?q=tiles')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('/p/security-door-abuja/')).toBe(
      'https://zitromarket.com/p/security-door-abuja'
    );

    const batch = prepareIndexNowUrlBatch(
      [
        '/p/security-door-abuja/',
        'https://zitromarket.com/p/security-door-abuja',
        '/sell/inventory',
        'https://zitromarket.com/s/de-enreach-concept-nig-ltd',
      ],
      { enforceCooldown: false }
    );
    expect(batch).toEqual([
      'https://zitromarket.com/p/security-door-abuja',
      'https://zitromarket.com/s/de-enreach-concept-nig-ltd',
    ]);
  });

  it('builds valid Product JSON-LD with verified offer/seller and omits fabricated fields', () => {
    const priced = buildProductJsonLd({
      id: 'prod-123',
      slug: 'turkish-armored-door-abuja',
      title: 'Turkish Armored Security Door in Abuja',
      description: 'Heavy-duty galvanized steel security door stocked in Abuja, Nigeria.',
      images: ['uploads/door-primary.jpg'],
      amount: 450000,
      currencyCode: 'NGN',
      brand: 'Royal Armor',
      categoryName: 'Doors & Entryways',
      subcategoryName: 'Security Doors',
      sellerName: 'DE ENREACH CONCEPT NIG LTD',
      sellerSlug: 'de-enreach-concept-nig-ltd',
    });

    expect(priced['@type']).toBe('Product');
    expect(priced.url).toBe('https://zitromarket.com/p/turkish-armored-door-abuja');
    expect(priced.brand).toEqual({ '@type': 'Brand', name: 'Royal Armor' });
    expect(priced.offers).toMatchObject({
      '@type': 'Offer',
      priceCurrency: 'NGN',
      price: '450000',
      availability: 'https://schema.org/InStock',
      seller: {
        '@type': 'Organization',
        name: 'DE ENREACH CONCEPT NIG LTD',
        url: 'https://zitromarket.com/s/de-enreach-concept-nig-ltd',
      },
    });

    const unpriced = buildProductJsonLd({
      id: 'prod-999',
      slug: 'custom-quote-door',
      title: 'Custom Steel Frame Door',
    });
    expect(unpriced.offers).toBeUndefined();
    expect(unpriced.brand).toBeUndefined();
  });

  it('triggers SEO cron dispatch cleanly on 10-minute intervals', () => {
    expect(shouldRunSeoDispatch(Date.parse('2026-12-17T20:10:00Z'))).toBe(true);
    expect(shouldRunSeoDispatch(Date.parse('2026-12-17T20:12:00Z'))).toBe(false);
    expect(shouldRunSeoDispatch(Date.parse('2026-12-17T20:12:00Z'), '*/10 * * * *')).toBe(true);
  });

  it('verifies SQL migrations 0104, 0105, and 0106 define authoritative SEO lifecycle and ledger contracts', () => {
    const m104 = fs.readFileSync(
      path.resolve('drizzle/migrations/0104_seo_entitlement_and_lifecycle_foundation.sql'),
      'utf8'
    );
    const m105 = fs.readFileSync(
      path.resolve('drizzle/migrations/0105_seo_monitoring_and_backlog_cleanup.sql'),
      'utf8'
    );
    const m106 = fs.readFileSync(
      path.resolve('drizzle/migrations/0106_seo_monitoring_reconciliation_and_outbox_resilience.sql'),
      'utf8'
    );

    expect(m104).toContain('CREATE OR REPLACE FUNCTION public.resolve_entity_seo_state');
    expect(m104).toContain('CREATE OR REPLACE FUNCTION public.resolve_public_url_lifecycle');
    expect(m104).toContain('CREATE OR REPLACE FUNCTION public.get_sitemap_eligible_inventory_v1');
    expect(m104).toContain('CREATE OR REPLACE FUNCTION public.get_active_taxonomy_counts_v1');
    expect(m105).toContain('CREATE TABLE IF NOT EXISTS public.seo_reconciliation_runs');
    expect(m105).toContain('CREATE OR REPLACE FUNCTION public.triage_seo_discovery_outbox');

    expect(m106).toContain('CREATE TABLE IF NOT EXISTS public.seo_url_discovery_ledger');
    expect(m106).toContain('CREATE OR REPLACE FUNCTION public.sync_seo_url_discovery_ledger');
    expect(m106).toContain('CREATE OR REPLACE FUNCTION public.get_seo_discovery_monitoring_summary');
    expect(m106).toContain('CREATE OR REPLACE FUNCTION public.update_ledger_bing_inspections');
    expect(m106).toContain('attempts < 12');
    expect(m106).toContain('v_status_code = 429');
  });
});
