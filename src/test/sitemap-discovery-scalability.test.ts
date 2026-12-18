import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest';
import {
  fetchAllRowsPaginated,
  batchResolveSellerEntitlements,
  loadEligibleSitemapInventory,
  SitemapDatabaseError,
  SITEMAP_SHARD_SIZE,
  buildSitemapIndexEntriesFromInventory,
  parseSitemapPartitionName,
  buildUrlsetXml,
  buildSitemapIndexXml,
} from '@/lib/sitemap.server';
import {
  processDiscoveryOutboxQueue,
  computeIndexNowBackoffSeconds,
  INDEXNOW_MAX_RETRIES,
  validateAndNormalizeIndexNowUrl,
  prepareIndexNowUrlBatch,
} from '@/lib/indexnow.server';
import { Route as SitemapIndexRoute } from '@/routes/sitemap[.]xml';
import { Route as SitemapPartitionRoute } from '@/routes/sitemaps.$name';
import { Route as CronDispatchRoute } from '@/routes/api.cron.seo-dispatch';

describe('Sitemap Discovery & Scalability Architecture', () => {
  describe('1. Deterministic Multi-Batch Pagination (fetchAllRowsPaginated)', () => {
    it('paginates correctly across multiple 1,000-row chunks until finished', async () => {
      // Simulate 2,450 rows total across 3 pages: 1000 + 1000 + 450
      const totalRows = 2450;
      const allMockRows = Array.from({ length: totalRows }, (_, i) => ({
        id: `row-${i + 1}`,
        slug: `item-${i + 1}`,
      }));

      const rangeCalls: Array<{ from: number; to: number }> = [];

      const mockQueryBuilder = {
        range: vi.fn((from: number, to: number) => {
          rangeCalls.push({ from, to });
          const slice = allMockRows.slice(from, to + 1);
          return Promise.resolve({ data: slice, error: null });
        }),
      };

      const result = await fetchAllRowsPaginated(
        (from, to) => mockQueryBuilder.range(from, to),
        1000
      );

      expect(result).toHaveLength(totalRows);
      expect(result[0].id).toBe('row-1');
      expect(result[totalRows - 1].id).toBe(`row-${totalRows}`);
      // 3 pages needed: [0, 999], [1000, 1999], [2000, 2999]
      expect(rangeCalls).toHaveLength(3);
      expect(rangeCalls[0]).toEqual({ from: 0, to: 999 });
      expect(rangeCalls[1]).toEqual({ from: 1000, to: 1999 });
      expect(rangeCalls[2]).toEqual({ from: 2000, to: 2999 });
    });

    it('throws SitemapDatabaseError with context when the database query fails', async () => {
      const mockQueryBuilder = {
        range: vi.fn((_from?: number, _to?: number) =>
          Promise.resolve({
            data: null,
            error: { message: 'Database connection terminated unexpectedly' },
          })
        ),
      };

      await expect(
        fetchAllRowsPaginated((from, to) => mockQueryBuilder.range(from, to), 1000)
      ).rejects.toThrow(SitemapDatabaseError);
    });

    it('handles exactly zero rows returned on first page cleanly without error', async () => {
      const mockQueryBuilder = {
        range: vi.fn((_from?: number, _to?: number) => Promise.resolve({ data: [], error: null })),
      };

      const result = await fetchAllRowsPaginated(
        (from, to) => mockQueryBuilder.range(from, to),
        1000
      );
      expect(result).toEqual([]);
    });
  });

  describe('2. Batched Seller Entitlement & Showroom Inventory Gating', () => {
    it('resolves active subscription entitlements in O(1) precedence over legacy seller plan', async () => {
      const mockPlans = [
        {
          id: 'plan-basic',
          name: 'Basic Free',
          target_mode: 'product',
          is_active: true,
          is_default: false,
          plan_entitlements: [
            { key: 'max_active_listings', int_value: 5 },
            { key: 'max_active_services', int_value: 0 },
          ],
        },
        {
          id: 'plan-premium',
          name: 'Premium Pro',
          target_mode: 'product',
          is_active: true,
          is_default: false,
          plan_entitlements: [
            { key: 'max_active_listings', int_value: 100 },
            { key: 'max_active_services', int_value: 20 },
          ],
        },
      ];

      const mockActiveSubs = [
        {
          seller_id: 'seller-subscribed',
          plan_id: 'plan-premium',
          status: 'active',
          starts_at: '2026-01-01T00:00:00Z',
          expires_at: '2027-01-01T00:00:00Z',
        },
      ];

      const mockAllSubSellers = [{ seller_id: 'seller-subscribed' }];

      const mockSellers = [
        { id: 'seller-subscribed', status: 'active', mode: 'product', plan_id: 'plan-basic' },
        { id: 'seller-legacy', status: 'active', mode: 'product', plan_id: 'plan-basic' },
        { id: 'seller-inactive', status: 'suspended', mode: 'product', plan_id: 'plan-premium' },
      ];

      const mockSb = {
        from: vi.fn((table: string) => {
          if (table === 'plans') {
            return {
              select: () => ({
                eq: () => Promise.resolve({ data: mockPlans, error: null }),
              }),
            };
          }
          if (table === 'seller_subscriptions') {
            return {
              select: (cols: string) => {
                if (cols === 'seller_id') {
                  return {
                    range: () => Promise.resolve({ data: mockAllSubSellers, error: null }),
                  };
                }
                return {
                  eq: () => ({
                    lte: () => ({
                      gt: () => ({
                        order: () => ({
                          range: () => Promise.resolve({ data: mockActiveSubs, error: null }),
                        }),
                      }),
                    }),
                  }),
                };
              },
            };
          }
          if (table === 'sellers') {
            return {
              select: () => ({
                eq: (col: string, val: any) => ({
                  order: () => ({
                    range: () =>
                      Promise.resolve({
                        data: mockSellers.filter((s: any) => s[col] === val),
                        error: undefined,
                      }),
                  }),
                }),
              }),
            };
          }
          return {};
        }),
      } as any;

      const { eligibleProductSellers, eligibleServiceSellers } =
        await batchResolveSellerEntitlements(mockSb, '2026-06-01T00:00:00Z');

      // Seller with active subscription should be eligible for products & services
      expect(eligibleProductSellers.has('seller-subscribed')).toBe(true);
      expect(eligibleServiceSellers.has('seller-subscribed')).toBe(true);

      // Seller without subscription falls back to legacy plan (max_active_listings: 5 > 0)
      expect(eligibleProductSellers.has('seller-legacy')).toBe(true);
      // But max_active_services is 0 on basic plan
      expect(eligibleServiceSellers.has('seller-legacy')).toBe(false);

      // Suspended seller is excluded entirely
      expect(eligibleProductSellers.has('seller-inactive')).toBe(false);
    });

    it('enforces exact seller_entitlement SQL parity across subscription history and mode matching', async () => {
      const mockPlans = [
        {
          id: 'default-product-plan',
          name: 'Default Product',
          target_mode: 'product',
          is_active: true,
          is_default: true,
          plan_entitlements: [
            { key: 'max_active_listings', int_value: 3 },
            { key: 'max_active_services', int_value: 0 },
          ],
        },
        {
          id: 'default-service-plan',
          name: 'Default Service',
          target_mode: 'service',
          is_active: true,
          is_default: true,
          plan_entitlements: [
            { key: 'max_active_listings', int_value: 0 },
            { key: 'max_active_services', int_value: 5 },
          ],
        },
        {
          id: 'custom-pro-plan',
          name: 'Pro Plan',
          target_mode: 'product',
          is_active: true,
          is_default: false,
          plan_entitlements: [
            { key: 'max_active_listings', int_value: 50 },
            { key: 'max_active_services', int_value: 0 },
          ],
        },
      ];

      // Seller A: has had subscriptions before, but currently has NO active unexpired subscription
      // Under SQL step 2: NOT EXISTS in seller_subscriptions is FALSE, so seller CANNOT use s.plan_id ('custom-pro-plan')!
      // Must fall back to default product plan (3 listings).
      const mockSellers = [
        { id: 'seller-expired-sub', status: 'active', mode: 'product', plan_id: 'custom-pro-plan' },
        { id: 'service-artisan', status: 'active', mode: 'service', plan_id: null },
      ];

      const mockSb = {
        from: vi.fn((table: string) => {
          if (table === 'plans') {
            return {
              select: () => ({
                eq: () => Promise.resolve({ data: mockPlans, error: null }),
              }),
            };
          }
          if (table === 'seller_subscriptions') {
            return {
              select: (cols: string) => {
                if (cols === 'seller_id') {
                  // Seller A has historical subscription record
                  return {
                    range: () => Promise.resolve({ data: [{ seller_id: 'seller-expired-sub' }], error: null }),
                  };
                }
                return {
                  eq: () => ({
                    lte: () => ({
                      gt: () => ({
                        order: () => ({
                          // No currently active unexpired subscription
                          range: () => Promise.resolve({ data: [], error: null }),
                        }),
                      }),
                    }),
                  }),
                };
              },
            };
          }
          if (table === 'sellers') {
            return {
              select: () => ({
                eq: (col: string, val: any) => ({
                  order: () => ({
                    range: () =>
                      Promise.resolve({
                        data: mockSellers.filter((s: any) => s[col] === val),
                        error: undefined,
                      }),
                  }),
                }),
              }),
            };
          }
          return {};
        }),
      } as any;

      const { eligibleProductSellers, eligibleServiceSellers } =
        await batchResolveSellerEntitlements(mockSb, '2026-06-01T00:00:00Z');

      // Product seller falls back to default product plan (max_active_listings: 3 > 0)
      expect(eligibleProductSellers.has('seller-expired-sub')).toBe(true);
      expect(eligibleServiceSellers.has('seller-expired-sub')).toBe(false);

      // Service artisan seller gets default service plan (max_active_services: 5 > 0)
      expect(eligibleServiceSellers.has('service-artisan')).toBe(true);
      expect(eligibleProductSellers.has('service-artisan')).toBe(false);
    });

    it('excludes showrooms when seller has zero published items', () => {
      // Empty showroom inventory yields no showroom shards in index
      const inventoryNoShowrooms = {
        staticEntries: [],
        categoryEntries: [],
        productEntries: [{ loc: 'https://zitromarket.com/p/item-1' }],
        showroomEntries: [],
        serviceEntries: [],
      };

      const sitemapIndexNoShowrooms = buildSitemapIndexEntriesFromInventory(
        inventoryNoShowrooms as any
      );
      const shardUrls = sitemapIndexNoShowrooms.map((s) => s.loc);
      expect(shardUrls.some((u) => u.includes('products'))).toBe(true);
      expect(shardUrls.some((u) => u.includes('showrooms'))).toBe(false);

      // Populated showroom inventory generates showroom shard
      const inventoryWithShowrooms = {
        ...inventoryNoShowrooms,
        showroomEntries: [{ loc: 'https://zitromarket.com/s/solidas-tiles' }],
      };
      const sitemapIndexWithShowrooms = buildSitemapIndexEntriesFromInventory(
        inventoryWithShowrooms as any
      );
      const shardUrlsWithShowroom = sitemapIndexWithShowrooms.map((s) => s.loc);
      expect(shardUrlsWithShowroom.some((u) => u.includes('showrooms'))).toBe(true);
    });
  });

  describe('3. Sitemap HTTP Handlers & 503 Resiliency', () => {
    it('returns HTTP 503 with Retry-After: 120 on database error in sitemap.xml', async () => {
      const sitemapModule = await import('@/lib/sitemap.server');
      const spy = vi
        .spyOn(sitemapModule, 'loadEligibleSitemapInventory')
        .mockRejectedValueOnce(new SitemapDatabaseError('PostgreSQL pool exhausted'));

      const handler = (SitemapIndexRoute as any).options.server.handlers.GET;
      const response: Response = await handler();

      expect(response.status).toBe(503);
      expect(response.headers.get('Retry-After')).toBe('120');
      const body = await response.text();
      expect(body).toContain('Database error generating sitemap index');

      spy.mockRestore();
    });

    it('returns HTTP 503 on database error in sitemaps.$name partition handler', async () => {
      const sitemapModule = await import('@/lib/sitemap.server');
      const spy = vi
        .spyOn(sitemapModule, 'loadEligibleSitemapInventory')
        .mockRejectedValueOnce(new SitemapDatabaseError('PostgreSQL timeout'));

      const handler = (SitemapPartitionRoute as any).options.server.handlers.GET;
      const response: Response = await handler({ params: { name: 'products-1.xml' } });

      expect(response.status).toBe(503);
      expect(response.headers.get('Retry-After')).toBe('120');

      spy.mockRestore();
    });

    it('returns HTTP 404 for invalid partition names and out-of-range shards', async () => {
      const handler = (SitemapPartitionRoute as any).options.server.handlers.GET;

      // Invalid name
      const resInvalid: Response = await handler({ params: { name: 'invalid-name.xml' } });
      expect(resInvalid.status).toBe(404);

      // Out of range shard
      const sitemapModule = await import('@/lib/sitemap.server');
      const spy = vi
        .spyOn(sitemapModule, 'loadEligibleSitemapInventory')
        .mockResolvedValueOnce({
          staticEntries: [],
          categoryEntries: [],
          productEntries: [{ loc: 'https://zitromarket.com/p/item-1' }],
          showroomEntries: [],
          serviceEntries: [],
        } as any);

      const resOutOfRange: Response = await handler({
        params: { name: 'products-99.xml' },
      });
      expect(resOutOfRange.status).toBe(404);

      spy.mockRestore();
    });

    it('shards 15,000 product entries into two separate sitemaps at exactly 10,000 items', () => {
      const fifteenKProducts = Array.from({ length: 15_000 }, (_, i) => ({
        loc: `https://zitromarket.com/p/product-${i + 1}`,
      }));

      const inventory = {
        staticEntries: [],
        categoryEntries: [],
        productEntries: fifteenKProducts,
        showroomEntries: [],
        serviceEntries: [],
      };

      const indexEntries = buildSitemapIndexEntriesFromInventory(inventory as any);
      const productShards = indexEntries.filter((e) => e.loc.includes('products'));

      expect(productShards).toHaveLength(2);
      expect(productShards[0].loc).toBe('https://zitromarket.com/sitemaps/products-1.xml');
      expect(productShards[1].loc).toBe('https://zitromarket.com/sitemaps/products-2.xml');
    });
  });

  describe('4. Discovery Outbox Queue Worker & IndexNow Resilience', () => {
    it('computes exponential backoff and caps retries at dead_letter threshold', () => {
      // 1st retry: 60s
      expect(computeIndexNowBackoffSeconds(1)).toBe(60);
      // 2nd retry: 120s
      expect(computeIndexNowBackoffSeconds(2)).toBe(120);
      // 3rd retry: 240s
      expect(computeIndexNowBackoffSeconds(3)).toBe(240);
      // 6th retry: 1920s (clamped to max backoff); max transient attempts raised to 12 in 0106
      expect(computeIndexNowBackoffSeconds(6)).toBeLessThanOrEqual(3600 * 6);
      expect(INDEXNOW_MAX_RETRIES).toBe(12);
    });

    it('normalizes URLs and rejects private routes during queue processing', () => {
      expect(validateAndNormalizeIndexNowUrl('/admin/seo')).toBeNull();
      expect(validateAndNormalizeIndexNowUrl('/sell')).toBeNull();
      expect(validateAndNormalizeIndexNowUrl('/cart')).toBeNull();
      expect(validateAndNormalizeIndexNowUrl('/c/electronics')).toBe(
        'https://zitromarket.com/c/electronics'
      );
      expect(validateAndNormalizeIndexNowUrl('/p/porcelain-tile/')).toBe(
        'https://zitromarket.com/p/porcelain-tile'
      );
    });

    it('processes queue claiming with atomic RPC and rejects unsafe non-atomic fallback on error', async () => {
      const mockOutboxRows = [
        {
          id: 'outbox-1',
          canonical_url: 'https://zitromarket.com/p/porcelain-floor-tile',
          entity_type: 'product',
          attempts: 0,
        },
        {
          id: 'outbox-2',
          canonical_url: 'https://zitromarket.com/c/building-materials',
          entity_type: 'category',
          attempts: 1,
        },
      ];

      const reportedBatches: any[] = [];

      const mockSb = {
        rpc: vi.fn((fnName: string, args: any) => {
          if (fnName === 'claim_seo_discovery_queue') {
            return Promise.resolve({ data: mockOutboxRows, error: null });
          }
          if (fnName === 'report_seo_discovery_batch') {
            reportedBatches.push(args);
            return Promise.resolve({ data: null, error: null });
          }
          return Promise.resolve({ data: null, error: null });
        }),
      } as any;

      const prevKey = process.env['INDEXNOW_KEY'];
      process.env['INDEXNOW_KEY'] = 'test-key-abcdef123456';

      const originalFetch = globalThis.fetch;
      globalThis.fetch = vi.fn().mockResolvedValue({
        ok: true,
        status: 200,
        text: () => Promise.resolve(''),
      } as any);

      try {
        const report = await processDiscoveryOutboxQueue(mockSb, { batchSize: 50 });
        expect(report.claimedCount).toBe(2);
        expect(report.submittedCount).toBe(2);
        expect(report.accepted).toBe(true);
        expect(reportedBatches).toHaveLength(1);
        expect(reportedBatches[0].p_results[0].accepted).toBe(true);
        expect(reportedBatches[0].p_results[0].id).toBe('outbox-1');
      } finally {
        globalThis.fetch = originalFetch;
        if (prevKey !== undefined) {
          process.env['INDEXNOW_KEY'] = prevKey;
        } else {
          delete process.env['INDEXNOW_KEY'];
        }
      }
    });

    it('returns explicit CLAIM_FAILED error without non-atomic table fallback if claim RPC fails', async () => {
      const mockSbFailingRpc = {
        rpc: vi.fn((fnName: string) => {
          if (fnName === 'claim_seo_discovery_queue') {
            return Promise.resolve({ data: null, error: { message: 'Database connection failed' } });
          }
          return Promise.resolve({ data: null, error: null });
        }),
      } as any;

      const report = await processDiscoveryOutboxQueue(mockSbFailingRpc, { batchSize: 50 });
      expect(report.accepted).toBe(false);
      expect(report.claimedCount).toBe(0);
      expect(report.error).toContain('CLAIM_FAILED');
    });
  });

  describe('5. Scheduled Cron Worker Endpoint (/api/cron/seo-dispatch)', () => {
    const prevEnv = process.env;

    beforeEach(() => {
      process.env = {
        ...prevEnv,
        SUPABASE_URL: 'https://mock.supabase.co',
        SUPABASE_PUBLISHABLE_KEY: 'mock-anon-key',
      };
    });

    afterEach(() => {
      process.env = prevEnv;
    });

    it('rejects unauthorized requests when CRON_SECRET is configured', async () => {
      process.env['CRON_SECRET'] = 'secret-production-token-1234';

      const handler = (CronDispatchRoute as any).options.server.handlers.GET;

      // No auth header
      const unauthReq = new Request('https://zitromarket.com/api/cron/seo-dispatch');
      const resUnauth: Response = await handler({ request: unauthReq });
      expect(resUnauth.status).toBe(401);

      // Invalid Bearer token
      const wrongReq = new Request('https://zitromarket.com/api/cron/seo-dispatch', {
        headers: { Authorization: 'Bearer wrong-secret' },
      });
      const resWrong: Response = await handler({ request: wrongReq });
      expect(resWrong.status).toBe(401);

      // Query param auth must be strictly rejected (only headers allowed)
      const queryReq = new Request(
        'https://zitromarket.com/api/cron/seo-dispatch?secret=secret-production-token-1234'
      );
      const resQuery: Response = await handler({ request: queryReq });
      expect(resQuery.status).toBe(401);
    });

    it('accepts authorized requests with Bearer token or x-cron-secret header', async () => {
      const validSecret = 'valid-super-secret-token-xyz';
      process.env['CRON_SECRET'] = validSecret;

      const handler = (CronDispatchRoute as any).options.server.handlers.GET;

      const indexnowModule = await import('@/lib/indexnow.server');
      const spy = vi
        .spyOn(indexnowModule, 'processDiscoveryOutboxQueue')
        .mockResolvedValue({
          claimedCount: 5,
          submittedCount: 5,
          accepted: true,
          httpStatus: 200,
          error: undefined,
          durationMs: 150,
        });

      // 1. Bearer header
      const bearerReq = new Request('https://zitromarket.com/api/cron/seo-dispatch', {
        headers: { Authorization: `Bearer ${validSecret}` },
      });
      const resBearer: Response = await handler({ request: bearerReq });
      expect(resBearer.status).toBe(200);
      const jsonBearer = await resBearer.json();
      expect(jsonBearer.success).toBe(true);
      expect(jsonBearer.claimed).toBe(5);

      // 2. x-cron-secret header
      const xSecretReq = new Request('https://zitromarket.com/api/cron/seo-dispatch', {
        headers: { 'x-cron-secret': validSecret },
      });
      const resXSecret: Response = await handler({ request: xSecretReq });
      expect(resXSecret.status).toBe(200);
      const jsonXSecret = await resXSecret.json();
      expect(jsonXSecret.success).toBe(true);

      spy.mockRestore();
    });

    it('rejects execution in production if CRON_SECRET is not configured', async () => {
      delete process.env['CRON_SECRET'];
      process.env['NODE_ENV'] = 'production';

      const handler = (CronDispatchRoute as any).options.server.handlers.GET;
      const req = new Request('https://zitromarket.com/api/cron/seo-dispatch');
      const res: Response = await handler({ request: req });

      expect(res.status).toBe(503);
      const json = await res.json();
      expect(json.error).toContain('CRON_DISABLED');
    });

    it('rejects execution in production if SUPABASE_SERVICE_ROLE_KEY is not configured', async () => {
      process.env['CRON_SECRET'] = 'valid-secret-1234';
      process.env['NODE_ENV'] = 'production';
      delete process.env['SUPABASE_SERVICE_ROLE_KEY'];

      const handler = (CronDispatchRoute as any).options.server.handlers.GET;
      const req = new Request('https://zitromarket.com/api/cron/seo-dispatch', {
        headers: { Authorization: 'Bearer valid-secret-1234' },
      });
      const res: Response = await handler({ request: req });

      expect(res.status).toBe(503);
      const json = await res.json();
      expect(json.error).toContain('SERVICE_UNAVAILABLE');
    });
  });
  describe('6. Discovery Security, Pre-Submission Eligibility & Bounded Worker Execution', () => {
    it('executes bounded multi-batch worker runs and inserts execution run log', async () => {
      let callCount = 0;
      const mockInsert = vi.fn().mockResolvedValue({ error: null });
      const mockSupabase = {
        rpc: vi.fn(async (rpcName: string, params: any) => {
          if (rpcName === 'claim_seo_discovery_queue') {
            callCount++;
            if (callCount === 1) {
              return {
                data: [
                  { id: 'ev-1', canonical_url: 'https://zitromarket.com/c/tiles', entity_type: 'category', event_type: 'updated', attempts: 0 },
                  { id: 'ev-2', canonical_url: 'https://zitromarket.com/p/royal-tile', entity_type: 'product', event_type: 'published', attempts: 0 },
                ],
                error: null,
              };
            }
            // Second batch returns 0 rows (drained)
            return { data: [], error: null };
          }
          if (rpcName === 'report_seo_discovery_batch') {
            return { data: null, error: null };
          }
          return { data: null, error: null };
        }),
        from: vi.fn((table: string) => {
          if (table === 'seo_discovery_run_log') {
            return { insert: mockInsert };
          }
          return { insert: vi.fn() };
        }),
      };

      const globalFetch = global.fetch;
      global.fetch = vi.fn().mockResolvedValue({
        status: 200,
      } as any);

      process.env['INDEXNOW_KEY'] = 'test-key-32-chars-long-1234567890';

      const report = await processDiscoveryOutboxQueue(mockSupabase, {
        batchSize: 10,
        runSource: 'scheduled_cron',
        maxExecutionTimeMs: 10000,
      });

      expect(report.claimedCount).toBe(2);
      expect(report.submittedCount).toBe(2);
      expect(report.accepted).toBe(true);
      expect(report.batchesProcessed).toBe(1);
      expect(mockSupabase.rpc).toHaveBeenCalledWith('claim_seo_discovery_queue', expect.anything());
      expect(mockSupabase.rpc).toHaveBeenCalledWith('report_seo_discovery_batch', expect.anything());
      expect(mockInsert).toHaveBeenCalledWith(
        expect.objectContaining({
          run_source: 'scheduled_cron',
          claimed_count: 2,
          submitted_count: 2,
          failed_count: 0,
        })
      );

      global.fetch = globalFetch;
    });

    it('stops safely before timeout when execution budget is near exhaustion', async () => {
      const mockSupabase = {
        rpc: vi.fn(async (rpcName: string) => {
          if (rpcName === 'claim_seo_discovery_queue') {
            return {
              data: [{ id: 'ev-loop', canonical_url: 'https://zitromarket.com/c/doors', entity_type: 'category', attempts: 0 }],
              error: null,
            };
          }
          return { data: null, error: null };
        }),
        from: vi.fn(() => ({ insert: vi.fn().mockResolvedValue({ error: null }) })),
      };

      const globalFetch = global.fetch;
      global.fetch = vi.fn().mockImplementation(async () => {
        // Artificially simulate 50ms latency
        await new Promise((r) => setTimeout(r, 50));
        return { status: 200 } as any;
      });

      process.env['INDEXNOW_KEY'] = 'test-key-32-chars-long-1234567890';

      // Very small budget: 60ms (should break early without looping 10 times)
      const report = await processDiscoveryOutboxQueue(mockSupabase, {
        batchSize: 1,
        maxExecutionTimeMs: 80,
      });

      expect(report.batchesProcessed).toBeLessThanOrEqual(2);

      global.fetch = globalFetch;
    });
  });
});
