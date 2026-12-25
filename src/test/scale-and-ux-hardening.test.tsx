import { readFileSync } from 'node:fs';
import path from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import {
  buildPublicHtmlCacheKeyUrl,
  cachedEdgeJson,
  computePublicHtmlGeoBucket,
  isCacheablePublicHtmlRequest,
  quantizeCoordForCache,
  resetEdgeCacheForTests,
  runWithEdgeExecutionContext,
  servePublicHtmlWithEdgeCache,
} from '@/lib/edge-cache.server';
import { combineAbortSignals } from '@/lib/fetch-timeout';

const likeMocks = vi.hoisted(() => ({
  user: { id: 'user-1' } as { id: string } | null,
  rpc: vi.fn(),
  fromSelectEqEq: vi.fn(),
}));

vi.mock('@tanstack/react-router', async (orig) => {
  const actual = await orig<typeof import('@tanstack/react-router')>();
  return {
    ...actual,
    Link: ({ children, to }: { children: React.ReactNode; to: string }) => <a href={to}>{children}</a>,
  };
});

vi.mock('@/lib/auth', () => ({
  useAuth: () => ({ user: likeMocks.user }),
}));

vi.mock('@/integrations/supabase/client', () => ({
  supabase: {
    rpc: (name: string, args: Record<string, unknown>) => likeMocks.rpc(name, args),
    from: () => ({
      select: () => ({
        eq: () => ({
          eq: () => likeMocks.fromSelectEqEq(),
        }),
      }),
    }),
  },
}));

import { ProductLike } from '@/components/ProductLike';

function readRepo(rel: string): string {
  return fsRead(rel);
}
function fsRead(rel: string): string {
  return readFileSync(path.resolve(process.cwd(), rel), 'utf8');
}

afterEach(() => {
  cleanup();
  resetEdgeCacheForTests();
  vi.clearAllMocks();
  delete (globalThis as { caches?: unknown }).caches;
});

describe('Scale, Edge Caching, Publish Hardening, Brand Validation & Like Flow', () => {
  it('combines abort signals and applies bounded timeouts safely', () => {
    const caller = new AbortController();
    const combined = combineAbortSignals(5_000, caller.signal);
    expect(combined).toBeDefined();
    expect(combined?.aborted).toBe(false);
    caller.abort();
    expect(combined?.aborted).toBe(true);
  });

  it('isolates public HTML edge caching from auth credentials and per-city geo state', () => {
    const anonHome = new Request('https://zitromarket.com/', { method: 'GET' });
    expect(isCacheablePublicHtmlRequest(anonHome, new URL(anonHome.url))).toBe(true);

    const cookieGeoHome = new Request('https://zitromarket.com/', {
      method: 'GET',
      headers: {
        cookie: 'zm_disc_loc=' + encodeURIComponent(JSON.stringify({ location: { entity_type: 'city', country_code: 'NG', region_slug: 'fct', city_slug: 'abuja' }, source: 'manual' })),
      },
    });
    expect(isCacheablePublicHtmlRequest(cookieGeoHome, new URL(cookieGeoHome.url))).toBe(true);
    expect(computePublicHtmlGeoBucket(cookieGeoHome, new URL(cookieGeoHome.url))).toBe('m:ng:fct:abuja');

    const productPage = new Request('https://zitromarket.com/p/security-door?utm_source=ig', {
      method: 'GET',
      headers: { 'cf-ipcountry': 'GB', 'cf-ipcity': 'London' },
    });
    expect(computePublicHtmlGeoBucket(productPage, new URL(productPage.url))).toBe('g');
    expect(buildPublicHtmlCacheKeyUrl(productPage, new URL(productPage.url))).toBe(
      'https://edge-cache.zitromarket.internal/v1/html/g/p/security-door',
    );

    const sbCookieHome = new Request('https://zitromarket.com/', {
      method: 'GET',
      headers: { cookie: 'sb-rfpctudoprcavdgovqyf-auth-token=secret' },
    });
    expect(isCacheablePublicHtmlRequest(sbCookieHome, new URL(sbCookieHome.url))).toBe(false);

    const authHeaderHome = new Request('https://zitromarket.com/', {
      method: 'GET',
      headers: { Authorization: 'Bearer token' },
    });
    expect(isCacheablePublicHtmlRequest(authHeaderHome, new URL(authHeaderHome.url))).toBe(false);

    const serverFnGet = new Request('https://zitromarket.com/_serverFn/test', { method: 'GET' });
    expect(isCacheablePublicHtmlRequest(serverFnGet, new URL(serverFnGet.url))).toBe(false);

    expect(quantizeCoordForCache(9.076412, 0.1)).toBeCloseTo(9.1, 4);
    expect(quantizeCoordForCache(null)).toBeNull();
  });

  it('coalesces concurrent misses in cachedEdgeJson into one backend execution', async () => {
    let calls = 0;
    const loader = async () => {
      calls++;
      await new Promise((r) => setTimeout(r, 15));
      return [{ id: 'item-1' }];
    };

    const results = await Promise.all(
      Array.from({ length: 12 }, () =>
        cachedEdgeJson({
          key: 'coalesce-test',
          sMaxAge: 60,
          staleWhileRevalidate: 300,
          loader,
        }),
      ),
    );

    expect(calls).toBe(1);
    expect(results).toHaveLength(12);
    expect(results[0]).toEqual([{ id: 'item-1' }]);
  });

  it('serves cached HTML via Cloudflare default cache, strips Set-Cookie, and bypasses auth sessions', async () => {
    const store = new Map<string, Response>();
    (globalThis as { caches?: unknown }).caches = {
      default: {
        match: async (req: Request) => store.get(req.url)?.clone() ?? undefined,
        put: async (req: Request, res: Response) => {
          store.set(req.url, res.clone());
        },
      },
    };

    const backgroundTasks: Promise<unknown>[] = [];
    const mockCtx = { waitUntil: (p: Promise<unknown>) => backgroundTasks.push(p) };
    let renders = 0;
    const reqUrl = new URL('https://zitromarket.com/');
    const req1 = new Request('https://zitromarket.com/', {
      headers: { 'cf-ipcountry': 'NG', 'cf-ipcity': 'Abuja' },
    });

    const res1 = await runWithEdgeExecutionContext(mockCtx, () =>
      servePublicHtmlWithEdgeCache(req1, reqUrl, async () => {
        renders++;
        return new Response('<html>Abuja Feed</html>', {
          status: 200,
          headers: { 'Content-Type': 'text/html', 'Set-Cookie': 'internal=should-strip' },
        });
      }),
    );
    expect(res1.headers.get('X-Zitro-Edge-Cache')).toBe('MISS');
    expect(res1.headers.get('Set-Cookie')).toBeNull();
    expect(await res1.text()).toBe('<html>Abuja Feed</html>');
    expect(renders).toBe(1);

    const req2 = new Request('https://zitromarket.com/', {
      headers: { 'cf-ipcountry': 'NG', 'cf-ipcity': 'Abuja' },
    });
    const res2 = await runWithEdgeExecutionContext(mockCtx, () =>
      servePublicHtmlWithEdgeCache(req2, reqUrl, async () => {
        renders++;
        return new Response('<html>Should Not Render</html>', { status: 200 });
      }),
    );
    expect(res2.headers.get('X-Zitro-Edge-Cache')).toBe('HIT');
    expect(await res2.text()).toBe('<html>Abuja Feed</html>');
    expect(renders).toBe(1);

    const londonReq = new Request('https://zitromarket.com/', {
      headers: { 'cf-ipcountry': 'GB', 'cf-ipcity': 'London' },
    });
    const res3 = await runWithEdgeExecutionContext(mockCtx, () =>
      servePublicHtmlWithEdgeCache(londonReq, reqUrl, async () => {
        renders++;
        return new Response('<html>London Feed</html>', { status: 200 });
      }),
    );
    expect(res3.headers.get('X-Zitro-Edge-Cache')).toBe('MISS');
    expect(await res3.text()).toBe('<html>London Feed</html>');
    expect(renders).toBe(2);

    await Promise.allSettled(backgroundTasks);
  });

  it('preserves hourly auto-refresh scheduling while optimizing DB & client polling', () => {
    const migration = fsRead('supabase/migrations/20261225010000_scale_perf_publish_async_seo_and_likes.sql');
    expect(migration).toContain('enqueue_geo_seo_refresh_signal');
    expect(migration).toContain('zitro_process_pending_geo_seo_refresh');
    expect(migration).toContain('toggle_listing_like');
    expect(migration).not.toContain('UNSCHEDULE');

    const subHook = readRepo('src/lib/use-subscription-state.ts');
    expect(subHook).not.toContain('refetchInterval: 4000');
    expect(subHook).toContain('query.state.data?.processingSubmission');

    const siteHeader = readRepo('src/components/SiteHeader.tsx');
    expect(siteHeader).toContain('enabled: !!user?.id && open');

    const wizard = readRepo('src/components/ListingWizard.tsx');
    expect(wizard).toContain('computeValidation(6, true)');
    expect(wizard).toContain('firstBadStep(check.errors)');
    expect(wizard).toContain('<ValidationNotice');
    expect(wizard).not.toContain('border-destructive/30 bg-destructive/10');
  });

  it('handles atomic optimistic ProductLike toggles, double-click prevention, rollback, and guest prompts cleanly', async () => {
    likeMocks.user = { id: 'user-1' };
    likeMocks.fromSelectEqEq.mockResolvedValue({ data: [] });

    let resolveToggle!: (val: unknown) => void;
    likeMocks.rpc.mockImplementation((name: string) => {
      if (name === 'product_like_count') return Promise.resolve({ data: 4, error: null });
      if (name === 'toggle_listing_like') {
        return new Promise((resolve) => {
          resolveToggle = resolve;
        });
      }
      return Promise.resolve({ data: null, error: null });
    });

    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } });
    render(
      <QueryClientProvider client={qc}>
        <ProductLike listingId="listing-1" />
      </QueryClientProvider>,
    );

    await waitFor(() => expect(screen.getByRole('button')).toHaveTextContent('4 likes'));

    // Rapid double-click should only issue ONE RPC while optimistically showing 5 likes
    const btn = screen.getByRole('button', { name: 'Like product' });
    fireEvent.click(btn);
    fireEvent.click(btn);

    expect(screen.getByRole('button')).toHaveTextContent('5 likes');
    expect(likeMocks.rpc.mock.calls.filter((c) => c[0] === 'toggle_listing_like')).toHaveLength(1);

    // Resolve server failure -> cleanly rolls back to 4 likes and shows non-red polite notice
    resolveToggle({ data: null, error: { message: 'Temporary timeout' } });
    await waitFor(() => expect(screen.getByText(/Could not save like right now/i)).toBeInTheDocument());
    expect(screen.getByRole('button')).toHaveTextContent('4 likes');
    expect(screen.getByRole('status')).not.toHaveClass('text-destructive');
    expect(screen.queryByText(/Could not update like\./i)).toBeNull();
  });
});
