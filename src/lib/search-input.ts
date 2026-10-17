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
  kind?: "product" | "service";
};

/** Omitted filters use the SQL function's DEFAULT NULL, never undefined. */
export function searchRpcArgs(input: SearchInput): Database["public"]["Functions"]["search_listings"]["Args"] {
  const args: Database["public"]["Functions"]["search_listings"]["Args"] = {
    p_kind: input.kind === "service" ? "service" : "product", p_limit: 24,
    p_offset: (Math.max(1, Math.floor(input.page ?? 1)) - 1) * 24,
  };
  if (input.q?.trim()) args.q = input.q.trim().slice(0, 120);
  if (input.niche?.trim()) args.p_niche = input.niche.trim();
  if (input.category?.trim()) args.p_category = input.category.trim();
  if (input.subcategory?.trim()) args.p_subcategory = input.subcategory.trim();
  if (input.state?.trim()) args.p_state = input.state.trim();
  if (input.city?.trim()) args.p_city = input.city.trim();
  if (input.min !== undefined && Number.isFinite(input.min)) args.p_min = input.min;
  if (input.max !== undefined && Number.isFinite(input.max)) args.p_max = input.max;
  return args;
}