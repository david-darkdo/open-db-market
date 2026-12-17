import { SITE_ORIGIN, canonicalPath } from './seo.ts';
import { publicDb } from './public-db.server.ts';

export const SITEMAP_SHARD_SIZE = 10_000;
export const SITEMAP_PAGE_SIZE = 1_000;

export const SITEMAP_CACHE_CONTROL =
  'public, max-age=0, s-maxage=120, stale-while-revalidate=600';

const SITEMAP_MEMORY_TTL_MS = 60_000;
let cachedInventory: { expiresAt: number; value: EligibleSitemapInventory } | null = null;

export function clearSitemapInventoryCache(): void {
  cachedInventory = null;
}

export interface SitemapUrlEntry {
  loc: string;
  lastmod?: string | null | undefined;
  changefreq?: 'always' | 'hourly' | 'daily' | 'weekly' | 'monthly' | 'yearly' | 'never' | undefined;
  priority?: string | undefined;
}

export interface SitemapIndexEntry {
  loc: string;
  lastmod?: string | null | undefined;
}

export class SitemapDatabaseError extends Error {
  constructor(message: string, public readonly originalError?: unknown) {
    super(message);
    this.name = 'SitemapDatabaseError';
  }
}

/**
 * Strictly escape XML special characters (&, <, >, ", ').
 */
export function escapeXml(value: string): string {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

/**
 * Format a timestamp as an ISO 8601 W3C datetime string if valid, or null.
 */
export function toIsoLastmod(value: string | Date | null | undefined): string | null {
  if (!value) return null;
  const d = value instanceof Date ? value : new Date(value);
  if (Number.isNaN(d.getTime())) return null;
  return d.toISOString();
}

/**
 * Build a production canonical URL using SITE_ORIGIN (never request origin).
 */
export function sitemapCanonicalUrl(path: string): string {
  return `${SITE_ORIGIN}${canonicalPath(path)}`;
}

/**
 * Render a <sitemapindex> XML document.
 */
export function buildSitemapIndexXml(entries: SitemapIndexEntry[]): string {
  const body = entries
    .map((entry) => {
      const loc = escapeXml(entry.loc);
      const lastmod = toIsoLastmod(entry.lastmod);
      return [
        '  <sitemap>',
        `    <loc>${loc}</loc>`,
        ...(lastmod ? [`    <lastmod>${escapeXml(lastmod)}</lastmod>`] : []),
        '  </sitemap>',
      ].join('\n');
    })
    .join('\n');

  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
    body,
    '</sitemapindex>',
  ].join('\n');
}

/**
 * Render a <urlset> XML document.
 */
export function buildUrlsetXml(entries: SitemapUrlEntry[]): string {
  const body = entries
    .map((entry) => {
      const loc = escapeXml(entry.loc);
      const lastmod = toIsoLastmod(entry.lastmod);
      return [
        '  <url>',
        `    <loc>${loc}</loc>`,
        ...(lastmod ? [`    <lastmod>${escapeXml(lastmod)}</lastmod>`] : []),
        ...(entry.changefreq ? [`    <changefreq>${escapeXml(entry.changefreq)}</changefreq>`] : []),
        ...(entry.priority ? [`    <priority>${escapeXml(entry.priority)}</priority>`] : []),
        '  </url>',
      ].join('\n');
    })
    .join('\n');

  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">',
    body,
    '</urlset>',
  ].join('\n');
}

export type SitemapPartitionSpec =
  | { kind: 'static' }
  | { kind: 'categories' }
  | { kind: 'products'; shard: number }
  | { kind: 'showrooms'; shard: number }
  | { kind: 'services'; shard: number }
  | { kind: 'locations'; shard: number };

/**
 * Parse a partition filename such as "static.xml", "categories.xml", "products-1.xml", "locations-1.xml".
 */
export function parseSitemapPartitionName(rawName: string): SitemapPartitionSpec | null {
  const name = rawName.trim().toLowerCase();
  if (name === 'static.xml') return { kind: 'static' };
  if (name === 'categories.xml') return { kind: 'categories' };

  const match = /^(products|showrooms|services|locations)-([1-9]\d*)\.xml$/.exec(name);
  if (!match) return null;

  const family = match[1] as 'products' | 'showrooms' | 'services' | 'locations';
  const shard = parseInt(match[2] ?? '1', 10);
  if (!Number.isFinite(shard) || shard < 1) return null;

  return { kind: family, shard };
}

export interface EligibleSitemapInventory {
  staticEntries: SitemapUrlEntry[];
  categoryEntries: SitemapUrlEntry[];
  productEntries: SitemapUrlEntry[];
  showroomEntries: SitemapUrlEntry[];
  serviceEntries: SitemapUrlEntry[];
  locationEntries?: SitemapUrlEntry[];
  diagnostics: {
    totalPublishedProducts: number;
    eligibleProducts: number;
    excludedProductsInactiveSellerOrEntitlement: number;
    totalPublishedServices: number;
    eligibleServices: number;
    excludedServicesInactiveSellerOrEntitlement: number;
    totalStorefronts: number;
    eligibleShowrooms: number;
    totalActiveCategories: number;
    eligibleCategories: number;
    totalActiveSubcategories: number;
    eligibleSubcategories: number;
    eligibleLocationPages?: number;
    productsMissingDescription: number;
    servicesMissingDescription: number;
    showroomsMissingBio: number;
  };
}

/**
 * Generic helper to fetch all rows of a query across multiple pagination pages.
 * Enforces explicit error checking and guarantees all records are retrieved without
 * silent row limit truncation.
 */
export async function fetchAllRowsPaginated<T>(
  fetchPage: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: any }>,
  pageSize = SITEMAP_PAGE_SIZE,
  maxRecords = 5_000_000
): Promise<T[]> {
  const allRows: T[] = [];
  let offset = 0;

  while (offset < maxRecords) {
    const { data, error } = await fetchPage(offset, offset + pageSize - 1);
    if (error) {
      throw new SitemapDatabaseError(
        `Failed to retrieve database rows: ${error.message ?? 'Unknown database error'} (code: ${error.code ?? 'none'})`,
        error
      );
    }

    const rows = (data ?? []) as T[];
    allRows.push(...rows);

    if (rows.length < pageSize) {
      break;
    }

    offset += pageSize;
  }

  return allRows;
}

/**
 * Efficiently resolve seller entitlements in batch without N+1 RPC queries.
 * Replicates the exact canonical logic of `public.seller_entitlement(_seller, _key)`:
 * 1. If seller status is not 'active' -> 0 quota.
 * 2. Active, unexpired subscription row in seller_subscriptions (ORDER BY starts_at DESC, created_at DESC).
 * 3. Fallback to assigned plan on sellers table (only if seller has NO seller_subscriptions records).
 * 4. Fallback to default active plan.
 */
export async function batchResolveSellerEntitlements(
  sb: any,
  nowIso = new Date().toISOString()
): Promise<{
  eligibleProductSellers: Set<string>;
  eligibleServiceSellers: Set<string>;
}> {
  // 1. Fetch all active plans with entitlements in 1 query
  const { data: plansData, error: plansErr } = await sb
    .from('plans')
    .select('id,target_mode,is_default,is_active,plan_entitlements(key,int_value)')
    .eq('is_active', true);

  if (plansErr) {
    throw new SitemapDatabaseError(`Failed to load plans: ${plansErr.message}`, plansErr);
  }

  interface PlanInfo {
    target_mode: 'product' | 'service';
    max_active_listings: number;
    max_active_services: number;
  }

  const planEntitlementMap = new Map<string, PlanInfo>();
  let defaultProductEntitlements = { max_active_listings: 0, max_active_services: 0 };
  let defaultServiceEntitlements = { max_active_listings: 0, max_active_services: 0 };

  for (const p of plansData ?? []) {
    let maxListings = 0;
    let maxServices = 0;
    for (const pe of (p as any).plan_entitlements ?? []) {
      if (pe.key === 'max_active_listings') maxListings = Number(pe.int_value ?? 0);
      if (pe.key === 'max_active_services') maxServices = Number(pe.int_value ?? 0);
    }
    const mode: 'product' | 'service' = (p as any).target_mode === 'service' ? 'service' : 'product';
    const ent: PlanInfo = { target_mode: mode, max_active_listings: maxListings, max_active_services: maxServices };
    planEntitlementMap.set(p.id, ent);

    if (p.is_default) {
      if (mode === 'service') {
        defaultServiceEntitlements = ent;
      } else {
        defaultProductEntitlements = ent;
      }
    }
  }

  // 2. Fetch all active seller subscriptions (paginated)
  const activeSubs = await fetchAllRowsPaginated<any>((from, to) =>
    sb
      .from('seller_subscriptions')
      .select('seller_id,plan_id,status,starts_at,expires_at,created_at')
      .eq('status', 'active')
      .lte('starts_at', nowIso)
      .gt('expires_at', nowIso)
      .order('starts_at', { ascending: false })
      .range(from, to)
  );

  const activeSubsBySeller = new Map<string, Array<{ plan_id: string }>>();
  for (const sub of activeSubs) {
    const list = activeSubsBySeller.get(sub.seller_id) ?? [];
    list.push({ plan_id: sub.plan_id });
    activeSubsBySeller.set(sub.seller_id, list);
  }

  // 3. Fetch all seller IDs that have ever had any subscription row (to enforce step 3 rule: NOT EXISTS in seller_subscriptions)
  const allSubSellerRows = await fetchAllRowsPaginated<any>((from, to) =>
    sb
      .from('seller_subscriptions')
      .select('seller_id')
      .range(from, to)
  );
  const sellersWithAnySub = new Set<string>(allSubSellerRows.map((r: any) => String(r.seller_id)));

  // 4. Fetch all active sellers (paginated)
  const activeSellers = await fetchAllRowsPaginated<any>((from, to) =>
    sb
      .from('sellers')
      .select('id,status,mode,plan_id')
      .eq('status', 'active')
      .order('id', { ascending: true })
      .range(from, to)
  );

  const eligibleProductSellers = new Set<string>();
  const eligibleServiceSellers = new Set<string>();

  for (const s of activeSellers) {
    if (s.status && s.status !== 'active') continue;
    const sellerMode: 'product' | 'service' = s.mode === 'service' ? 'service' : 'product';

    let maxListings = 0;
    let maxServices = 0;
    let resolved = false;

    // Check step 1: active unexpired subscription matching s.mode and active plan
    const subs = activeSubsBySeller.get(s.id);
    if (subs && subs.length > 0) {
      for (const sub of subs) {
        const plan = planEntitlementMap.get(sub.plan_id);
        if (plan && plan.target_mode === sellerMode) {
          maxListings = plan.max_active_listings;
          maxServices = plan.max_active_services;
          resolved = true;
          break;
        }
      }
    }

    // Check step 2: legacy assigned plan on sellers table (only if seller has NO history in seller_subscriptions)
    if (!resolved && !sellersWithAnySub.has(s.id) && s.plan_id) {
      const plan = planEntitlementMap.get(s.plan_id);
      if (plan && plan.target_mode === sellerMode) {
        maxListings = plan.max_active_listings;
        maxServices = plan.max_active_services;
        resolved = true;
      }
    }

    // Check step 3: default active plan matching sellerMode
    if (!resolved) {
      const def = sellerMode === 'service' ? defaultServiceEntitlements : defaultProductEntitlements;
      maxListings = def.max_active_listings;
      maxServices = def.max_active_services;
    }

    if (maxListings > 0) eligibleProductSellers.add(s.id);
    if (maxServices > 0) eligibleServiceSellers.add(s.id);
  }

  return { eligibleProductSellers, eligibleServiceSellers };
}

/**
 * Query the database for all genuinely public, active, and indexable URLs
 * via the single authoritative SECURITY DEFINER parity RPC (`get_sitemap_eligible_inventory_v1`),
 * backed by a short 60s in-memory cache so burst crawler & Worker requests do zero redundant fanout.
 */
export async function loadEligibleSitemapInventory(): Promise<EligibleSitemapInventory> {
  if (cachedInventory && Date.now() < cachedInventory.expiresAt) {
    return cachedInventory.value;
  }

  const sb = publicDb();
  const { data, error } = await (sb as any).rpc('get_sitemap_eligible_inventory_v1');

  if (error || !data) {
    throw new SitemapDatabaseError(
      `Sitemap eligibility RPC failed: ${error?.message ?? 'empty payload'}`,
      error
    );
  }

  const payload = data as {
    generated_at?: string;
    location_sitemaps_enabled?: boolean;
    categories?: Array<{ slug: string; lastmod_at?: string | null; item_count?: number }>;
    subcategories?: Array<{ slug: string; category_slug: string; lastmod_at?: string | null; item_count?: number }>;
    products?: Array<{ slug: string; lastmod_at?: string | null }>;
    services?: Array<{ slug: string; lastmod_at?: string | null }>;
    showrooms?: Array<{ slug: string; lastmod_at?: string | null; item_count?: number }>;
    locations?: Array<{ canonical_path: string; lastmod_at?: string | null }>;
  };

  const seenUrls = new Set<string>();
  const dedupePush = (
    target: SitemapUrlEntry[],
    rawPath: string,
    lastmod: string | null | undefined,
    changefreq: SitemapUrlEntry['changefreq'],
    priority: string
  ) => {
    const loc = sitemapCanonicalUrl(rawPath);
    if (seenUrls.has(loc)) return;
    seenUrls.add(loc);
    target.push({ loc, lastmod: toIsoLastmod(lastmod), changefreq, priority });
  };

  const productEntries: SitemapUrlEntry[] = [];
  for (const p of payload.products ?? []) {
    const slug = (p.slug ?? '').trim();
    if (!slug) continue;
    dedupePush(productEntries, `/p/${slug}`, p.lastmod_at, 'daily', '0.8');
  }

  const serviceEntries: SitemapUrlEntry[] = [];
  for (const sv of payload.services ?? []) {
    const slug = (sv.slug ?? '').trim();
    if (!slug) continue;
    dedupePush(serviceEntries, `/service/${slug}`, sv.lastmod_at, 'weekly', '0.8');
  }

  const showroomEntries: SitemapUrlEntry[] = [];
  for (const sh of payload.showrooms ?? []) {
    const slug = (sh.slug ?? '').trim();
    if (!slug) continue;
    dedupePush(showroomEntries, `/s/${slug}`, sh.lastmod_at, 'daily', '0.7');
  }

  const categoryEntries: SitemapUrlEntry[] = [];
  let eligibleCategoriesCount = 0;
  for (const c of payload.categories ?? []) {
    const slug = (c.slug ?? '').trim();
    if (!slug) continue;
    eligibleCategoriesCount++;
    dedupePush(categoryEntries, `/c/${slug}`, c.lastmod_at, 'daily', '0.8');
  }

  let eligibleSubcategoriesCount = 0;
  for (const sub of payload.subcategories ?? []) {
    const subSlug = (sub.slug ?? '').trim();
    const catSlug = (sub.category_slug ?? '').trim();
    if (!subSlug || !catSlug) continue;
    eligibleSubcategoriesCount++;
    dedupePush(categoryEntries, `/c/${catSlug}/${subSlug}`, sub.lastmod_at, 'daily', '0.7');
  }

  const locationEntries: SitemapUrlEntry[] = [];
  if (payload.location_sitemaps_enabled !== false) {
    for (const lp of payload.locations ?? []) {
      const p = (lp.canonical_path ?? '').trim();
      if (!p.startsWith('/l/')) continue;
      dedupePush(locationEntries, p, lp.lastmod_at, 'daily', p.split('/').length === 4 ? '0.8' : '0.7');
    }
  }

  const latestMarketplaceMod =
    productEntries[0]?.lastmod ??
    serviceEntries[0]?.lastmod ??
    toIsoLastmod(payload.generated_at) ??
    new Date().toISOString();

  const staticEntries: SitemapUrlEntry[] = [];
  dedupePush(staticEntries, '/', latestMarketplaceMod, 'hourly', '1.0');
  dedupePush(staticEntries, '/services', serviceEntries[0]?.lastmod ?? latestMarketplaceMod, 'daily', '0.9');
  dedupePush(staticEntries, '/support', latestMarketplaceMod, 'weekly', '0.8');

  const inventory: EligibleSitemapInventory = {
    staticEntries,
    categoryEntries,
    productEntries,
    showroomEntries,
    serviceEntries,
    locationEntries,
    diagnostics: {
      totalPublishedProducts: (payload.products ?? []).length,
      eligibleProducts: productEntries.length,
      excludedProductsInactiveSellerOrEntitlement: 0,
      totalPublishedServices: (payload.services ?? []).length,
      eligibleServices: serviceEntries.length,
      excludedServicesInactiveSellerOrEntitlement: 0,
      totalStorefronts: (payload.showrooms ?? []).length,
      eligibleShowrooms: showroomEntries.length,
      totalActiveCategories: (payload.categories ?? []).length,
      eligibleCategories: eligibleCategoriesCount,
      totalActiveSubcategories: (payload.subcategories ?? []).length,
      eligibleSubcategories: eligibleSubcategoriesCount,
      eligibleLocationPages: locationEntries.length,
      productsMissingDescription: 0,
      servicesMissingDescription: 0,
      showroomsMissingBio: 0,
    },
  };

  cachedInventory = {
    expiresAt: Date.now() + SITEMAP_MEMORY_TTL_MS,
    value: inventory,
  };

  return inventory;
}

/**
 * Compute the list of sitemap index entries across all partitions and shards.
 * Guarantees that sitemap index entries strictly represent actual generated shards.
 */
export function buildSitemapIndexEntriesFromInventory(
  inv: EligibleSitemapInventory
): SitemapIndexEntry[] {
  const latestMod = (entries: SitemapUrlEntry[]) => {
    let best: string | null = null;
    for (const e of entries) {
      const iso = toIsoLastmod(e.lastmod);
      if (iso && (!best || iso > best)) best = iso;
    }
    return best;
  };

  const indexEntries: SitemapIndexEntry[] = [
    {
      loc: `${SITE_ORIGIN}/sitemaps/static.xml`,
      lastmod: latestMod(inv.staticEntries),
    },
    {
      loc: `${SITE_ORIGIN}/sitemaps/categories.xml`,
      lastmod: latestMod(inv.categoryEntries) ?? latestMod(inv.staticEntries),
    },
  ];

  const addFamilyShards = (
    family: 'products' | 'showrooms' | 'services' | 'locations',
    entries: SitemapUrlEntry[]
  ) => {
    if (entries.length === 0) return;
    const shardCount = Math.ceil(entries.length / SITEMAP_SHARD_SIZE);
    for (let s = 1; s <= shardCount; s++) {
      const slice = entries.slice((s - 1) * SITEMAP_SHARD_SIZE, s * SITEMAP_SHARD_SIZE);
      indexEntries.push({
        loc: `${SITE_ORIGIN}/sitemaps/${family}-${s}.xml`,
        lastmod: latestMod(slice) ?? latestMod(inv.staticEntries),
      });
    }
  };

  addFamilyShards('products', inv.productEntries);
  addFamilyShards('showrooms', inv.showroomEntries);
  addFamilyShards('services', inv.serviceEntries);
  addFamilyShards('locations', inv.locationEntries ?? []);

  return indexEntries;
}

export function xmlResponse(xml: string, status = 200): Response {
  return new Response(xml, {
    status,
    headers: {
      'Content-Type': 'application/xml; charset=utf-8',
      'Cache-Control': SITEMAP_CACHE_CONTROL,
    },
  });
}
