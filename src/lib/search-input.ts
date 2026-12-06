import type { Database } from "@/integrations/supabase/types";
import { normalizeMarketplaceSearchQuery } from "./discovery";

export type SearchInput = {
  q?: string;
  niche?: string;
  category?: string;
  subcategory?: string;
  state?: string;
  city?: string;
  country_code?: string;
  viewer_city?: string;
  viewer_state?: string;
  viewer_country_code?: string;
  user_lat?: number;
  user_lng?: number;
  min?: number;
  max?: number;
  page?: number;
  offset?: number;
  limit?: number;
  seed?: string;
  kind?: "product" | "service";
};

/** Omitted filters use the SQL function's DEFAULT NULL, never undefined. */
export function searchRpcArgs(input: SearchInput = {}): Database["public"]["Functions"]["search_listings"]["Args"] {
  const safe = input ?? {};
  const args: Database["public"]["Functions"]["search_listings"]["Args"] = {
    p_kind: safe.kind === "service" ? "service" : "product",
    p_limit: 24,
    p_offset: (Math.max(1, Math.floor(safe.page ?? 1)) - 1) * 24,
  };
  if (safe.q?.trim()) args.q = safe.q.trim().slice(0, 120);
  if (safe.niche?.trim()) args.p_niche = safe.niche.trim();
  if (safe.category?.trim()) args.p_category = safe.category.trim();
  if (safe.subcategory?.trim()) args.p_subcategory = safe.subcategory.trim();
  if (safe.state?.trim()) args.p_state = safe.state.trim();
  if (safe.city?.trim()) args.p_city = safe.city.trim();
  if (safe.min !== undefined && Number.isFinite(safe.min)) args.p_min = safe.min;
  if (safe.max !== undefined && Number.isFinite(safe.max)) args.p_max = safe.max;
  return args;
}

/** Normalized RPC arguments builder for discovery search. */
export function buildSearchListingsRpcArgs(options: {
  query?: string;
  q?: string;
  limit?: number;
  offset?: number;
  page?: number;
  niche?: string;
  category?: string;
  subcategory?: string;
  state?: string;
  city?: string;
  min?: number;
  max?: number;
  kind?: "product" | "service";
}) {
  const rawQuery = options.query ?? options.q ?? "";
  const norm = rawQuery ? normalizeMarketplaceSearchQuery(rawQuery) : null;
  const p_query = norm
    ? [norm.canonicalDimension, norm.normalized, ...norm.expandedTerms].filter(Boolean).join(" ")
    : rawQuery;
  const page = options.page ?? 1;
  const limit = options.limit ?? 24;
  const offset = options.offset !== undefined ? options.offset : (Math.max(1, page) - 1) * limit;

  return {
    p_query,
    p_niche: options.niche ?? null,
    p_category: options.category ?? null,
    p_subcategory: options.subcategory ?? null,
    p_state: options.state ?? null,
    p_city: options.city ?? null,
    p_min: options.min ?? null,
    p_max: options.max ?? null,
    p_kind: options.kind ?? "product",
    p_limit: limit,
    p_offset: offset,
  };
}
