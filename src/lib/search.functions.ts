import { createServerFn } from "@tanstack/react-start";
import { setResponseHeader } from "@tanstack/react-start/server";
import { normalizeMarketplaceSearchQuery } from "./discovery";

function safeSetSearchCacheHeader(value: string) {
  try {
    setResponseHeader("Cache-Control", value);
  } catch {
    // Ignore outside active HTTP context (e.g. unit tests)
  }
}

async function db() {
  const { publicDb } = await import("./public-db.server");
  return publicDb();
}

async function attachSearchBadgeMarks<T extends { seller_slug?: string | null }>(
  sb: any,
  items: T[],
): Promise<Array<T & { seller_id?: string | null; seller_avatar_path?: string | null; seller_plan_name?: string | null; seller_plan_icon_key?: string | null }>> {
  const slugs = [...new Set(items.map((i) => i.seller_slug).filter((s): s is string => Boolean(s)))].sort();
  if (!slugs.length) return items as any;
  const { cachedEdgeJson } = await import("./edge-cache.server");
  const resolved = await cachedEdgeJson<{
    stores: Array<[string, { seller_id: string; avatar_path: string | null }]>;
    marks: Array<[string, { plan_name: string; icon_key: string | null }]>;
  }>({
    key: `search-badges:v1:${slugs.join(",")}`,
    sMaxAge: 60,
    staleWhileRevalidate: 180,
    shouldCache: (v) => v.stores.length > 0,
    loader: async () => {
      const { data: stores } = await sb
        .from("storefronts")
        .select("slug,seller_id,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)")
        .in("slug", slugs);
      const storeEntries: Array<[string, { seller_id: string; avatar_path: string | null }]> = [];
      const sellerIds: string[] = [];
      for (const st of (stores ?? []) as any[]) {
        if (st?.slug && st?.seller_id) {
          storeEntries.push([
            st.slug,
            { seller_id: st.seller_id, avatar_path: st.avatar?.storage_path ?? null },
          ]);
          sellerIds.push(st.seller_id);
        }
      }
      const uniqueIds = [...new Set(sellerIds)];
      const { data: activeMarks } = uniqueIds.length
        ? await (sb as any).rpc("public_active_seller_plan_marks", { p_seller_ids: uniqueIds })
        : { data: [] };
      const markEntries: Array<[string, { plan_name: string; icon_key: string | null }]> = [];
      const seen = new Set<string>();
      for (const m of (activeMarks ?? []) as any[]) {
        if (m?.seller_id && !seen.has(m.seller_id)) {
          seen.add(m.seller_id);
          markEntries.push([m.seller_id, { plan_name: m.plan_name, icon_key: m.icon_key ?? null }]);
        }
      }
      return { stores: storeEntries, marks: markEntries };
    },
  });
  const storeBySlug = new Map(resolved.stores);
  const markBySeller = new Map(resolved.marks);
  return items.map((item) => {
    const st = item.seller_slug ? storeBySlug.get(item.seller_slug) : undefined;
    const mark = st ? markBySeller.get(st.seller_id) : undefined;
    return {
      ...item,
      seller_id: (item as any).seller_id ?? st?.seller_id ?? null,
      seller_avatar_path: (item as any).seller_avatar_path ?? st?.avatar_path ?? null,
      seller_plan_name: mark?.plan_name ?? null,
      seller_plan_icon_key: mark?.icon_key ?? null,
    };
  });
}

export type ProductV2Item = {
  id: string;
  slug: string;
  title: string;
  amount: number | string | null;
  currency_code: string;
  price_unit: string | null;
  is_starting_price: boolean | null;
  city: string | null;
  state: string | null;
  location_country: string | null;
  category_name: string | null;
  category_slug: string | null;
  subcategory_name: string | null;
  subcategory_slug: string | null;
  seller_name: string | null;
  seller_slug: string | null;
  seller_id?: string | null;
  seller_avatar_path?: string | null;
  seller_plan_name?: string | null;
  seller_plan_icon_key?: string | null;
  seller_verified: boolean;
  primary_path: string | null;
  score: number;
  match_reason: string;
  distance_km: number | null;
  location_precision: "exact_entity" | "exact_storefront" | "approximate_city" | "unspecified";
  total_count: number;
};

export type ServiceV2Item = {
  id: string;
  slug: string;
  title: string;
  description: string | null;
  amount: number | string | null;
  currency_code: string;
  price_unit: string | null;
  is_starting_price: boolean | null;
  city: string | null;
  state: string | null;
  country_code: string | null;
  category_name: string | null;
  category_slug: string | null;
  seller_name: string | null;
  seller_slug: string | null;
  seller_id?: string | null;
  seller_avatar_path?: string | null;
  seller_plan_name?: string | null;
  seller_plan_icon_key?: string | null;
  seller_verified: boolean;
  media_path: string | null;
  primary_media_kind?: "image" | "video" | null;
  score: number;
  match_reason: string;
  distance_km: number | null;
  location_precision: "exact_entity" | "exact_storefront" | "approximate_city" | "unspecified";
  total_count: number;
};

export type ProviderV2Item = {
  seller_id: string;
  display_name: string;
  slug: string;
  tagline: string | null;
  bio: string | null;
  city: string | null;
  state: string | null;
  country_code: string | null;
  is_verified: boolean;
  active_services_count: number;
  sample_service_titles: string[];
  avatar_path: string | null;
  score: number;
  match_reason: string;
  distance_km: number | null;
  location_precision: "exact_entity" | "exact_storefront" | "approximate_city" | "unspecified";
  total_count: number;
};

export type ShowroomV2Item = {
  storefront_id: string;
  seller_id: string;
  display_name: string;
  slug: string;
  tagline: string | null;
  bio: string | null;
  city: string | null;
  state: string | null;
  country_code: string | null;
  is_verified: boolean;
  active_listings_count: number;
  sample_categories: string[];
  avatar_path: string | null;
  cover_path: string | null;
  score: number;
  match_reason: string;
  distance_km: number | null;
  location_precision: "exact_entity" | "exact_storefront" | "approximate_city" | "unspecified";
  total_count: number;
};

export type LocationFeedV2Item = {
  entity_type: "product" | "service";
  id: string;
  slug: string;
  title: string;
  description: string | null;
  amount: number | string | null;
  currency_code: string;
  price_unit: string | null;
  is_starting_price: boolean | null;
  city: string | null;
  state: string | null;
  country_code?: string | null;
  lat: number | null;
  lng: number | null;
  location_precision: "exact_entity" | "exact_storefront" | "approximate_city" | "unspecified";
  primary_media_path: string | null;
  primary_media_kind?: "image" | "video" | null;
  seller_name: string | null;
  seller_slug: string | null;
  seller_id?: string | null;
  seller_avatar_path?: string | null;
  seller_plan_name?: string | null;
  seller_plan_icon_key?: string | null;
  seller_verified: boolean;
  score: number;
  total_count: number;
  distance_km?: number | null;
};

export interface SearchProductsV2Input {
  q?: string;
  category?: string;
  subcategory?: string;
  minPrice?: number;
  maxPrice?: number;
  city?: string;
  state?: string;
  countryCode?: string;
  viewerCity?: string;
  viewerState?: string;
  viewerCountryCode?: string;
  expandGlobal?: boolean;
  lat?: number;
  lng?: number;
  page?: number;
  limit?: number;
}

export interface SearchServicesV2Input {
  q?: string;
  category?: string;
  subcategory?: string;
  city?: string;
  state?: string;
  countryCode?: string;
  viewerCity?: string;
  viewerState?: string;
  viewerCountryCode?: string;
  expandGlobal?: boolean;
  lat?: number;
  lng?: number;
  page?: number;
  limit?: number;
}

export interface SearchProvidersV2Input {
  q?: string;
  city?: string;
  state?: string;
  countryCode?: string;
  viewerCity?: string;
  viewerState?: string;
  viewerCountryCode?: string;
  expandGlobal?: boolean;
  lat?: number;
  lng?: number;
  page?: number;
  limit?: number;
}

export interface SearchShowroomsV2Input {
  q?: string;
  city?: string;
  state?: string;
  countryCode?: string;
  viewerCity?: string;
  viewerState?: string;
  viewerCountryCode?: string;
  expandGlobal?: boolean;
  lat?: number;
  lng?: number;
  page?: number;
  limit?: number;
}

export interface SearchLocationFeedV2Input {
  q?: string;
  minLat?: number;
  maxLat?: number;
  minLng?: number;
  maxLng?: number;
  category?: string;
  subcategory?: string;
  city?: string;
  state?: string;
  countryCode?: string;
  viewerLat?: number;
  viewerLng?: number;
  radiusKm?: number;
  page?: number;
  limit?: number;
}

export interface LogSearchEventInput {
  queryRaw: string;
  queryNormalized?: string;
  detectedIntent?: string;
  sectionTab?: string;
  resultsCount?: number;
  selectedId?: string;
  selectedType?: string;
  userCity?: string;
  userCountry?: string;
  durationMs: number;
}

async function resolveUnifiedSearchLocation(
  sb: any,
  input: {
    q?: string;
    city?: string;
    state?: string;
    countryCode?: string;
    viewerCity?: string;
    viewerState?: string;
    viewerCountryCode?: string;
    expandGlobal?: boolean;
    lat?: number;
    lng?: number;
  },
) {
  let queryText: string | null = input.q ? input.q.trim() || null : null;
  let explicitCountry = input.countryCode || null;
  let explicitState = input.state || null;
  let explicitCity = input.city || null;
  let hasExplicitOverride = Boolean(explicitCountry || explicitState || explicitCity);

  // Use the single canonical DB search-location resolver when a search query is provided.
  let resolvedViaDb = false;
  if (input.q?.trim()) {
    try {
      const { isGeoFlagEnabled } = await import("./feature-flags.server");
      const searchV3 = await isGeoFlagEnabled("ff_geo_location_search_v3");
      if (searchV3) {
        const { cachedEdgeJson } = await import("./edge-cache.server");
        const trimmedQ = input.q.trim();
        const ctx = await cachedEdgeJson<any>({
          key: `search-loc-ctx:v1:${trimmedQ.toLowerCase()}`,
          sMaxAge: 300,
          staleWhileRevalidate: 900,
          shouldCache: (v) => v !== undefined,
          loader: async () => {
            const { data: rpcCtx } = await sb.rpc("resolve_search_location_context_v1", {
              p_query: trimmedQ,
            });
            return rpcCtx ?? null;
          },
        });
        if (ctx) {
          resolvedViaDb = true;
          if (ctx.has_explicit_location && ctx.location) {
            hasExplicitOverride = true;
            queryText = ctx.cleaned_query ? String(ctx.cleaned_query).trim() || null : null;
            const loc = ctx.location;
            explicitCountry = input.countryCode || loc.country_code || explicitCountry;
            explicitState = input.state || (loc.entity_type === "region" ? loc.region_name : null) || explicitState;
            explicitCity = input.city || loc.city_name || explicitCity;
          }
        }
      }
    } catch {
      resolvedViaDb = false;
    }
  }

  // Fallback to lightweight local normalizer ONLY if the canonical DB resolver was unavailable
  if (!resolvedViaDb && input.q?.trim()) {
    const normalized = normalizeMarketplaceSearchQuery(input.q);
    const parsedLoc = normalized.parsedLocationHint;
    queryText = normalized.cleanedQuery || normalized.raw || input.q.trim() || null;
    if (parsedLoc?.countryCode || parsedLoc?.cityName) {
      hasExplicitOverride = true;
      explicitCountry = explicitCountry || parsedLoc.countryCode || null;
      explicitCity = explicitCity || parsedLoc.cityName || null;
    }
  }

  return {
    queryText,
    p_city: explicitCity,
    p_state: explicitState,
    p_country_code: explicitCountry,
    p_viewer_city: hasExplicitOverride ? null : input.viewerCity || null,
    p_viewer_state: hasExplicitOverride ? null : input.viewerState || null,
    p_viewer_country_code: hasExplicitOverride ? null : input.viewerCountryCode || null,
    p_expand_global: input.expandGlobal ?? true,
    p_user_lat: hasExplicitOverride ? null : input.lat ?? null,
    p_user_lng: hasExplicitOverride ? null : input.lng ?? null,
  };
}

export const searchProductsV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchProductsV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;
      const { cachedEdgeJson, quantizeCoordForCache } = await import("./edge-cache.server");
      const cacheKey = `v2-prod:${JSON.stringify({
        q: data?.q?.trim().toLowerCase() || "",
        cat: data?.category || "",
        sub: data?.subcategory || "",
        min: data?.minPrice ?? null,
        max: data?.maxPrice ?? null,
        c: data?.countryCode || "",
        s: data?.state || "",
        ci: data?.city || "",
        vc: data?.viewerCountryCode || "",
        vs: data?.viewerState || "",
        vci: data?.viewerCity || "",
        lat: quantizeCoordForCache(data?.lat, 0.02),
        lng: quantizeCoordForCache(data?.lng, 0.02),
        eg: data?.expandGlobal ?? true,
        limit,
        page,
      })}`;

      const result = await cachedEdgeJson({
        key: cacheKey,
        sMaxAge: 30,
        staleWhileRevalidate: 60,
        shouldCache: (v) => v.items.length > 0 || v.total === 0,
        loader: async () => {
          const sb = await db();
          const locCtx = await resolveUnifiedSearchLocation(sb, data);

          const args = {
            p_query: locCtx.queryText,
            p_category: data?.category || null,
            p_subcategory: data?.subcategory || null,
            p_min_price: data?.minPrice ?? null,
            p_max_price: data?.maxPrice ?? null,
            p_city: locCtx.p_city,
            p_state: locCtx.p_state,
            p_country_code: locCtx.p_country_code,
            p_user_lat: quantizeCoordForCache(locCtx.p_user_lat, 0.02),
            p_user_lng: quantizeCoordForCache(locCtx.p_user_lng, 0.02),
            p_viewer_city: locCtx.p_viewer_city,
            p_viewer_state: locCtx.p_viewer_state,
            p_viewer_country_code: locCtx.p_viewer_country_code,
            p_expand_global: locCtx.p_expand_global,
            p_limit: limit,
            p_offset: offset,
          };

          const { data: rows, error } = await (sb as any).rpc("search_products_v2", args);
          if (error) {
            console.error("search_products_v2 error:", error);
            return { items: [] as ProductV2Item[], total: 0, hasMore: false };
          }

          const items = await attachSearchBadgeMarks(sb, (rows ?? []) as ProductV2Item[]);
          const total = items.length > 0 ? Number(items[0].total_count) : 0;
          const hasMore = offset + items.length < total;

          return { items, total, hasMore };
        },
      });
      safeSetSearchCacheHeader("public, max-age=0, s-maxage=30, stale-while-revalidate=60");
      return result;
    } catch (err) {
      console.error("searchProductsV2Fn exception:", err);
      return { items: [] as ProductV2Item[], total: 0, hasMore: false };
    }
  });

export const searchServicesV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchServicesV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;
      const { cachedEdgeJson, quantizeCoordForCache } = await import("./edge-cache.server");
      const cacheKey = `v2-svc:${JSON.stringify({
        q: data?.q?.trim().toLowerCase() || "",
        cat: data?.category || "",
        sub: data?.subcategory || "",
        c: data?.countryCode || "",
        s: data?.state || "",
        ci: data?.city || "",
        vc: data?.viewerCountryCode || "",
        vs: data?.viewerState || "",
        vci: data?.viewerCity || "",
        lat: quantizeCoordForCache(data?.lat, 0.02),
        lng: quantizeCoordForCache(data?.lng, 0.02),
        eg: data?.expandGlobal ?? true,
        limit,
        page,
      })}`;

      const result = await cachedEdgeJson({
        key: cacheKey,
        sMaxAge: 30,
        staleWhileRevalidate: 60,
        shouldCache: (v) => v.items.length > 0 || v.total === 0,
        loader: async () => {
          const sb = await db();
          const locCtx = await resolveUnifiedSearchLocation(sb, data);

          const args = {
            p_query: locCtx.queryText,
            p_category: data?.category || null,
            p_subcategory: data?.subcategory || null,
            p_city: locCtx.p_city,
            p_state: locCtx.p_state,
            p_country_code: locCtx.p_country_code,
            p_user_lat: quantizeCoordForCache(locCtx.p_user_lat, 0.02),
            p_user_lng: quantizeCoordForCache(locCtx.p_user_lng, 0.02),
            p_viewer_city: locCtx.p_viewer_city,
            p_viewer_state: locCtx.p_viewer_state,
            p_viewer_country_code: locCtx.p_viewer_country_code,
            p_expand_global: locCtx.p_expand_global,
            p_limit: limit,
            p_offset: offset,
          };

          const { data: rows, error } = await (sb as any).rpc("search_services_v2", args);
          if (error) {
            console.error("search_services_v2 error:", error);
            return { items: [] as ServiceV2Item[], total: 0, hasMore: false };
          }

          const { resolveMediaKindsByPath } = await import("./public-db.server");
          const rawRows = (rows ?? []) as ServiceV2Item[];
          const [badgeItems, kindMap] = await Promise.all([
            attachSearchBadgeMarks(sb, rawRows),
            resolveMediaKindsByPath(sb, rawRows.map((r) => r.media_path)),
          ]);
          const items = badgeItems.map((item) => ({
            ...item,
            primary_media_kind: (item.media_path ? kindMap.get(item.media_path) : undefined) ?? "image",
          }));
          const total = items.length > 0 ? Number(items[0].total_count) : 0;
          const hasMore = offset + items.length < total;

          return { items, total, hasMore };
        },
      });
      safeSetSearchCacheHeader("public, max-age=0, s-maxage=30, stale-while-revalidate=60");
      return result;
    } catch (err) {
      console.error("searchServicesV2Fn exception:", err);
      return { items: [] as ServiceV2Item[], total: 0, hasMore: false };
    }
  });

export const searchProvidersV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchProvidersV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;
      const { cachedEdgeJson, quantizeCoordForCache } = await import("./edge-cache.server");
      const cacheKey = `v2-prov:${JSON.stringify({
        q: data?.q?.trim().toLowerCase() || "",
        c: data?.countryCode || "",
        s: data?.state || "",
        ci: data?.city || "",
        vc: data?.viewerCountryCode || "",
        vs: data?.viewerState || "",
        vci: data?.viewerCity || "",
        lat: quantizeCoordForCache(data?.lat, 0.02),
        lng: quantizeCoordForCache(data?.lng, 0.02),
        eg: data?.expandGlobal ?? true,
        limit,
        page,
      })}`;

      const result = await cachedEdgeJson({
        key: cacheKey,
        sMaxAge: 60,
        staleWhileRevalidate: 300,
        loader: async () => {
          const sb = await db();
          const locCtx = await resolveUnifiedSearchLocation(sb, data);

          const args = {
            p_query: locCtx.queryText,
            p_city: locCtx.p_city,
            p_state: locCtx.p_state,
            p_country_code: locCtx.p_country_code,
            p_user_lat: quantizeCoordForCache(locCtx.p_user_lat, 0.02),
            p_user_lng: quantizeCoordForCache(locCtx.p_user_lng, 0.02),
            p_viewer_city: locCtx.p_viewer_city,
            p_viewer_state: locCtx.p_viewer_state,
            p_viewer_country_code: locCtx.p_viewer_country_code,
            p_expand_global: locCtx.p_expand_global,
            p_limit: limit,
            p_offset: offset,
          };

          const { data: rows, error } = await (sb as any).rpc("search_providers_v2", args);
          if (error) {
            console.error("search_providers_v2 error:", error);
            return { items: [] as ProviderV2Item[], total: 0, hasMore: false };
          }

          const items = (rows ?? []) as ProviderV2Item[];
          const total = items.length > 0 ? Number(items[0].total_count) : 0;
          const hasMore = offset + items.length < total;

          return { items, total, hasMore };
        },
      });
      safeSetSearchCacheHeader("public, max-age=0, s-maxage=60, stale-while-revalidate=300");
      return result;
    } catch (err) {
      console.error("searchProvidersV2Fn exception:", err);
      return { items: [] as ProviderV2Item[], total: 0, hasMore: false };
    }
  });

export const searchShowroomsV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchShowroomsV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;
      const { cachedEdgeJson, quantizeCoordForCache } = await import("./edge-cache.server");
      const cacheKey = `v2-show:${JSON.stringify({
        q: data?.q?.trim().toLowerCase() || "",
        c: data?.countryCode || "",
        s: data?.state || "",
        ci: data?.city || "",
        vc: data?.viewerCountryCode || "",
        vs: data?.viewerState || "",
        vci: data?.viewerCity || "",
        lat: quantizeCoordForCache(data?.lat, 0.02),
        lng: quantizeCoordForCache(data?.lng, 0.02),
        eg: data?.expandGlobal ?? true,
        limit,
        page,
      })}`;

      const result = await cachedEdgeJson({
        key: cacheKey,
        sMaxAge: 60,
        staleWhileRevalidate: 300,
        loader: async () => {
          const sb = await db();
          const locCtx = await resolveUnifiedSearchLocation(sb, data);

          const args = {
            p_query: locCtx.queryText,
            p_city: locCtx.p_city,
            p_state: locCtx.p_state,
            p_country_code: locCtx.p_country_code,
            p_user_lat: quantizeCoordForCache(locCtx.p_user_lat, 0.02),
            p_user_lng: quantizeCoordForCache(locCtx.p_user_lng, 0.02),
            p_viewer_city: locCtx.p_viewer_city,
            p_viewer_state: locCtx.p_viewer_state,
            p_viewer_country_code: locCtx.p_viewer_country_code,
            p_expand_global: locCtx.p_expand_global,
            p_limit: limit,
            p_offset: offset,
          };

          const { data: rows, error } = await (sb as any).rpc("search_showrooms_v2", args);
          if (error) {
            console.error("search_showrooms_v2 error:", error);
            return { items: [] as ShowroomV2Item[], total: 0, hasMore: false };
          }

          const items = (rows ?? []) as ShowroomV2Item[];
          const total = items.length > 0 ? Number(items[0].total_count) : 0;
          const hasMore = offset + items.length < total;

          return { items, total, hasMore };
        },
      });
      safeSetSearchCacheHeader("public, max-age=0, s-maxage=60, stale-while-revalidate=300");
      return result;
    } catch (err) {
      console.error("searchShowroomsV2Fn exception:", err);
      return { items: [] as ShowroomV2Item[], total: 0, hasMore: false };
    }
  });

export const searchLocationFeedV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchLocationFeedV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 100));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;
      const { cachedEdgeJson, quantizeCoordForCache } = await import("./edge-cache.server");
      const cacheKey = `v2-loc:${JSON.stringify({
        q: data?.q?.trim().toLowerCase() || "",
        cat: data?.category || "",
        c: data?.countryCode || "",
        s: data?.state || "",
        ci: data?.city || "",
        minLat: quantizeCoordForCache(data?.minLat, 0.05),
        maxLat: quantizeCoordForCache(data?.maxLat, 0.05),
        minLng: quantizeCoordForCache(data?.minLng, 0.05),
        maxLng: quantizeCoordForCache(data?.maxLng, 0.05),
        vlat: quantizeCoordForCache(data?.viewerLat, 0.02),
        vlng: quantizeCoordForCache(data?.viewerLng, 0.02),
        r: data?.radiusKm ?? null,
        limit,
        page,
      })}`;

      const result = await cachedEdgeJson({
        key: cacheKey,
        sMaxAge: 60,
        staleWhileRevalidate: 300,
        loader: async () => {
          const sb = await db();
          const normalized = data?.q ? normalizeMarketplaceSearchQuery(data.q) : null;
          const queryText = normalized?.raw || (data?.q ? data.q.trim() : null) || null;

          const args = {
            p_query: queryText,
            p_min_lat: data?.minLat ?? null,
            p_max_lat: data?.maxLat ?? null,
            p_min_lng: data?.minLng ?? null,
            p_max_lng: data?.maxLng ?? null,
            p_category: data?.category || null,
            p_limit: limit,
            p_offset: offset,
            p_city: data?.city || null,
            p_state: data?.state || null,
            p_country_code: data?.countryCode || null,
            p_viewer_lat: data?.viewerLat ?? null,
            p_viewer_lng: data?.viewerLng ?? null,
            p_radius_km: data?.radiusKm ?? null,
          };

          const { data: rows, error } = await (sb as any).rpc("search_location_feed_nearby_v3", args);
          if (error) {
            console.error("search_location_feed_v2 error:", error);
            return { items: [] as LocationFeedV2Item[], total: 0, hasMore: false };
          }

          const { resolveMediaKindsByPath } = await import("./public-db.server");
          const rawRows = (rows ?? []) as LocationFeedV2Item[];
          const [badgeItems, kindMap] = await Promise.all([
            attachSearchBadgeMarks(sb, rawRows),
            resolveMediaKindsByPath(
              sb,
              rawRows.filter((r) => r.entity_type === "service").map((r) => r.primary_media_path),
            ),
          ]);
          const items = badgeItems.map((item) =>
            item.entity_type === "service"
              ? {
                  ...item,
                  primary_media_kind: (item.primary_media_path ? kindMap.get(item.primary_media_path) : undefined) ?? "image",
                }
              : item,
          );
          const total = items.length > 0 ? Number(items[0].total_count) : 0;
          const hasMore = offset + items.length < total;

          return { items, total, hasMore };
        },
      });
      safeSetSearchCacheHeader("public, max-age=0, s-maxage=60, stale-while-revalidate=300");
      return result;
    } catch (err) {
      console.error("searchLocationFeedV2Fn exception:", err);
      return { items: [] as LocationFeedV2Item[], total: 0, hasMore: false };
    }
  });

export const logSearchEventFn = createServerFn({ method: "POST" })
  .inputValidator((i: LogSearchEventInput) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const raw = (data.queryRaw || "").trim().slice(0, 250);
      if (!raw) return { ok: false, error: "Empty query" };

      const normalized = (data.queryNormalized || raw).toLowerCase().slice(0, 250);
      const intent = (data.detectedIntent || "broad").slice(0, 50);
      const section = (data.sectionTab || "products").slice(0, 50);

      const { data: eventId, error } = await (sb as any).rpc("log_search_event", {
        p_query_raw: raw,
        p_query_normalized: normalized,
        p_detected_intent: intent,
        p_section_tab: section,
        p_results_count: Math.max(0, data.resultsCount ?? 0),
        p_duration_ms: Math.max(0, data.durationMs || 0),
        p_selected_id: data.selectedId || null,
        p_selected_type: data.selectedType || null,
        p_user_city: data.userCity || null,
        p_user_country: data.userCountry || null,
      });

      if (error) {
        console.error("logSearchEvent error:", error);
        return { ok: false, error: error.message };
      }

      return { ok: true, id: eventId };
    } catch (err: any) {
      console.error("logSearchEventFn exception:", err);
      return { ok: false, error: err?.message };
    }
  });

export interface LocationResultItem {
  id: string;
  name: string;
  location_type: 'city' | 'lga' | 'region' | 'country';
  display_name: string;
  country_code: string;
  country_name: string;
  region_id: string | null;
  region_name: string | null;
  subregion_id: string | null;
  subregion_name: string | null;
  latitude: number | null;
  longitude: number | null;
  is_approximate: boolean;
}

export const searchLocationsFn = createServerFn({ method: "POST" })
  .inputValidator((i: { query: string; countryCode?: string; regionId?: string; limit?: number }) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const q = (data.query || "").trim();
      if (!q) return { items: [] as LocationResultItem[] };

      const { data: rows, error } = await (sb as any).rpc("search_locations_v2", {
        p_query: q,
        p_country_code: data.countryCode || null,
        p_region_id: data.regionId || null,
        p_limit: Math.min(50, Math.max(1, data.limit || 20)),
      });

      if (error) {
        console.error("searchLocations error:", error);
        return { items: [] as LocationResultItem[], error: error.message };
      }

      return { items: (rows || []) as LocationResultItem[] };
    } catch (err: any) {
      console.error("searchLocationsFn exception:", err);
      return { items: [] as LocationResultItem[], error: err?.message };
    }
  });

export const listCountriesFn = createServerFn({ method: "GET" })
  .handler(async () => {
    try {
      const { cachedEdgeJson } = await import("./edge-cache.server");
      const result = await cachedEdgeJson({
        key: "geo-countries:v1",
        sMaxAge: 600,
        staleWhileRevalidate: 1800,
        shouldCache: (v) => v.countries.length > 0,
        loader: async () => {
          const sb = await db();
          const { data: rows, error } = await (sb as any).rpc("geo_list_countries", { p_query: null, p_limit: 250, p_offset: 0 });
          if (error) {
            console.error("listCountries error:", error);
            return { countries: [] };
          }
          return { countries: rows || [] };
        },
      });
      safeSetSearchCacheHeader("public, max-age=0, s-maxage=600, stale-while-revalidate=1800");
      return result;
    } catch (err: any) {
      console.error("listCountriesFn exception:", err);
      return { countries: [] };
    }
  });

export const listRegionsFn = createServerFn({ method: "POST" })
  .inputValidator((i: { countryCode: string }) => i)
  .handler(async ({ data }) => {
    try {
      const cc = (data.countryCode || "").trim().toUpperCase();
      if (!cc) return { regions: [] };
      const { cachedEdgeJson } = await import("./edge-cache.server");
      return await cachedEdgeJson({
        key: `geo-regions:${cc}`,
        sMaxAge: 600,
        staleWhileRevalidate: 1800,
        shouldCache: (v) => v.regions.length > 0,
        loader: async () => {
          const sb = await db();
          const { data: rows, error } = await (sb as any).rpc("geo_list_regions", { p_country_code: cc, p_query: null, p_limit: 250, p_offset: 0 });
          if (error) {
            console.error("listRegions error:", error);
            return { regions: [] };
          }
          return { regions: rows || [] };
        },
      });
    } catch (err: any) {
      console.error("listRegionsFn exception:", err);
      return { regions: [] };
    }
  });

export const listSubregionsFn = createServerFn({ method: "POST" })
  .inputValidator((i: { regionId: string }) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const { data: rows, error } = await (sb as any).rpc("list_subregions_v2", {
        p_region_id: data.regionId,
      });
      if (error) {
        console.error("listSubregions error:", error);
        return { subregions: [] };
      }
      return { subregions: rows || [] };
    } catch (err: any) {
      console.error("listSubregionsFn exception:", err);
      return { subregions: [] };
    }
  });

export interface ResolvedLocationQueryItem {
  raw_query: string;
  cleaned_query: string;
  has_location: boolean;
  matched_text: string | null;
  location_type: 'city' | 'lga' | 'region' | 'country' | null;
  country_code: string | null;
  country_name: string | null;
  region_id: string | null;
  region_name: string | null;
  city_id: string | null;
  city_name: string | null;
  latitude: number | null;
  longitude: number | null;
}

export const resolveLocationQueryFn = createServerFn({ method: "POST" })
  .inputValidator((i: { query: string }) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const q = (data.query || "").trim();
      if (!q) return null;

      const { data: row, error } = await (sb as any).rpc("resolve_location_query_v2", {
        p_query: q,
      });

      if (error) {
        console.error("resolveLocationQuery error:", error);
        return null;
      }

      return (row && row.length > 0 ? row[0] : null) as ResolvedLocationQueryItem | null;
    } catch (err: any) {
      console.error("resolveLocationQueryFn exception:", err);
      return null;
    }
  });
