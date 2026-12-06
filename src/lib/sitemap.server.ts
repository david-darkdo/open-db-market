import { SITE_ORIGIN, canonicalPath } from './seo.ts';
import { publicDb } from './public-db.server.ts';

export const SITEMAP_SHARD_SIZE = 10_000;
export const SITEMAP_PAGE_SIZE = 1_000;

export const SITEMAP_CACHE_CONTROL =
  'public, max-age=0, s-maxage=900, stale-while-revalidate=86400';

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
 * following Zitro Market's strict eligibility and pagination rules.
 * Never silently truncates inventory or masks database failures.
 */
export async function loadEligibleSitemapInventory(): Promise<EligibleSitemapInventory> {
  const sb = publicDb();
  const nowIso = new Date().toISOString();

  // 1. Fetch batched seller entitlements in 3 clean paginated queries (zero N+1)
  const { eligibleProductSellers, eligibleServiceSellers } =
    await batchResolveSellerEntitlements(sb, nowIso);

  // 2. Fetch published listings with deterministic ordering & pagination
  const rawListings = await fetchAllRowsPaginated<{
    id: string;
    slug: string;
    title: string;
    description: string | null;
    seller_id: string;
    category_id: string | null;
    subcategory_id: string | null;
    updated_at: string | null;
    published_at: string | null;
  }>((from, to) =>
    sb
      .from('listings')
      .select('id,slug,title,description,seller_id,category_id,subcategory_id,updated_at,published_at')
      .eq('status', 'published')
      .order('published_at', { ascending: false })
      .order('id', { ascending: true })
      .range(from, to)
  );

  // 3. Fetch published services with deterministic ordering & pagination
  const rawServices = await fetchAllRowsPaginated<{
    id: string;
    slug: string;
    title: string;
    description: string | null;
    seller_id: string;
    category_id: string | null;
    subcategory_id: string | null;
    updated_at: string | null;
    published_at: string | null;
  }>((from, to) =>
    sb
      .from('services')
      .select('id,slug,title,description,seller_id,category_id,subcategory_id,updated_at,published_at')
      .eq('status', 'published')
      .order('published_at', { ascending: false })
      .order('id', { ascending: true })
      .range(from, to)
  );

  // 4. Fetch storefronts with deterministic ordering & pagination
  const rawStorefronts = await fetchAllRowsPaginated<{
    slug: string;
    display_name: string;
    bio: string | null;
    tagline: string | null;
    seller_id: string;
    created_at: string | null;
  }>((from, to) =>
    sb
      .from('storefronts')
      .select('slug,display_name,bio,tagline,seller_id,created_at')
      .order('seller_id', { ascending: true })
      .range(from, to)
  );

  // 5. Fetch active categories with deterministic ordering & pagination
  const rawCategories = await fetchAllRowsPaginated<{
    id: string;
    slug: string;
    name: string;
    is_active: boolean;
    updated_at: string | null;
  }>((from, to) =>
    sb
      .from('categories')
      .select('id,slug,name,is_active,updated_at')
      .eq('is_active', true)
      .order('sort_order', { ascending: true })
      .order('id', { ascending: true })
      .range(from, to)
  );

  // 6. Fetch active subcategories with deterministic ordering & pagination
  const rawSubcategories = await fetchAllRowsPaginated<{
    id: string;
    slug: string;
    name: string;
    category_id: string;
    is_active: boolean;
    updated_at: string | null;
  }>((from, to) =>
    sb
      .from('subcategories')
      .select('id,slug,name,category_id,is_active,updated_at')
      .eq('is_active', true)
      .order('sort_order', { ascending: true })
      .order('id', { ascending: true })
      .range(from, to)
  );

  const categoryActiveCount = new Map<string, number>();
  const categoryLatestMod = new Map<string, string>();
  const subcategoryActiveCount = new Map<string, number>();
  const subcategoryLatestMod = new Map<string, string>();
  const sellerActiveItemCount = new Map<string, number>();
  const sellerLatestMod = new Map<string, string>();

  const updateLatest = (map: Map<string, string>, key: string, candidate: string | null | undefined) => {
    const iso = toIsoLastmod(candidate);
    if (!iso) return;
    const prev = map.get(key);
    if (!prev || iso > prev) {
      map.set(key, iso);
    }
  };

  const productEntries: SitemapUrlEntry[] = [];
  let productsMissingDescription = 0;

  for (const l of rawListings) {
    const slug = (l.slug ?? '').trim();
    if (!slug) continue;
    if (!eligibleProductSellers.has(l.seller_id)) continue;

    if (!l.description || l.description.trim().length < 20) {
      productsMissingDescription++;
    }

    const lastmod = toIsoLastmod(l.updated_at || l.published_at);
    productEntries.push({
      loc: sitemapCanonicalUrl(`/p/${slug}`),
      lastmod,
      changefreq: 'daily',
      priority: '0.8',
    });

    sellerActiveItemCount.set(l.seller_id, (sellerActiveItemCount.get(l.seller_id) ?? 0) + 1);
    updateLatest(sellerLatestMod, l.seller_id, lastmod);

    if (l.category_id) {
      categoryActiveCount.set(l.category_id, (categoryActiveCount.get(l.category_id) ?? 0) + 1);
      updateLatest(categoryLatestMod, l.category_id, lastmod);
    }
    if (l.subcategory_id) {
      subcategoryActiveCount.set(
        l.subcategory_id,
        (subcategoryActiveCount.get(l.subcategory_id) ?? 0) + 1
      );
      updateLatest(subcategoryLatestMod, l.subcategory_id, lastmod);
    }
  }

  const serviceEntries: SitemapUrlEntry[] = [];
  let servicesMissingDescription = 0;

  for (const s of rawServices) {
    const slug = (s.slug ?? '').trim();
    if (!slug) continue;
    if (!eligibleServiceSellers.has(s.seller_id)) continue;

    if (!s.description || s.description.trim().length < 20) {
      servicesMissingDescription++;
    }

    const lastmod = toIsoLastmod(s.updated_at || s.published_at);
    serviceEntries.push({
      loc: sitemapCanonicalUrl(`/service/${slug}`),
      lastmod,
      changefreq: 'weekly',
      priority: '0.8',
    });

    sellerActiveItemCount.set(s.seller_id, (sellerActiveItemCount.get(s.seller_id) ?? 0) + 1);
    updateLatest(sellerLatestMod, s.seller_id, lastmod);

    if (s.category_id) {
      categoryActiveCount.set(s.category_id, (categoryActiveCount.get(s.category_id) ?? 0) + 1);
      updateLatest(categoryLatestMod, s.category_id, lastmod);
    }
    if (s.subcategory_id) {
      subcategoryActiveCount.set(
        s.subcategory_id,
        (subcategoryActiveCount.get(s.subcategory_id) ?? 0) + 1
      );
      updateLatest(subcategoryLatestMod, s.subcategory_id, lastmod);
    }
  }

  const showroomEntries: SitemapUrlEntry[] = [];
  let showroomsMissingBio = 0;

  for (const st of rawStorefronts) {
    const slug = (st.slug ?? '').trim();
    if (!slug) continue;
    const isSellerEligible =
      eligibleProductSellers.has(st.seller_id) || eligibleServiceSellers.has(st.seller_id);
    const hasPublishedInventory = (sellerActiveItemCount.get(st.seller_id) ?? 0) > 0;
    if (!isSellerEligible || !hasPublishedInventory) continue;

    if (!st.bio && !st.tagline) {
      showroomsMissingBio++;
    }

    const lastmod = sellerLatestMod.get(st.seller_id) ?? toIsoLastmod(st.created_at);
    showroomEntries.push({
      loc: sitemapCanonicalUrl(`/s/${slug}`),
      lastmod,
      changefreq: 'daily',
      priority: '0.7',
    });
  }

  const categorySlugById = new Map<string, string>();
  const categoryEntries: SitemapUrlEntry[] = [];
  let eligibleCategoriesCount = 0;
  let eligibleSubcategoriesCount = 0;

  for (const c of rawCategories) {
    const slug = (c.slug ?? '').trim();
    if (!slug) continue;
    categorySlugById.set(c.id, slug);
    const count = categoryActiveCount.get(c.id) ?? 0;
    if (count <= 0) continue;

    eligibleCategoriesCount++;
    categoryEntries.push({
      loc: sitemapCanonicalUrl(`/c/${slug}`),
      lastmod: categoryLatestMod.get(c.id) ?? toIsoLastmod(c.updated_at),
      changefreq: 'daily',
      priority: '0.8',
    });
  }

  for (const sub of rawSubcategories) {
    const subSlug = (sub.slug ?? '').trim();
    const parentSlug = categorySlugById.get(sub.category_id);
    if (!subSlug || !parentSlug) continue;
    const count = subcategoryActiveCount.get(sub.id) ?? 0;
    if (count <= 0) continue;

    eligibleSubcategoriesCount++;
    categoryEntries.push({
      loc: sitemapCanonicalUrl(`/c/${parentSlug}/${subSlug}`),
      lastmod: subcategoryLatestMod.get(sub.id) ?? toIsoLastmod(sub.updated_at),
      changefreq: 'daily',
      priority: '0.7',
    });
  }

  const latestMarketplaceMod =
    productEntries[0]?.lastmod ?? serviceEntries[0]?.lastmod ?? new Date().toISOString();

  // Static indexable pages ONLY (never include /search which is noindex)
  const staticEntries: SitemapUrlEntry[] = [
    {
      loc: `${SITE_ORIGIN}/`,
      lastmod: latestMarketplaceMod,
      changefreq: 'hourly',
      priority: '1.0',
    },
    {
      loc: `${SITE_ORIGIN}/services`,
      lastmod: serviceEntries[0]?.lastmod ?? latestMarketplaceMod,
      changefreq: 'daily',
      priority: '0.9',
    },
    {
      loc: `${SITE_ORIGIN}/support`,
      lastmod: latestMarketplaceMod,
      changefreq: 'weekly',
      priority: '0.8',
    },
  ];

  // 7. Independently flag-gated location SEO landing pages (/l/...) from pre-aggregated geo_seo_landing_stats
  // Never inserts /p/ product URLs; existing product sitemaps retain exclusive ownership of product URLs.
  const locationEntries: SitemapUrlEntry[] = [];
  try {
    const { isGeoFlagEnabled } = await import('./feature-flags.server.ts');
    const locationsEnabled = await isGeoFlagEnabled('ff_geo_location_sitemaps');
    if (locationsEnabled) {
      const rawLocationPages = await fetchAllRowsPaginated<{
        canonical_path: string;
        page_level: string;
        last_listing_updated_at: string | null;
        refreshed_at: string | null;
      }>((from, to) =>
        (sb as any)
          .from('geo_seo_landing_stats')
          .select('canonical_path,page_level,last_listing_updated_at,refreshed_at')
          .eq('is_indexable', true)
          .order('canonical_path', { ascending: true })
          .range(from, to)
      );

      for (const lp of rawLocationPages) {
        const p = (lp.canonical_path ?? '').trim();
        if (!p.startsWith('/l/')) continue;
        locationEntries.push({
          loc: sitemapCanonicalUrl(p),
          lastmod: toIsoLastmod(lp.last_listing_updated_at || lp.refreshed_at),
          changefreq: 'daily',
          priority: lp.page_level === 'country_category' ? '0.8' : '0.7',
        });
      }
    }
  } catch (locErr) {
    // Do not degrade existing core sitemaps if optional location stats lookup fails
    console.warn('[sitemap] Location sitemap lookup skipped:', locErr);
  }

  return {
    staticEntries,
    categoryEntries,
    productEntries,
    showroomEntries,
    serviceEntries,
    locationEntries,
    diagnostics: {
      totalPublishedProducts: rawListings.length,
      eligibleProducts: productEntries.length,
      excludedProductsInactiveSellerOrEntitlement: Math.max(0, rawListings.length - productEntries.length),
      totalPublishedServices: rawServices.length,
      eligibleServices: serviceEntries.length,
      excludedServicesInactiveSellerOrEntitlement: Math.max(0, rawServices.length - serviceEntries.length),
      totalStorefronts: rawStorefronts.length,
      eligibleShowrooms: showroomEntries.length,
      totalActiveCategories: rawCategories.length,
      eligibleCategories: eligibleCategoriesCount,
      totalActiveSubcategories: rawSubcategories.length,
      eligibleSubcategories: eligibleSubcategoriesCount,
      eligibleLocationPages: locationEntries.length,
      productsMissingDescription,
      servicesMissingDescription,
      showroomsMissingBio,
    },
  };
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
