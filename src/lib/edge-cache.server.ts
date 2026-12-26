import { AsyncLocalStorage } from "node:async_hooks";
import { parseDiscoveryCookieHeader } from "./discovery-location.functions";

type EdgeContextLike = {
  waitUntil?: (promise: Promise<unknown>) => void;
};

const edgeCtxStorage = new AsyncLocalStorage<EdgeContextLike>();

/**
 * Runs a Cloudflare Worker request inside an AsyncLocalStorage scope so nested
 * server functions can register non-blocking `ctx.waitUntil(...)` background cache writes
 * and revalidations without changing caller signatures.
 */
export function runWithEdgeExecutionContext<T>(ctx: unknown, fn: () => Promise<T>): Promise<T> {
  const validCtx =
    ctx && typeof ctx === "object" && typeof (ctx as EdgeContextLike).waitUntil === "function"
      ? (ctx as EdgeContextLike)
      : {};
  return edgeCtxStorage.run(validCtx, fn);
}

export function scheduleEdgeBackgroundTask(promise: Promise<unknown>): void {
  const ctx = edgeCtxStorage.getStore();
  if (ctx?.waitUntil) {
    ctx.waitUntil(
      promise.catch((err) => {
        console.warn("[edge-cache] background task error:", err);
      }),
    );
    return;
  }
  void promise.catch(() => {});
}

function getEdgeCacheStorage(): Cache | null {
  try {
    if (typeof caches === "undefined") return null;
    const def = (caches as unknown as { default?: Cache }).default;
    return def && typeof def.match === "function" && typeof def.put === "function" ? def : null;
  } catch {
    return null;
  }
}

type L1Entry<T> = {
  value: T;
  freshUntil: number;
  staleUntil: number;
};

const MAX_L1_JSON_ENTRIES = 160;
const l1JsonCache = new Map<string, L1Entry<unknown>>();
const inFlightJsonRevalidations = new Map<string, Promise<unknown>>();
const inFlightHtmlRenders = new Map<string, Promise<BufferedHtmlResult>>();

function setL1Json<T>(key: string, value: T, sMaxAgeSec: number, swrSec: number) {
  if (l1JsonCache.size >= MAX_L1_JSON_ENTRIES) {
    const oldestKey = l1JsonCache.keys().next().value;
    if (oldestKey !== undefined) l1JsonCache.delete(oldestKey);
  }
  const now = Date.now();
  l1JsonCache.set(key, {
    value,
    freshUntil: now + sMaxAgeSec * 1000,
    staleUntil: now + (sMaxAgeSec + swrSec) * 1000,
  });
}

export function resetEdgeCacheForTests(): void {
  l1JsonCache.clear();
  inFlightJsonRevalidations.clear();
  inFlightHtmlRenders.clear();
}

export function quantizeCoordForCache(value: number | null | undefined, step = 0.02): number | null {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  return Number((Math.round(value / step) * step).toFixed(4));
}

function buildJsonCacheRequest(key: string): Request {
  return new Request(`https://edge-cache.zitromarket.internal/v1/json/${encodeURIComponent(key)}`, {
    method: "GET",
  });
}

/**
 * Multi-tier read-through cache for anonymous, public marketplace data:
 *   1. L1 per-isolate hot map (~0.05ms, singleflight coalesced)
 *   2. Cloudflare Workers PoP `caches.default` (~5ms across requests on the PoP)
 *   3. Stale-while-revalidate background refresh via `ctx.waitUntil`
 */
export async function cachedEdgeJson<T>(opts: {
  key: string;
  sMaxAge: number;
  staleWhileRevalidate?: number;
  bypass?: boolean;
  shouldCache?: (value: T) => boolean;
  loader: () => Promise<T>;
}): Promise<T> {
  const sMaxAge = Math.max(1, opts.sMaxAge);
  const swr = Math.max(0, opts.staleWhileRevalidate ?? 0);
  if (opts.bypass) {
    return opts.loader();
  }

  const shouldCache = opts.shouldCache ?? (() => true);
  const now = Date.now();
  const l1Hit = l1JsonCache.get(opts.key) as L1Entry<T> | undefined;

  const refreshAndStore = async (): Promise<T> => {
    const existing = inFlightJsonRevalidations.get(opts.key) as Promise<T> | undefined;
    if (existing) return existing;

    const task = (async () => {
      const value = await opts.loader();
      if (shouldCache(value)) {
        setL1Json(opts.key, value, sMaxAge, swr);
        const edgeCache = getEdgeCacheStorage();
        if (edgeCache) {
          const freshUntil = Date.now() + sMaxAge * 1000;
          const res = new Response(JSON.stringify(value), {
            status: 200,
            headers: {
              "Content-Type": "application/json; charset=utf-8",
              "Cache-Control": `public, max-age=${sMaxAge + swr}`,
              "X-Zitro-Fresh-Until": String(freshUntil),
            },
          });
          await edgeCache.put(buildJsonCacheRequest(opts.key), res);
        }
      }
      return value;
    })();

    inFlightJsonRevalidations.set(opts.key, task);
    try {
      return await task;
    } finally {
      if (inFlightJsonRevalidations.get(opts.key) === task) {
        inFlightJsonRevalidations.delete(opts.key);
      }
    }
  };

  // L1 fresh hit
  if (l1Hit && now < l1Hit.freshUntil) {
    return l1Hit.value;
  }

  // L1 stale hit -> return immediately + background revalidate
  if (l1Hit && now < l1Hit.staleUntil) {
    scheduleEdgeBackgroundTask(refreshAndStore());
    return l1Hit.value;
  }

  // L2 Cloudflare Edge PoP Cache check
  const edgeCache = getEdgeCacheStorage();
  if (edgeCache) {
    try {
      const cacheReq = buildJsonCacheRequest(opts.key);
      const cachedRes = await edgeCache.match(cacheReq);
      if (cachedRes) {
        const freshUntil = Number(cachedRes.headers.get("X-Zitro-Fresh-Until") ?? 0);
        const parsed = (await cachedRes.json()) as T;
        const remainingFreshSec = Math.max(0, (freshUntil - Date.now()) / 1000);
        if (remainingFreshSec > 0) {
          setL1Json(opts.key, parsed, remainingFreshSec, swr);
          return parsed;
        }
        setL1Json(opts.key, parsed, 0, Math.min(swr, 30));
        scheduleEdgeBackgroundTask(refreshAndStore());
        return parsed;
      }
    } catch {
      // Cache match error falls through cleanly to singleflight loader
    }
  }

  // Cold miss: coalesce concurrent requests in this isolate into one DB fetch
  return refreshAndStore();
}

const PUBLIC_CACHE_EXACT_PATHS = new Set(["/", "/search", "/services", "/categories", "/robots.txt"]);
const PUBLIC_CACHE_PREFIXES = ["/c/", "/l/", "/p/", "/s/", "/service/", "/sitemap"];
const GEO_PERSONALIZED_PREFIXES = ["/", "/search", "/services"];

const NOISY_TRACKING_PARAMS = new Set([
  "fbclid",
  "gclid",
  "msclkid",
  "mc_cid",
  "mc_eid",
  "utm_source",
  "utm_medium",
  "utm_campaign",
  "utm_term",
  "utm_content",
  "ref",
]);

function hasAuthenticatedCredentials(request: Request): boolean {
  if (request.headers.has("authorization")) return true;
  const cookie = request.headers.get("cookie");
  if (!cookie) return false;
  for (const part of cookie.split(";")) {
    const eq = part.indexOf("=");
    if (eq === -1) continue;
    const name = part.slice(0, eq).trim().toLowerCase();
    // Never share edge HTML cache across authenticated user sessions
    if (name.startsWith("sb-") || name.includes("supabase-auth") || name === "zitro_session") {
      return true;
    }
  }
  return false;
}

export function isCacheablePublicHtmlRequest(request: Request, url: URL): boolean {
  if (request.method !== "GET" && request.method !== "HEAD") return false;
  if (hasAuthenticatedCredentials(request)) return false;

  const p = url.pathname;
  if (p.startsWith("/_server") || p.startsWith("/api/") || p.startsWith("/auth") || p.startsWith("/admin")) {
    return false;
  }
  if (PUBLIC_CACHE_EXACT_PATHS.has(p)) return true;
  return PUBLIC_CACHE_PREFIXES.some((prefix) => p.startsWith(prefix));
}

function sanitizeBucketPart(value: string | null | undefined): string {
  if (!value) return "any";
  const slug = value
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, "-")
    .replace(/^-+|-+$/g, "");
  return slug || "any";
}

export function computePublicHtmlGeoBucket(request: Request, url: URL): string {
  const isGeoAwarePath =
    GEO_PERSONALIZED_PREFIXES.includes(url.pathname) || url.pathname === "/search";
  if (!isGeoAwarePath) {
    return "g";
  }

  const cookiePayload = parseDiscoveryCookieHeader(request.headers.get("cookie"));
  if (cookiePayload?.location) {
    const loc = cookiePayload.location;
    if (loc.entity_type === "worldwide") return "w";
    const cc = sanitizeBucketPart(loc.country_code);
    const reg = sanitizeBucketPart(loc.region_slug || loc.region_name);
    const city = sanitizeBucketPart(loc.metro_city_name || loc.city_slug || loc.city_name || loc.locality_slug);
    const locality = loc.locality_slug ? sanitizeBucketPart(loc.locality_slug) : "";
    if (locality && locality !== city) {
      return `m:${cc}:${reg}:${city}:${locality}`;
    }
    const qLat = quantizeCoordForCache(loc.latitude, 0.02);
    const qLng = quantizeCoordForCache(loc.longitude, 0.02);
    if (qLat !== null && qLng !== null) {
      return `m:${cc}:${reg}:${city}:g${qLat}_${qLng}`;
    }
    return `m:${cc}:${reg}:${city}`;
  }

  const cf = (request as Request & { cf?: Record<string, unknown> }).cf;
  const rawCountry =
    (cf?.["country"] ? String(cf["country"]) : null) ||
    request.headers.get("cf-ipcountry") ||
    request.headers.get("x-vercel-ip-country");
  const cc =
    rawCountry && /^[A-Za-z]{2}$/.test(rawCountry.trim()) && rawCountry.toUpperCase() !== "XX" && rawCountry.toUpperCase() !== "T1"
      ? rawCountry.trim().toLowerCase()
      : null;

  if (!cc) return "w";

  const rawRegion =
    (cf?.["region"] ? String(cf["region"]) : null) ||
    request.headers.get("cf-region");
  const rawCity =
    (cf?.["city"] ? String(cf["city"]) : null) ||
    request.headers.get("cf-ipcity");

  return `e:${cc}:${sanitizeBucketPart(rawRegion)}:${sanitizeBucketPart(rawCity)}`;
}

export function buildPublicHtmlCacheKeyUrl(request: Request, url: URL): string {
  const bucket = computePublicHtmlGeoBucket(request, url);
  const keptParams: Array<[string, string]> = [];
  url.searchParams.forEach((v, k) => {
    if (!NOISY_TRACKING_PARAMS.has(k.toLowerCase())) {
      keptParams.push([k, v]);
    }
  });
  keptParams.sort((a, b) => (a[0] === b[0] ? a[1].localeCompare(b[1]) : a[0].localeCompare(b[0])));
  const qs = keptParams.length > 0 ? `?${new URLSearchParams(keptParams).toString()}` : "";
  return `https://edge-cache.zitromarket.internal/v1/html/${encodeURIComponent(bucket)}${url.pathname}${qs}`;
}

type BufferedHtmlResult = {
  okToCache: boolean;
  status: number;
  headers: Array<[string, string]>;
  body: ArrayBuffer;
};

function sanitizeCacheableHeaders(sourceHeaders: Headers): Headers {
  const out = new Headers(sourceHeaders);
  out.delete("set-cookie");
  out.delete("Set-Cookie");
  return out;
}

function resolvePublicHtmlTtl(pathname: string): { sMaxAge: number; swr: number } {
  if (pathname === "/robots.txt" || pathname.startsWith("/sitemap")) {
    return { sMaxAge: 300, swr: 900 };
  }
  if (pathname.startsWith("/l/") || pathname.startsWith("/c/")) {
    return { sMaxAge: 120, swr: 600 };
  }
  if (pathname.startsWith("/p/") || pathname.startsWith("/service/")) {
    return { sMaxAge: 30, swr: 60 };
  }
  // Keep home / search / showroom fresh within 30s so edits, pauses, and hourly refreshes
  // converge rapidly while absorbing high concurrent traffic at the Cloudflare edge.
  return { sMaxAge: 30, swr: 90 };
}

/**
 * Serves public SSR HTML / sitemaps through Cloudflare Edge Cache (`caches.default`)
 * with safe geo-bucket isolation, stampede coalescing, and stale-while-revalidate.
 */
export async function servePublicHtmlWithEdgeCache(
  request: Request,
  url: URL,
  renderUncached: () => Promise<Response>,
): Promise<Response> {
  if (!isCacheablePublicHtmlRequest(request, url)) {
    const direct = await renderUncached();
    const outHeaders = new Headers(direct.headers);
    if (!outHeaders.has("X-Zitro-Edge-Cache")) {
      outHeaders.set("X-Zitro-Edge-Cache", "BYPASS");
    }
    return new Response(request.method === "HEAD" ? null : direct.body, {
      status: direct.status,
      headers: outHeaders,
    });
  }

  const edgeCache = getEdgeCacheStorage();
  const cacheKeyUrl = buildPublicHtmlCacheKeyUrl(request, url);
  const cacheReq = new Request(cacheKeyUrl, { method: "GET" });
  const { sMaxAge, swr } = resolvePublicHtmlTtl(url.pathname);
  const publicCacheControl = `public, max-age=0, s-maxage=${sMaxAge}, stale-while-revalidate=${swr}`;

  const renderAndStoreInCache = async (): Promise<BufferedHtmlResult> => {
    const existing = inFlightHtmlRenders.get(cacheKeyUrl);
    if (existing) return existing;

    const work = (async (): Promise<BufferedHtmlResult> => {
      const response = await renderUncached();
      const lifecycleStatus = response.headers.get("X-Zitro-Http-Status");
      const rawCc = (response.headers.get("Cache-Control") ?? "").toLowerCase();
      const isPrivateOrError =
        response.status !== 200 ||
        lifecycleStatus === "404" ||
        lifecycleStatus === "410" ||
        rawCc.includes("private") ||
        rawCc.includes("no-store");

      const body = await response.arrayBuffer();
      const okToCache = !isPrivateOrError && body.byteLength > 0 && body.byteLength <= 2 * 1024 * 1024;
      const cleanHeaders = sanitizeCacheableHeaders(response.headers);

      if (okToCache && edgeCache) {
        const edgeHeaders = new Headers(cleanHeaders);
        edgeHeaders.set("Cache-Control", `public, max-age=${sMaxAge + swr}`);
        edgeHeaders.set("X-Zitro-Fresh-Until", String(Date.now() + sMaxAge * 1000));
        await edgeCache.put(
          cacheReq,
          new Response(body.slice(0), {
            status: 200,
            headers: edgeHeaders,
          }),
        );
      }

      const headerPairs: Array<[string, string]> = [];
      cleanHeaders.forEach((v, k) => headerPairs.push([k, v]));
      return {
        okToCache,
        status: response.status,
        headers: headerPairs,
        body,
      };
    })();

    inFlightHtmlRenders.set(cacheKeyUrl, work);
    try {
      return await work;
    } finally {
      if (inFlightHtmlRenders.get(cacheKeyUrl) === work) {
        inFlightHtmlRenders.delete(cacheKeyUrl);
      }
    }
  };

  if (edgeCache) {
    try {
      const hit = await edgeCache.match(cacheReq);
      if (hit) {
        const freshUntil = Number(hit.headers.get("X-Zitro-Fresh-Until") ?? 0);
        const isFresh = freshUntil > Date.now();
        const outHeaders = sanitizeCacheableHeaders(hit.headers);
        outHeaders.delete("X-Zitro-Fresh-Until");
        outHeaders.set("Cache-Control", publicCacheControl);
        outHeaders.set("X-Zitro-Edge-Cache", isFresh ? "HIT" : "STALE");

        if (!isFresh) {
          scheduleEdgeBackgroundTask(renderAndStoreInCache());
        }

        return new Response(request.method === "HEAD" ? null : hit.body, {
          status: hit.status,
          headers: outHeaders,
        });
      }
    } catch {
      // Cache lookup error falls through cleanly to coalesced render
    }
  }

  const rendered = await renderAndStoreInCache();
  const outHeaders = new Headers(rendered.headers);
  if (rendered.okToCache) {
    outHeaders.set("Cache-Control", publicCacheControl);
    outHeaders.set("X-Zitro-Edge-Cache", "MISS");
  } else {
    outHeaders.set("X-Zitro-Edge-Cache", "SKIP");
  }

  return new Response(request.method === "HEAD" ? null : rendered.body, {
    status: rendered.status,
    headers: outHeaders,
  });
}
