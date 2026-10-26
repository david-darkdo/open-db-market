import type { Database } from "@/integrations/supabase/types";

export type SearchInput = {
  q?: string;
  niche?: string;
  category?: string;
  subcategory?: string;
  state?: string;
  city?: string;
  min?: number;
  max?: number;
  page?: number;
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
