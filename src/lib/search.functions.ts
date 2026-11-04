import { createServerFn } from "@tanstack/react-start";
import { normalizeMarketplaceSearchQuery } from "./discovery";

async function db() {
  const { publicDb } = await import("./public-db.server");
  return publicDb();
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
  seller_verified: boolean;
  media_path: string | null;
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
  lat: number | null;
  lng: number | null;
  location_precision: "exact_entity" | "exact_storefront" | "approximate_city" | "unspecified";
  primary_media_path: string | null;
  seller_name: string | null;
  seller_slug: string | null;
  seller_verified: boolean;
  score: number;
  total_count: number;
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

export const searchProductsV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchProductsV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;

      const normalized = data?.q ? normalizeMarketplaceSearchQuery(data.q) : null;
      const queryText = normalized?.raw || (data?.q ? data.q.trim() : null) || null;

      const args = {
        p_query: queryText,
        p_category: data?.category || null,
        p_subcategory: data?.subcategory || null,
        p_min_price: data?.minPrice ?? null,
        p_max_price: data?.maxPrice ?? null,
        p_city: data?.city || null,
        p_state: data?.state || null,
        p_country_code: data?.countryCode || null,
        p_user_lat: data?.lat ?? null,
        p_user_lng: data?.lng ?? null,
        p_limit: limit,
        p_offset: offset,
      };

      const { data: rows, error } = await (sb as any).rpc("search_products_v2", args);
      if (error) {
        console.error("search_products_v2 error:", error);
        return { items: [] as ProductV2Item[], total: 0, hasMore: false };
      }

      const items = (rows ?? []) as ProductV2Item[];
      const total = items.length > 0 ? Number(items[0].total_count) : 0;
      const hasMore = offset + items.length < total;

      return { items, total, hasMore };
    } catch (err) {
      console.error("searchProductsV2Fn exception:", err);
      return { items: [] as ProductV2Item[], total: 0, hasMore: false };
    }
  });

export const searchServicesV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchServicesV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;

      const normalized = data?.q ? normalizeMarketplaceSearchQuery(data.q) : null;
      const queryText = normalized?.raw || (data?.q ? data.q.trim() : null) || null;

      const args = {
        p_query: queryText,
        p_category: data?.category || null,
        p_subcategory: data?.subcategory || null,
        p_city: data?.city || null,
        p_state: data?.state || null,
        p_country_code: data?.countryCode || null,
        p_user_lat: data?.lat ?? null,
        p_user_lng: data?.lng ?? null,
        p_limit: limit,
        p_offset: offset,
      };

      const { data: rows, error } = await (sb as any).rpc("search_services_v2", args);
      if (error) {
        console.error("search_services_v2 error:", error);
        return { items: [] as ServiceV2Item[], total: 0, hasMore: false };
      }

      const items = (rows ?? []) as ServiceV2Item[];
      const total = items.length > 0 ? Number(items[0].total_count) : 0;
      const hasMore = offset + items.length < total;

      return { items, total, hasMore };
    } catch (err) {
      console.error("searchServicesV2Fn exception:", err);
      return { items: [] as ServiceV2Item[], total: 0, hasMore: false };
    }
  });

export const searchProvidersV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchProvidersV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;

      const normalized = data?.q ? normalizeMarketplaceSearchQuery(data.q) : null;
      const queryText = normalized?.raw || (data?.q ? data.q.trim() : null) || null;

      const args = {
        p_query: queryText,
        p_city: data?.city || null,
        p_state: data?.state || null,
        p_country_code: data?.countryCode || null,
        p_user_lat: data?.lat ?? null,
        p_user_lng: data?.lng ?? null,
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
    } catch (err) {
      console.error("searchProvidersV2Fn exception:", err);
      return { items: [] as ProviderV2Item[], total: 0, hasMore: false };
    }
  });

export const searchShowroomsV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchShowroomsV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;

      const normalized = data?.q ? normalizeMarketplaceSearchQuery(data.q) : null;
      const queryText = normalized?.raw || (data?.q ? data.q.trim() : null) || null;

      const args = {
        p_query: queryText,
        p_city: data?.city || null,
        p_state: data?.state || null,
        p_country_code: data?.countryCode || null,
        p_user_lat: data?.lat ?? null,
        p_user_lng: data?.lng ?? null,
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
    } catch (err) {
      console.error("searchShowroomsV2Fn exception:", err);
      return { items: [] as ShowroomV2Item[], total: 0, hasMore: false };
    }
  });

export const searchLocationFeedV2Fn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchLocationFeedV2Input) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const limit = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const offset = (page - 1) * limit;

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
      };

      const { data: rows, error } = await (sb as any).rpc("search_location_feed_v2", args);
      if (error) {
        console.error("search_location_feed_v2 error:", error);
        return { items: [] as LocationFeedV2Item[], total: 0, hasMore: false };
      }

      const items = (rows ?? []) as LocationFeedV2Item[];
      const total = items.length > 0 ? Number(items[0].total_count) : 0;
      const hasMore = offset + items.length < total;

      return { items, total, hasMore };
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

      const { data: inserted, error } = await (sb as any)
        .from("search_events")
        .insert({
          query_raw: raw,
          query_normalized: normalized,
          detected_intent: intent,
          section_tab: section,
          results_count: Math.max(0, data.resultsCount ?? 0),
          selected_id: data.selectedId || null,
          selected_type: data.selectedType || null,
          user_city: data.userCity || null,
          user_country: data.userCountry || null,
          duration_ms: Math.max(0, data.durationMs || 0),
        } as any)
        .select("id")
        .single();

      if (error) {
        console.error("logSearchEvent error:", error);
        return { ok: false, error: error.message };
      }

      return { ok: true, id: inserted?.id };
    } catch (err: any) {
      console.error("logSearchEventFn exception:", err);
      return { ok: false, error: err?.message };
    }
  });
