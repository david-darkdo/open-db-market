import { createServerFn } from "@tanstack/react-start";
import { getRequest, setResponseHeader } from "@tanstack/react-start/server";

function safeSetHeader(name: string, value: string) {
  try {
    setResponseHeader(name, value);
  } catch {
    // Ignore outside active HTTP SSR response contexts (e.g. unit tests)
  }
}
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";
import { searchRpcArgs, type SearchInput } from "./search-input";
import {
  diversifyMarketplaceStream,
  normalizeMarketplaceSearchQuery,
  allocateThreeSectionDiscoveryPool,
} from "./discovery";
export type { SearchInput } from "./search-input";

async function db() {
  const { publicDb } = await import("./public-db.server");
  return publicDb();
}

async function fetchSellerPlanBadgeMap(
  sb: any,
  sellerIds: Array<string | null | undefined>,
): Promise<Map<string, { plan_name: string; icon_key: string | null }>> {
  const unique = [...new Set(sellerIds.filter((x): x is string => Boolean(x)))];
  const map = new Map<string, { plan_name: string; icon_key: string | null }>();
  if (!unique.length) return map;
  const { data: activePlans, error } = await (sb as any).rpc("public_active_seller_plan_marks", {
    p_seller_ids: unique,
  });
  if (error) throw error;
  for (const row of activePlans ?? []) {
    if (row?.seller_id && !map.has(row.seller_id)) {
      map.set(row.seller_id, { plan_name: row.plan_name, icon_key: row.icon_key ?? null });
    }
  }
  return map;
}


const DISCOVERY_POOL_LIMIT = 240;

function mapDiscoveryCandidateMeta(item: any) {
  return {
    id: item.id,
    sellerKey: item.seller_slug || item.seller_id || item.seller_name || "seller",
    categoryKey: item.category_name || item.category_slug || "category",
    subcategoryKey: item.subcategory_name || item.subcategory_slug || null,
    baseScore: Number(item.base_score ?? 1),
    qualityScore: Number(item.quality_score ?? 6),
    freshnessTimestamp: item.last_discovery_refresh_at ?? item.published_at,
    publishedAt: item.published_at,
    isVerifiedSeller: Boolean(item.seller_verified),
    locationTier: item.location_tier !== null ? Number(item.location_tier) : null,
    distanceKm: item.distance_km !== null ? Number(item.distance_km) : null,
    visibilityMultiplier: item.visibility_multiplier !== undefined && item.visibility_multiplier !== null ? Number(item.visibility_multiplier) : null,
    isPromoted: Boolean(item.is_promoted),
    visibilityTier: item.visibility_tier ?? null,
  };
}

async function getCachedActiveTaxonomyCounts(sb: any) {
  const { cachedEdgeJson } = await import("./edge-cache.server");
  const data = await cachedEdgeJson<Record<string, unknown>>({
    key: "taxonomy-counts:v1",
    sMaxAge: 120,
    staleWhileRevalidate: 600,
    shouldCache: (v) => Boolean(v && typeof v === "object"),
    loader: async () => {
      const { data: countsData, error } = await (sb as any).rpc("get_active_taxonomy_counts_v1");
      if (error) throw error;
      return (countsData ?? {}) as Record<string, unknown>;
    },
  });
  return { data, error: null as null };
}

async function getCachedDiscoveryCandidates(sb: any, args: Record<string, unknown>, limit: number) {
  const { cachedEdgeJson } = await import("./edge-cache.server");
  const key = `disc-v3:${JSON.stringify([args, limit])}`;
  return cachedEdgeJson<any[]>({
    key,
    sMaxAge: 30,
    staleWhileRevalidate: 60,
    shouldCache: (rows) => Array.isArray(rows) && rows.length > 0,
    loader: async () => {
      const { data, error } = await sb.rpc("get_discovery_feed_candidates_v3", { ...args, p_limit: limit });
      if (error) throw error;
      return Array.isArray(data) ? data : [];
    },
  });
}

export const searchListingsFn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchInput) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const pageSize = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const page = Math.max(1, Math.floor(data?.page ?? 1));
      const { quantizeCoordForCache } = await import("./edge-cache.server");

      const startIndex = (page - 1) * pageSize;
      const hasPriceFilter =
        data?.min != null ||
        data?.max != null ||
        (data as any)?.min_price != null ||
        (data as any)?.max_price != null;
      const hasNicheFilter = Boolean(data?.niche?.trim());
      const poolArgs = {
        p_mode: "product",
        p_category: data?.category || null,
        p_subcategory: data?.subcategory || null,
        p_country_code: data?.country_code || null,
        p_state: data?.state || null,
        p_city: data?.city || null,
        p_viewer_city: data?.viewer_city || data?.city || null,
        p_viewer_state: data?.viewer_state || data?.state || null,
        p_viewer_country_code: data?.viewer_country_code || data?.country_code || null,
        p_viewer_lat: quantizeCoordForCache(data?.user_lat, 0.02),
        p_viewer_lng: quantizeCoordForCache(data?.user_lng, 0.02),
      };

      // Fixed 240-item discovery pool keeps pages 1..10 coherent without mid-scroll cohort reshuffle
      // or excessive RPC payloads; explicit query/price/niche filters and tail pages >= 11 go to SQL.
      let excludedPoolIds: Set<string> | null = null;
      if (!data?.q?.trim() && !hasPriceFilter && !hasNicheFilter) {
        const candidates = await getCachedDiscoveryCandidates(sb, poolArgs, DISCOVERY_POOL_LIMIT);
        if (candidates && candidates.length > 0) {
          const rawCand = candidates as any[];
          if (startIndex < DISCOVERY_POOL_LIMIT) {
            const allocation = allocateThreeSectionDiscoveryPool(
              rawCand,
              mapDiscoveryCandidateMeta,
              {
                seed: data?.seed?.trim() || "zitro-product-discovery",
                sellerCooldownTarget: 10,
                maxPerSellerInShortWindow: 2,
                categoryCooldownTarget: 6,
                maxPerCategoryInWindow: 2,
              }
            );

            const formatted = allocation.stream.map((r: any) => ({
              id: r.id,
              listing_id: r.id,
              slug: r.slug,
              title: r.title,
              amount: r.amount,
              currency_code: r.currency_code || "NGN",
              price_unit: r.price_unit,
              is_starting_price: r.is_starting_price,
              city: r.city,
              state: r.state,
              country_code: r.country_code,
              seller_id: r.seller_id,
              seller_name: r.seller_name,
              seller_slug: r.seller_slug,
              seller_verified: r.seller_verified,
              seller_avatar_path: r.seller_avatar_path,
              seller_plan_name: r.seller_plan_name,
              seller_plan_icon_key: r.seller_plan_icon_key,
              primary_path: r.primary_path ?? r.primary_media_path ?? null,
              primary_media_path: r.primary_path ?? r.primary_media_path ?? null,
              category_name: r.category_name,
              subcategory_name: r.subcategory_name,
              published_at: r.published_at,
              last_discovery_refresh_at: r.last_discovery_refresh_at,
              quality_score: r.quality_score ?? 6,
              location_tier: r.location_tier,
              distance_km: r.distance_km,
            }));

            const total = Number(rawCand[0]?.total_candidates ?? formatted.length);
            const pagedRows = formatted.slice(startIndex, startIndex + pageSize);
            if (pagedRows.length > 0 || startIndex >= total) {
              const hasMore = startIndex + pagedRows.length < total && pagedRows.length > 0;
              safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=30, stale-while-revalidate=60");
              return {
                rows: pagedRows,
                total,
                hasMore,
              };
            }
          } else {
            excludedPoolIds = new Set(rawCand.map((r: any) => r.id).filter(Boolean));
          }
        }
      }

      // Fetch a 120-item super-window so the diversification engine can enforce
      // round-robin category rotation and 10-seller cooldown across pages seamlessly.
      const windowSize = 120;
      const windowIndex = Math.floor(((page - 1) * pageSize) / windowSize);
      const offsetInWindow = ((page - 1) * pageSize) % windowSize;

      const normalizedQ = data?.q ? normalizeMarketplaceSearchQuery(data.q) : null;
      const rpcInput: SearchInput = {
        ...data,
        q: normalizedQ?.raw ? normalizedQ.raw : data?.q,
      };
      const baseArgs = searchRpcArgs(rpcInput);
      const rpcArgs = {
        ...baseArgs,
        p_limit: windowSize,
        p_offset: windowIndex * windowSize,
      };

      const { data: rows, error } = await (sb as any).rpc("search_listings_active", rpcArgs);
      if (error) throw error;

      const rawRows = ((rows ?? []) as any[]).filter((r) => !excludedPoolIds || !excludedPoolIds.has(r.listing_id));
      if (rawRows.length === 0) {
        return { rows: [], total: 0, hasMore: false };
      }

      const ids = rawRows.map((r) => r.listing_id);
      const money = ids.length
        ? await sb
            .from("listings")
            .select("id,amount,currency_code,last_discovery_refresh_at,published_at,quality_score")
            .in("id", ids)
        : { data: [], error: null };
      if (money.error) throw money.error;
      const metaById = new Map(
        (
          (money.data as Array<{
            id: string;
            amount: number | null;
            currency_code: string;
            last_discovery_refresh_at: string | null;
            published_at: string | null;
            quality_score: number | null;
          }> | null) ?? []
        ).map((r) => [r.id, r])
      );

      const slugs = [...new Set(rawRows.map((r) => r.seller_slug).filter(Boolean))];
      const avatarsResult = slugs.length
        ? await sb
            .from("storefronts")
            .select("slug,seller_id,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)")
            .in("slug", slugs)
        : { data: [], error: null };
      if (avatarsResult.error) throw avatarsResult.error;
      const avatars = avatarsResult.data ?? [];
      const avatarBySlug = new Map(avatars.map((a: any) => [a.slug, a.avatar?.storage_path ?? null]));
      // search_listings intentionally does not return seller_id; resolve it through
      // the already-fetched storefront rows so active plan marks can be attached.
      const sellerIdBySlug = new Map(avatars.map((a: any) => [a.slug, a.seller_id]));
      const sellerIds = [...new Set([...sellerIdBySlug.values()].filter(Boolean))];
      const { data: activePlans, error: activePlansError } = sellerIds.length
        ? await (sb as any).rpc("public_active_seller_plan_marks", { p_seller_ids: sellerIds })
        : { data: [], error: null };
      if (activePlansError) throw activePlansError;
      const planBySeller = new Map<string, any>();
      for (const sub of activePlans ?? []) {
        if (!planBySeller.has(sub.seller_id)) planBySeller.set(sub.seller_id, sub);
      }

      const enriched = rawRows.map((r) => {
        const m = metaById.get(r.listing_id);
        const sellerId = sellerIdBySlug.get(r.seller_slug);
        const plan = sellerId ? planBySeller.get(sellerId) : null;
        return {
          ...r,
          seller_id: sellerId ?? r.seller_slug,
          seller_avatar_path: avatarBySlug.get(r.seller_slug) ?? null,
          seller_plan_name: plan?.plan_name ?? null,
          seller_plan_icon_key: plan?.icon_key ?? null,
          amount: m ? m.amount : (r as any).price_ngn ?? null,
          currency_code: m ? m.currency_code : "NGN",
          last_discovery_refresh_at: m?.last_discovery_refresh_at ?? null,
          published_at: m?.published_at ?? null,
          quality_score: m?.quality_score ?? 6,
        };
      });

      const isSearch = Boolean(data?.q?.trim());
      const isSingleCategory = Boolean(data?.category?.trim());
      const seed = data?.seed?.trim() || "zitro-global-feed";

      const diversified = diversifyMarketplaceStream(
        enriched,
        (item) => ({
          id: item.listing_id,
          sellerKey: item.seller_slug || item.seller_id || item.seller_name || "seller",
          categoryKey: item.category_name || "category",
          subcategoryKey: item.subcategory_name || null,
          baseScore: Number(item.score ?? 1),
          qualityScore: Number(item.quality_score ?? 6),
          freshnessTimestamp: item.last_discovery_refresh_at ?? item.published_at,
          publishedAt: item.published_at,
          isVerifiedSeller: Boolean(item.seller_verified),
        }),
        {
          mode: isSearch ? "search" : isSingleCategory ? "category" : "feed",
          seed: `${seed}:w${windowIndex}`,
          sellerCooldownTarget: 10,
          maxPerSellerInShortWindow: 2,
          categoryCooldownTarget: 6,
          maxPerCategoryInWindow: 2,
        }
      );

      const total = Number(rawRows[0]?.total_count ?? diversified.length);
      const pagedRows = diversified.slice(offsetInWindow, offsetInWindow + pageSize);
      const hasMore = windowIndex * windowSize + offsetInWindow + pagedRows.length < total && pagedRows.length > 0;

      return {
        rows: pagedRows,
        total,
        hasMore,
      };
    } catch (err) {
      console.error("searchListingsFn error:", err);
      throw err;
    }
  });

export const getTaxonomyFn = createServerFn({ method: "GET" }).handler(async () => {
  try {
    const { cachedEdgeJson } = await import("./edge-cache.server");
    const payload = await cachedEdgeJson({
      key: "taxonomy:v1",
      sMaxAge: 120,
      staleWhileRevalidate: 600,
      loader: async () => {
        const sb = await db();
        const [n, c, s, countsRes] = await Promise.all([
          sb.from("niches").select("id,name,slug,mode,description").eq("is_active", true).order("sort_order"),
          sb.from("categories").select("id,name,slug,niche_id,image_media_id,media:media_assets!categories_image_media_id_fkey(storage_path)").eq("is_active", true).order("sort_order"),
          sb.from("subcategories").select("id,name,slug,category_id").eq("is_active", true).order("sort_order"),
          getCachedActiveTaxonomyCounts(sb),
        ]);
        const queryError = n.error || c.error || s.error || countsRes.error;
        if (queryError) throw queryError;

        const countPayload = (countsRes?.data ?? {}) as {
          product_categories?: Array<{ category_id: string; count: number }>;
          product_subcategories?: Array<{ subcategory_id: string; count: number }>;
          service_categories?: Array<{ category_id: string; count: number }>;
          service_subcategories?: Array<{ subcategory_id: string; count: number }>;
        };

        const catCounts = new Map<string, number>();
        const subCounts = new Map<string, number>();

        for (const row of [...(countPayload.product_categories ?? []), ...(countPayload.service_categories ?? [])]) {
          if (row.category_id) catCounts.set(row.category_id, (catCounts.get(row.category_id) ?? 0) + Number(row.count ?? 0));
        }
        for (const row of [...(countPayload.product_subcategories ?? []), ...(countPayload.service_subcategories ?? [])]) {
          if (row.subcategory_id) subCounts.set(row.subcategory_id, (subCounts.get(row.subcategory_id) ?? 0) + Number(row.count ?? 0));
        }

        const catSlugById = new Map<string, string>();
        const categories = (c.data ?? []).map((cat: any) => {
          catSlugById.set(cat.id as string, cat.slug as string);
          return {
            id: cat.id as string,
            name: cat.name as string,
            slug: cat.slug as string,
            niche_id: cat.niche_id as string,
            image_media_id: (cat.image_media_id as string | null) ?? null,
            image_path: (cat.media?.storage_path as string | null) ?? null,
            active_count: catCounts.get(cat.id as string) ?? 0,
          };
        });

        const subcategories = (s.data ?? []).map((sub: any) => ({
          id: sub.id as string,
          name: sub.name as string,
          slug: sub.slug as string,
          category_id: sub.category_id as string,
          category_slug: catSlugById.get(sub.category_id as string) ?? "",
          active_count: subCounts.get(sub.id as string) ?? 0,
        }));

        const showrooms: Array<{
          slug: string;
          display_name: string;
          city: string | null;
          state: string | null;
          is_verified: boolean;
          item_count: number;
        }> = [];

        return { niches: n.data ?? [], categories, subcategories, showrooms };
      },
    });

    safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=120, stale-while-revalidate=600");
    return payload;
  } catch (err) {
    console.error("getTaxonomyFn error:", err);
    throw err;
  }
});

export function formatNumericSpecUnit(
  key: string | null | undefined,
  unit: string | null | undefined,
  val: number
): string {
  if ((key === "width_cm" || key === "height_cm") && unit === "m" && val >= 20) {
    return `${val} cm`;
  }
  return `${val}${unit ? " " + unit : ""}`;
}

export const getListingFn = createServerFn({ method: "GET" })
  .inputValidator((i: { slug: string }) => i)
  .handler(async ({ data }) => {
    const sb = await db();
    const { data: l } = await (sb as any)
      .from("listings")
      .select(
        "id,slug,title,description,amount,currency_code,price_unit,is_starting_price,city,state,location_country,location_city_id,location_region_id,location_locality_id,published_at,updated_at,family_id,catalogue_family_id,seller_id,quota_paused_at,quota_pause_reason,is_promoted,visibility_tier,category:categories(name,slug,niche:niches(name,slug)),subcategory:subcategories(name,slug),family:product_families(name,slug),catalogue_family:catalogue_families(name,slug)",
      )
      .eq("slug", data.slug)
      .eq("status", "published")
      .maybeSingle();
    if (!l) {
      const { data: lc } = await (sb as any).rpc("resolve_public_url_lifecycle", {
        p_entity_type: "product",
        p_slug: data.slug,
      });
      if (lc?.outcome === "redirect" && lc?.target_path) {
        return {
          lifecycleStatus: "redirect" as const,
          redirectStatus: Number(lc.http_status || 301),
          targetPath: String(lc.target_path),
        };
      }
      if (lc?.outcome === "temporarily_unavailable") {
        safeSetHeader("X-Robots-Tag", "noindex, follow");
        safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60");
        return {
          lifecycleStatus: "temporarily_unavailable" as const,
          reason: String(lc.reason || "plan_quota_exceeded"),
          // A sleeping listing can be hidden by RLS and reach this lifecycle
          // fallback. Keep the same privacy boundary as the direct-row branch.
          entity: null,
        };
      }
      if (lc?.outcome === "gone") {
        safeSetHeader("X-Robots-Tag", "noindex, follow");
        safeSetHeader("X-Zitro-Http-Status", "410");
        safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=120");
        return {
          lifecycleStatus: "gone" as const,
          reason: String(lc.reason || "permanently_removed"),
          entity: (lc.entity ?? null) as {
            id?: string;
            slug?: string;
            title?: string;
            category_slug?: string | null;
            category_name?: string | null;
            subcategory_slug?: string | null;
            subcategory_name?: string | null;
            seller_slug?: string | null;
            seller_name?: string | null;
          } | null,
        };
      }
      return null;
    }
    if ((l as any).quota_paused_at) {
      safeSetHeader("X-Robots-Tag", "noindex, follow");
      safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60");
      return {
        lifecycleStatus: "temporarily_unavailable" as const,
        reason: String((l as any).quota_pause_reason || "free_visibility_entitlement"),
        // Sleeping inventory is private: do not expose its title, category,
        // seller identity or media through the public product route.
        entity: null,
      };
    }
    const [attrs, media, seller, store, related, recRpc] = await Promise.all([
      sb
        .from("listing_attribute_values")
        .select("value_text,value_number,value_bool,attr:attribute_definitions(key,label,unit,data_type,sort_order)")
        .eq("listing_id", l.id),
      sb
        .from("listing_media")
        .select("role,position,caption,media:media_assets(storage_path,kind)")
        .eq("listing_id", l.id)
        .order("position"),
      sb.from("sellers").select("id,whatsapp_e164,is_verified,mode,city_id,region_id,country_code").eq("id", l.seller_id).maybeSingle(),
      sb.from("storefronts").select("display_name,slug,city,state,tagline,logo_path,created_at,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)").eq("seller_id", l.seller_id).maybeSingle(),
      (l.catalogue_family_id || l.family_id)
        ? (sb as any)
            .from("listings")
            .select("id,slug,title,seller_id,amount,currency_code,price_unit,is_starting_price,city,listing_media(role,media:media_assets(storage_path))")
            .eq("seller_id", l.seller_id)
            .eq(l.catalogue_family_id ? "catalogue_family_id" : "family_id", l.catalogue_family_id ?? l.family_id ?? "")
            .eq("status", "published")
            .is("quota_paused_at", null)
            .neq("id", l.id)
            .limit(8)
        : Promise.resolve({ data: [] as never[], error: null }),
      import("./edge-cache.server").then(({ cachedEdgeJson }) =>
        cachedEdgeJson<{ ids: string[]; rows: any[] }>({
          key: `listing-recs:v1:${l.id}`,
          sMaxAge: 60,
          staleWhileRevalidate: 300,
          shouldCache: (v) => Array.isArray(v?.rows),
          loader: async () => {
            const rpcRes = await sb.rpc("recommend_listings", { p_listing: l.id, p_limit: 20 });
            if (rpcRes.error) {
              console.warn("[getListingFn] recommend_listings rpc error:", rpcRes.error);
              return { ids: [], rows: [] };
            }
            const ids = ((rpcRes.data ?? []) as { listing_id: string }[]).map((r) => r.listing_id);
            if (!ids.length) return { ids: [], rows: [] };
            const rowsRes = await (sb as any)
              .from("listings")
              .select(
                "id,slug,title,amount,currency_code,price_unit,is_starting_price,city,seller_id,category_id,subcategory_id,quality_score,last_discovery_refresh_at,published_at,listing_media(role,media:media_assets(storage_path))"
              )
              .in("id", ids)
              .eq("status", "published")
              .is("quota_paused_at", null);
            return { ids, rows: (rowsRes?.data ?? []) as any[] };
          },
        })
      ).then(
        (cached) => ({ data: cached, error: null }),
        (err) => ({ data: { ids: [] as string[], rows: [] as any[] }, error: err }),
      ),
    ]);
    if ((related as any)?.error) {
      console.warn("[getListingFn] related products query error:", (related as any).error);
    }
    if ((recRpc as any)?.error) {
      console.warn("[getListingFn] recommend_listings rpc error:", (recRpc as any).error);
    }
    const recIds: string[] = (recRpc as any)?.data?.ids ?? [];
    const recRows: any[] = (recRpc as any)?.data?.rows ?? [];
    const badgeMap = await fetchSellerPlanBadgeMap(sb, [
      l.seller_id,
      ...((related.data ?? []) as any[]).map((r) => r.seller_id),
      ...(recRows as any[]).map((r) => r.seller_id),
    ]);
    const specs = (attrs.data ?? [])
      .map((a) => {
        const def = a.attr as { key?: string; label: string; unit: string | null; data_type: string; sort_order: number } | null;
        const v =
          (a.value_text ? a.value_text.split("|").join(", ") : null) ??
          (a.value_number !== null ? formatNumericSpecUnit(def?.key, def?.unit, a.value_number) : a.value_bool ? "Yes" : "No");
        return { label: def?.label ?? "", value: v, order: def?.sort_order ?? 0 };
      })
      .sort((a, b) => a.order - b.order);
    const m = (media.data ?? []).map((x) => ({
      role: x.role,
      position: x.position,
      caption: x.caption,
      path: (x.media as { storage_path: string } | null)?.storage_path ?? "",
      kind: (x.media as { kind: string } | null)?.kind ?? "image",
    }));
    const toCard = (r: any) => {
      const badge = r.seller_id ? badgeMap.get(r.seller_id) : undefined;
      return {
        id: r.id,
        slug: r.slug,
        title: r.title,
        seller_id: r.seller_id ?? null,
        amount: r.amount,
        currency_code: r.currency_code,
        price_unit: r.price_unit,
        is_starting_price: r.is_starting_price,
        city: r.city,
        primary_path: r.listing_media?.find((x: any) => x.role === "primary")?.media?.storage_path ?? null,
        seller_plan_name: badge?.plan_name ?? null,
        seller_plan_icon_key: badge?.icon_key ?? null,
      };
    };
    const rel = (related.data ?? []).map(toCard);
    const orderedRecRows = recIds
      .map((id: string, idx: number) => {
        const found = recRows.find((r: any) => r.id === id);
        return found ? { ...(found as any), _rankScore: Math.max(1, 20 - idx) } : null;
      })
      .filter(Boolean) as any[];
    const diversifiedRecs = diversifyMarketplaceStream(
      orderedRecRows,
      (r) => ({
        id: r.id,
        sellerKey: r.seller_id || "seller",
        categoryKey: r.category_id || "category",
        subcategoryKey: r.subcategory_id || null,
        baseScore: r._rankScore,
        qualityScore: r.quality_score ?? 6,
        freshnessTimestamp: r.last_discovery_refresh_at ?? r.published_at,
        publishedAt: r.published_at,
      }),
      {
        mode: "recommendations",
        seed: l.id,
        priorSellerKeys: [l.seller_id],
        sellerCooldownTarget: 8,
        maxPerSellerInShortWindow: 1,
      }
    ).slice(0, 8);
    const recommended = diversifiedRecs.map(toCard);

    // Resolve canonical geo metadata + feature flags for automatic Product SEO & navigation
    const { getGeoFeatureFlags, getProductBreadcrumbFlag } = await import("./feature-flags.server");
    const { isProductBreadcrumbNavigationEnabled } = await import("./feature-flags");
    const {
      collectProductLandingCandidatePaths,
      resolveProductNavigation,
    } = await import("./product-navigation");
    const [flags, breadcrumbFlag] = await Promise.all([
      getGeoFeatureFlags(),
      getProductBreadcrumbFlag(),
    ]);

    type ProductGeoContext = {
      countryCode: string | null;
      countryName: string | null;
      countrySlug: string | null;
      regionName: string | null;
      regionSlug: string | null;
      cityName: string | null;
      citySlug: string | null;
      metroCityName: string | null;
      metroCitySlug: string | null;
      localityName: string | null;
      localitySlug: string | null;
    };

    let geo: ProductGeoContext | null = null;
    try {
      // Geo columns are already part of the initial listing read; avoid a second
      // sequential round-trip before canonical location resolution.
      const lAny = l as {
        location_country?: string | null;
        location_city_id?: string | null;
        location_region_id?: string | null;
        location_locality_id?: string | null;
      };
      const sellerGeo = (seller.data ?? {}) as {
        city_id?: string | null;
        region_id?: string | null;
        country_code?: string | null;
      };
      const hasExplicitListingGeo = Boolean(
        lAny.location_city_id ||
          lAny.location_region_id ||
          lAny.location_country ||
          l.city ||
          l.state,
      );
      const effectiveCityId = lAny.location_city_id ?? (!hasExplicitListingGeo ? sellerGeo.city_id ?? null : null);
      const effectiveRegionId = lAny.location_region_id ?? (!hasExplicitListingGeo ? sellerGeo.region_id ?? null : null);
      const effectiveCountryCode = lAny.location_country ?? (!hasExplicitListingGeo ? sellerGeo.country_code ?? null : null);

      if (effectiveCityId) {
        const { data: cityRow } = await (sb as any)
          .from("cities")
          .select("id,name,slug,metro_city_id,region:regions(id,name,slug,country_code,country:countries(code,name,slug))")
          .eq("id", effectiveCityId)
          .maybeSingle();
        if (cityRow) {
          let metroName: string | null = null;
          let metroSlug: string | null = null;
          if (cityRow.metro_city_id) {
            const { data: metroRow } = await (sb as any)
              .from("cities")
              .select("name,slug")
              .eq("id", cityRow.metro_city_id)
              .maybeSingle();
            if (metroRow) {
              metroName = metroRow.name ?? null;
              metroSlug = metroRow.slug ?? null;
            }
          }
          let localityName: string | null = null;
          let localitySlug: string | null = null;
          if (lAny.location_locality_id) {
            const { data: locRow } = await (sb as any)
              .from("geo_localities")
              .select("name,slug")
              .eq("id", lAny.location_locality_id)
              .maybeSingle();
            if (locRow) {
              localityName = locRow.name ?? null;
              localitySlug = locRow.slug ?? null;
            }
          }
          geo = {
            countryCode: cityRow.region?.country?.code ?? cityRow.region?.country_code ?? effectiveCountryCode ?? null,
            countryName: cityRow.region?.country?.name ?? null,
            countrySlug: cityRow.region?.country?.slug ?? null,
            regionName: cityRow.region?.name ?? l.state ?? null,
            regionSlug: cityRow.region?.slug ?? null,
            cityName: cityRow.name ?? l.city ?? null,
            citySlug: cityRow.slug ?? null,
            metroCityName: metroName,
            metroCitySlug: metroSlug,
            localityName,
            localitySlug,
          };
        }
      } else if (effectiveRegionId) {
        const { data: regionRow } = await (sb as any)
          .from("regions")
          .select("id,name,slug,country_code,country:countries(code,name,slug)")
          .eq("id", effectiveRegionId)
          .maybeSingle();
        if (regionRow) {
          geo = {
            countryCode: regionRow.country?.code ?? regionRow.country_code ?? effectiveCountryCode ?? null,
            countryName: regionRow.country?.name ?? null,
            countrySlug: regionRow.country?.slug ?? null,
            regionName: regionRow.name ?? l.state ?? null,
            regionSlug: regionRow.slug ?? null,
            cityName: l.city ?? null,
            citySlug: null,
            metroCityName: null,
            metroCitySlug: null,
            localityName: null,
            localitySlug: null,
          };
        }
      } else if (l.city || l.state || effectiveCountryCode) {
        const { data: resolved } = await (sb as any).rpc("resolve_canonical_location_v1", {
          p_country_slug: null,
          p_location_slug: null,
          p_query: l.city || l.state || null,
          p_country_code: effectiveCountryCode || null,
          p_entity_type: null,
        });
        const row = Array.isArray(resolved) ? resolved[0] : null;
        if (row) {
          geo = {
            countryCode: row.country_code ?? effectiveCountryCode ?? null,
            countryName: row.country_name ?? null,
            countrySlug: row.country_slug ?? null,
            regionName: row.region_name ?? l.state ?? null,
            regionSlug: row.region_slug ?? null,
            cityName: row.city_name ?? l.city ?? null,
            citySlug: row.city_slug ?? null,
            metroCityName: row.metro_city_name ?? null,
            metroCitySlug: row.metro_city_slug ?? null,
            localityName: row.locality_name ?? null,
            localitySlug: row.locality_slug ?? null,
          };
        } else if (effectiveCountryCode) {
          const { data: coRow } = await (sb as any)
            .from("countries")
            .select("code,name,slug")
            .eq("code", effectiveCountryCode.toUpperCase())
            .maybeSingle();
          if (coRow) {
            geo = {
              countryCode: coRow.code ?? effectiveCountryCode.toUpperCase(),
              countryName: coRow.name ?? null,
              countrySlug: coRow.slug ?? null,
              regionName: l.state ?? null,
              regionSlug: null,
              cityName: l.city ?? null,
              citySlug: null,
              metroCityName: null,
              metroCitySlug: null,
              localityName: null,
              localitySlug: null,
            };
          }
        }
      }
    } catch (geoErr) {
      console.warn("[getListingFn] canonical geo resolution warning:", geoErr);
    }

    const cat = l.category as { name: string; slug: string } | null;
    const sub = l.subcategory as { name: string; slug: string } | null;
    const enhancedBreadcrumbEnabled = isProductBreadcrumbNavigationEnabled(
      breadcrumbFlag,
      cat?.slug ?? null,
    );

    const candidatePaths =
      flags.ff_geo_location_seo_pages && geo?.countrySlug && cat?.slug
        ? collectProductLandingCandidatePaths({ category: cat, subcategory: sub, geo })
        : [];

    let eligiblePathsList: string[] = [];
    if (candidatePaths.length > 0) {
      try {
        const { data: eligibleRows } = await (sb as any)
          .from("geo_seo_landing_stats")
          .select("canonical_path")
          .in("canonical_path", candidatePaths)
          .eq("is_indexable", true);
        eligiblePathsList = ((eligibleRows ?? []) as Array<{ canonical_path: string }>).map(
          (r) => r.canonical_path,
        );
      } catch {
        eligiblePathsList = [];
      }
    }

    const navigation = resolveProductNavigation({
      slug: l.slug,
      title: l.title,
      category: cat,
      subcategory: sub,
      geo,
      eligibleLandingPaths: eligiblePathsList,
      locationSeoPagesEnabled: flags.ff_geo_location_seo_pages,
      enhancedBreadcrumbEnabled,
    });

    safeSetHeader("X-Robots-Tag", "index, follow, max-image-preview:large");
    safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=30, stale-while-revalidate=60");

    return {
      lifecycleStatus: "active" as const,
      listing: l,
      specs,
      media: m,
      seller: seller.data,
      store: store.data,
      related: rel,
      recommended,
      geo,
      geoSeoEnabled: flags.ff_geo_product_seo_titles,
      contextualLanding: navigation.legacyContextualLanding,
      navigation,
      sellerPlanMark: badgeMap.get(l.seller_id) ?? null,
    };
  });

export async function resolveShowroomSlugRedirect(
  sb: any,
  requestedSlug: string
): Promise<string | null> {
  const { data: redirectRow, error: redirectError } = await sb
    .from("storefront_slug_redirects")
    .select("seller_id")
    .eq("old_slug", requestedSlug)
    .maybeSingle();
  if (redirectError || !redirectRow?.seller_id) return null;

  const { data: targetStore, error: targetError } = await sb
    .from("storefronts")
    .select("slug")
    .eq("seller_id", redirectRow.seller_id)
    .maybeSingle();
  if (targetError || !targetStore?.slug || targetStore.slug === requestedSlug) return null;
  return String(targetStore.slug);
}

export const getShowroomFn = createServerFn({ method: "GET" })
  .inputValidator((i: { slug: string }) => i)
  .handler(async ({ data }) => {
    const sb = await db();
    const { data: store, error: storeError } = await sb
      .from("storefronts")
      .select("display_name,slug,tagline,bio,city,state,country_code,city_id,logo_path,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path),cover:media_assets!storefronts_cover_media_id_fkey(storage_path),seller_id,created_at,website_url,social_platform,social_url")
      .eq("slug", data.slug)
      .maybeSingle();
    if (storeError) {
      console.error("[showroom] storefront lookup failed", { slug: data.slug, code: storeError.code, message: storeError.message, details: storeError.details, hint: storeError.hint });
      throw new Error(`SHOWROOM_STOREFRONT_QUERY_FAILED: ${storeError.message}`);
    }
    if (!store) {
      const redirectToSlug = await resolveShowroomSlugRedirect(sb, data.slug);
      if (redirectToSlug) return { redirectToSlug };
      const { data: lc } = await (sb as any).rpc("resolve_public_url_lifecycle", {
        p_entity_type: "showroom",
        p_slug: data.slug,
      });
      if (lc?.outcome === "redirect" && lc?.target_path?.startsWith("/s/")) {
        return { redirectToSlug: String(lc.target_path).slice(3) };
      }
      if (lc?.outcome === "gone") {
        safeSetHeader("X-Robots-Tag", "noindex, follow");
        safeSetHeader("X-Zitro-Http-Status", "410");
        return {
          lifecycleStatus: "gone" as const,
          reason: String(lc.reason || "showroom_closed"),
          entity: (lc.entity ?? null) as { title?: string } | null,
        };
      }
      return null;
    }

    const [sellerResult, facetsResult, countResult, servicesResult, followersResult, listingsResult, familyResult, showroomBadgeMap] = await Promise.all([
      sb.from("sellers").select("id,mode,whatsapp_e164,call_phone_e164,is_verified,niche:niches(name,slug)").eq("id", store.seller_id).maybeSingle(),
      sb.rpc("showroom_facets", { p_seller: store.seller_id }),
      (sb as any).from("listings").select("id", { count: "exact", head: true }).eq("seller_id", store.seller_id).eq("status", "published").is("quota_paused_at", null),
      (sb as any).from("services").select("id,slug,title,description,amount,currency_code,price_unit,is_starting_price,city,state,category:categories(name,slug),service_media(media:media_assets(storage_path,kind)),service_attribute_values(id,value_text,value_number,value_bool,attr:attribute_definitions(key,label,unit,data_type))").eq("seller_id", store.seller_id).eq("status", "published").is("quota_paused_at", null),
      sb.rpc("showroom_follower_count", { p_seller: store.seller_id }),
      (sb as any).from("listings")
        .select("id,slug,title,amount,currency_code,price_unit,is_starting_price,city,state,published_at,listing_media(role,media:media_assets(storage_path))")
        .eq("seller_id", store.seller_id)
        .eq("status", "published")
        .is("quota_paused_at", null)
        .order("published_at", { ascending: false })
        .range(0, SHOWROOM_PAGE - 1),
      (sb as any).from("listings")
        .select("catalogue_family_id,catalogue_family:catalogue_families(id,name,slug,category_id)")
        .eq("seller_id", store.seller_id)
        .eq("status", "published")
        .is("quota_paused_at", null)
        .not("catalogue_family_id", "is", null),
      fetchSellerPlanBadgeMap(sb, [store.seller_id]),
    ]);

    const requiredErrors = [
      { query: "seller", error: sellerResult.error },
      { query: "published product count", error: countResult.error },
      { query: "published services", error: servicesResult.error },
      { query: "initial published products", error: listingsResult.error },
    ].filter((entry) => entry.error !== null);
    if (requiredErrors.length) {
      console.error("[showroom] required data query failed", {
        slug: data.slug,
        sellerId: store.seller_id,
        failures: requiredErrors.map(({ query, error }) => ({ query, code: error!.code, message: error!.message, details: error!.details, hint: error!.hint })),
      });
      throw new Error(`SHOWROOM_DATA_QUERY_FAILED: ${requiredErrors.map(({ query, error }) => `${query}: ${error!.message}`).join("; ")}`);
    }
    if (!sellerResult.data) {
      console.error("[showroom] storefront exists but seller row is not visible", { slug: data.slug, sellerId: store.seller_id });
      return null;
    }
    const showroomBadge = showroomBadgeMap.get(store.seller_id) ?? null;
    const activeProductCount = countResult.count ?? 0;
    const activeServiceCount = servicesResult.data?.length ?? 0;
    const hasPublicInventory = activeProductCount > 0 || activeServiceCount > 0;
    if (facetsResult.error) console.warn("[showroom] category facets unavailable", facetsResult.error);
    if (followersResult.error) console.warn("[showroom] follower count unavailable", followersResult.error);

    const firstPageListings = (listingsResult.data ?? []).map((r: any) => ({
      id: r.id as string,
      slug: r.slug as string,
      title: r.title as string,
      amount: r.amount,
      currency_code: r.currency_code as string,
      price_unit: r.price_unit as string | null,
      is_starting_price: r.is_starting_price as boolean | null,
      city: r.city as string | null,
      state: r.state as string | null,
      primary_path: (r.listing_media?.find((x: any) => x.role === "primary")?.media?.storage_path as string | null) ?? null,
      seller_plan_name: showroomBadge?.plan_name ?? null,
      seller_plan_icon_key: showroomBadge?.icon_key ?? null,
    }));
    const famMap = new Map<string, { id: string; name: string; slug: string; category_id: string; listings: number }>();
    for (const row of ((familyResult as any)?.data ?? []) as any[]) {
      const fam = row.catalogue_family;
      if (!fam?.id) continue;
      const prev = famMap.get(fam.id);
      if (prev) {
        prev.listings++;
      } else {
        famMap.set(fam.id, { id: fam.id, name: fam.name, slug: fam.slug, category_id: fam.category_id, listings: 1 });
      }
    }
    const showroomFamilies = Array.from(famMap.values());

    const isEmptyOrInactive = !hasPublicInventory;

    safeSetHeader("X-Robots-Tag", isEmptyOrInactive ? "noindex, follow" : "index, follow, max-image-preview:large");
    safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60, stale-while-revalidate=300");

    return {
      lifecycleStatus: "active" as const,
      store,
      seller: sellerResult.data,
      facets: facetsResult.data ?? [],
      families: showroomFamilies,
      productCount: activeProductCount,
      followerCount: Number(followersResult.data ?? 0),
      services: (servicesResult.data ?? []).map((s: any) => ({
        ...s,
        seller_plan_name: showroomBadge?.plan_name ?? null,
        seller_plan_icon_key: showroomBadge?.icon_key ?? null,
      })),
      initialListings: firstPageListings,
      isEmptyOrInactive,
      sellerPlanMark: showroomBadge,
    };
  });

export const searchDirectoryFn = createServerFn({ method: "GET" })
  .inputValidator((i: { q: string; kind?: "all" | "seller" | "service"; category?: string; niche?: string; city?: string; offset?: number }) => i)
  .handler(async ({ data }) => {
    const sb = await db();
    const r = await sb.rpc("search_directory", {
      p_query: data.q,
      p_kind: data.kind ?? "all",
      p_category: data.category ?? "",
      p_niche: data.niche ?? "",
      p_city: data.city ?? "",
      p_offset: data.offset ?? 0,
    });
    if (r.error) throw new Error(r.error.message);
    return r.data ?? [];
  });

export const searchSellersFn = createServerFn({ method: "GET" })
  .inputValidator((i: { q: string }) => i)
  .handler(async ({ data }) => {
    const q = (data?.q ?? "").trim();
    if (q.length < 2) return [];
    const sb = await db();
    const r = await sb.rpc("search_directory", { p_query: q, p_kind: "seller" });
    if (r.error) throw new Error(r.error.message);
    return (r.data ?? []).map((row: any) => ({
      display_name: row.title,
      slug: row.slug,
      tagline: row.description,
      city: row.city,
      state: row.state,
    }));
  });

export const getRequestOrigin = createServerFn({ method: "GET" }).handler(() => {
  const req = getRequest();
  const url = new URL(req.url);
  const sandboxHost = url.hostname === "localhost" ? req.headers.get("x-forwarded-host") : null;
  return sandboxHost ? `https://${sandboxHost}` : url.origin;
});

export const SHOWROOM_PAGE = 24;
/** Incremental, filterable showroom grid: published listings only, one page at a time. */
export const getShowroomListingsFn = createServerFn({ method: "GET" })
  .inputValidator((i: { sellerId: string; category?: string; subcategory?: string; family?: string; offset?: number }) => i)
  .handler(async ({ data }) => {
    const sb = await db();
    let q = (sb as any)
      .from("listings")
      .select("id,slug,title,amount,currency_code,price_unit,is_starting_price,city,state,published_at,listing_media(role,media:media_assets(storage_path))")
      .eq("seller_id", data.sellerId)
      .eq("status", "published")
      .is("quota_paused_at", null);
    if (data.category) q = q.eq("category_id", data.category);
    if (data.subcategory) q = q.eq("subcategory_id", data.subcategory);
    if (data.family) q = q.eq("catalogue_family_id", data.family);
    const off = Math.max(0, data.offset ?? 0);
    const [{ data: rows, error }, badgeMap] = await Promise.all([
      q.order("published_at", { ascending: false }).range(off, off + SHOWROOM_PAGE - 1),
      fetchSellerPlanBadgeMap(sb, [data.sellerId]),
    ]);
    if (error) throw new Error(error.message);
    const sellerBadge = badgeMap.get(data.sellerId) ?? null;
    return (rows ?? []).map((r: any) => ({
      id: r.id,
      slug: r.slug,
      title: r.title,
      amount: r.amount,
      currency_code: r.currency_code,
      price_unit: r.price_unit,
      is_starting_price: r.is_starting_price,
      city: r.city,
      state: r.state,
      primary_path: r.listing_media?.find((x: any) => x.role === "primary")?.media?.storage_path ?? null,
      seller_plan_name: sellerBadge?.plan_name ?? null,
      seller_plan_icon_key: sellerBadge?.icon_key ?? null,
    }));
  });

/** Owner-only inventory preview for an expired showroom. RLS and the owner check
 * ensure unpublished/expired inventory is never exposed to public visitors. */
export const getOwnerInactiveShowroomListingsFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { sellerId: string }) => i)
  .handler(async ({ context, data }) => {
    const { data: seller, error: sellerError } = await context.supabase
      .from("sellers")
      .select("id")
      .eq("id", data.sellerId)
      .eq("owner_id", context.userId)
      .maybeSingle();
    if (sellerError) throw new Error(sellerError.message);
    if (!seller) throw new Error("FORBIDDEN: showroom owner only");

    const { data: rows, error } = await context.supabase
      .from("listings")
      .select("id,slug,title,amount,currency_code,price_unit,is_starting_price,city,state,status,published_at,quota_paused_at,quota_pause_reason,is_promoted,listing_media(role,media:media_assets(storage_path))")
      .eq("seller_id", data.sellerId)
      .in("status", ["published", "draft"])
      .order("updated_at", { ascending: false })
      .limit(100);
    if (error) throw new Error(error.message);
    return (rows ?? []).map((r: any) => ({
      id: r.id,
      slug: r.slug,
      title: r.title,
      amount: r.amount,
      currency_code: r.currency_code,
      price_unit: r.price_unit,
      is_starting_price: r.is_starting_price,
      city: r.city,
      state: r.state,
      primary_path: r.listing_media?.find((x: any) => x.role === "primary")?.media?.storage_path ?? null,
      is_draft: r.status === "draft",
      is_quota_paused: r.status === "published" && Boolean(r.quota_paused_at),
      quota_pause_reason: r.quota_pause_reason ?? null,
      is_promoted: Boolean(r.is_promoted),
    }));
  });

export const getOwnerInactiveShowroomServicesFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { sellerId: string }) => i)
  .handler(async ({ context, data }) => {
    const { data: seller, error: sellerError } = await context.supabase
      .from("sellers")
      .select("id")
      .eq("id", data.sellerId)
      .eq("owner_id", context.userId)
      .maybeSingle();
    if (sellerError) throw new Error(sellerError.message);
    if (!seller) throw new Error("FORBIDDEN: showroom owner only");

    const { data: rows, error } = await (context.supabase as any)
      .from("services")
      .select("id,slug,title,description,amount,currency_code,price_unit,is_starting_price,city,state,status,quota_paused_at,quota_pause_reason,is_promoted,category:categories(name,slug),service_media(media:media_assets(storage_path,kind))")
      .eq("seller_id", data.sellerId)
      .in("status", ["published", "draft"])
      .order("updated_at", { ascending: false })
      .limit(100);
    if (error) throw new Error(error.message);
    return (rows ?? []).map((r: any) => ({
      ...r,
      is_draft: r.status === "draft",
      is_quota_paused: r.status === "published" && Boolean(r.quota_paused_at),
      quota_pause_reason: r.quota_pause_reason ?? null,
      is_promoted: Boolean(r.is_promoted),
    }));
  });

export const getServicesMarketplaceFn = createServerFn({ method: "GET" })
  .inputValidator((i?: SearchInput) => i ?? {})
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const pageSize = Math.max(1, Math.min(data?.limit ?? 24, 60));
      const offset =
        data?.offset !== undefined
          ? Math.max(0, data.offset)
          : (Math.max(1, Math.floor(data?.page ?? 1)) - 1) * pageSize;

      // Resolve category ID if category slug provided
      let categoryId: string | null = null;
      if (data?.category) {
        const { data: cat } = await sb.from("categories").select("id").eq("slug", data.category).maybeSingle();
        if (cat) categoryId = cat.id;
        else return { items: [], total: 0, hasMore: false };
      }

      // Resolve subcategory ID if subcategory slug provided
      let subcategoryId: string | null = null;
      if (data?.subcategory) {
        const { data: sub } = await sb.from("subcategories").select("id").eq("slug", data.subcategory).maybeSingle();
        if (sub) subcategoryId = sub.id;
        else return { items: [], total: 0, hasMore: false };
      }

      // If search query is provided, use search_directory (p_kind = 'service') for FTS + trigram + synonym matching
      const matchedServiceScores = new Map<string, number>();
      const rawQ = data?.q?.trim() ?? "";

      // Discovery candidate pool with 30% / 30% / 40% cohort distribution when no search query
      if (!rawQ && offset < DISCOVERY_POOL_LIMIT) {
        const { quantizeCoordForCache } = await import("./edge-cache.server");
        const candidates = await getCachedDiscoveryCandidates(sb, {
          p_mode: "service",
          p_category: data?.category || null,
          p_subcategory: data?.subcategory || null,
          p_country_code: (data as any)?.country_code || null,
          p_state: data?.state || null,
          p_city: data?.city || null,
          p_viewer_city: (data as any)?.viewer_city || data?.city || null,
          p_viewer_state: (data as any)?.viewer_state || data?.state || null,
          p_viewer_country_code: (data as any)?.viewer_country_code || (data as any)?.country_code || null,
          p_viewer_lat: quantizeCoordForCache((data as any)?.user_lat, 0.02),
          p_viewer_lng: quantizeCoordForCache((data as any)?.user_lng, 0.02),
        }, DISCOVERY_POOL_LIMIT);

        if (candidates && candidates.length > 0) {
          const rawCand = candidates as any[];
          const allocation = allocateThreeSectionDiscoveryPool(
            rawCand,
            mapDiscoveryCandidateMeta,
            {
              seed: data?.seed?.trim() || "zitro-services-discovery",
              sellerCooldownTarget: 10,
              maxPerSellerInShortWindow: 2,
              categoryCooldownTarget: 6,
              maxPerCategoryInWindow: 2,
            }
          );

          const formatted = allocation.stream.map((r: any) => ({
            id: r.id,
            slug: r.slug,
            title: r.title,
            description: r.description,
            amount: r.amount,
            currency_code: r.currency_code || "NGN",
            price_unit: r.price_unit,
            is_starting_price: r.is_starting_price,
            city: r.city,
            state: r.state,
            country_code: r.country_code,
            primary_path: r.primary_path ?? r.primary_media_path ?? null,
            primary_media_path: r.primary_path ?? r.primary_media_path ?? null,
            category_name: r.category_name,
            seller_id: r.seller_id,
            seller_name: r.seller_name,
            seller_slug: r.seller_slug,
            seller_avatar_path: r.seller_avatar_path,
            seller_verified: r.seller_verified,
            seller_plan_name: r.seller_plan_name,
            seller_plan_icon_key: r.seller_plan_icon_key,
            published_at: r.published_at,
            last_discovery_refresh_at: r.last_discovery_refresh_at,
            quality_score: r.quality_score ?? 6,
            location_tier: r.location_tier,
            distance_km: r.distance_km,
            store: {
              display_name: r.seller_name,
              slug: r.seller_slug,
              city: r.city,
              state: r.state,
              avatar: r.seller_avatar_path ? { storage_path: r.seller_avatar_path } : null,
            },
            seller: {
              id: r.seller_id,
              is_verified: r.seller_verified,
            },
          }));

          const total = Number(rawCand[0]?.total_candidates ?? formatted.length);
          const startIndex = offset;
          const pagedItems = formatted.slice(startIndex, startIndex + pageSize);
          if (pagedItems.length > 0 || startIndex >= total) {
            const hasMore = startIndex + pagedItems.length < total && pagedItems.length > 0;
            const { resolveMediaKindsByPath } = await import("./public-db.server");
            const kindMap = await resolveMediaKindsByPath(
              sb,
              pagedItems.map((item) => item.primary_media_path),
            );

            safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=30, stale-while-revalidate=60");
            return {
              items: pagedItems.map((item) => ({
                ...item,
                primary_media_kind:
                  (item.primary_media_path ? kindMap.get(item.primary_media_path) : undefined) ?? "image",
              })),
              total,
              hasMore,
            };
          }
        }
      }
      if (rawQ) {
        const normQ = normalizeMarketplaceSearchQuery(rawQ);
        const { data: dirRows } = await sb.rpc("search_directory", {
          p_query: normQ.raw,
          p_kind: "service",
          p_category: data?.category ?? "",
          p_niche: "",
          p_city: data?.city ?? "",
          p_limit: 100,
          p_offset: 0,
        });
        for (const r of (dirRows ?? []) as any[]) {
          if (r.kind === "service" && r.id) {
            matchedServiceScores.set(r.id, Number(r.score ?? 10));
          }
        }
      }

      let query = sb
        .from("services")
        .select(
          `
          id,
          title,
          slug,
          description,
          amount,
          currency_code,
          price_unit,
          is_starting_price,
          city,
          state,
          seller_id,
          created_at,
          published_at,
          last_discovery_refresh_at,
          quality_score,
          category:categories(id,name,slug),
          subcategory:subcategories(id,name,slug),
          seller:sellers!services_seller_id_fkey!inner(id,is_verified,whatsapp_e164,status),
          service_media(id,position,media:media_assets(storage_path,kind)),
          service_attribute_values(id,value_text,value_number,value_bool,attr:attribute_definitions(key,label,unit,data_type))
        `,
          { count: "exact" }
        )
        .eq("status", "published")
        .eq("seller.status", "active");

      if (categoryId) {
        query = query.eq("category_id", categoryId);
      }
      if (subcategoryId) {
        query = query.eq("subcategory_id", subcategoryId);
      }
      if (data?.city) {
        query = query.ilike("city", `%${data.city}%`);
      }
      if (data?.state) {
        query = query.ilike("state", `%${data.state}%`);
      }
      if (rawQ) {
        if (matchedServiceScores.size > 0) {
          query = query.in("id", [...matchedServiceScores.keys()]);
        } else {
          const normQ = normalizeMarketplaceSearchQuery(rawQ);
          const safeTerm = (normQ.cleanedQuery || rawQ).replace(/[%_,]/g, "");
          query = query.or(`title.ilike.%${safeTerm}%,description.ilike.%${safeTerm}%,search_text.ilike.%${safeTerm}%`);
        }
      }

      const { data: rows, error, count } = await query
        .order("last_discovery_refresh_at", { ascending: false })
        .limit(120);

      if (error) throw error;

      const rawItems = (rows ?? []) as any[];
      if (rawItems.length === 0) {
        return { items: [], total: 0, hasMore: false };
      }

      const sellerIds = [...new Set(rawItems.map((s: any) => s.seller_id).filter(Boolean))];
      const [storesRes, svcBadgeMap] = await Promise.all([
        sellerIds.length
          ? sb
              .from("storefronts")
              .select("seller_id,display_name,slug,city,state,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)")
              .in("seller_id", sellerIds)
          : Promise.resolve({ data: [] as any[] }),
        fetchSellerPlanBadgeMap(sb, sellerIds),
      ]);
      const stores = storesRes.data ?? [];

      const storeBySeller = new Map(stores.map((st: any) => [st.seller_id, st]));

      const enriched = rawItems.map((s: any) => {
        const badge = s.seller_id ? svcBadgeMap.get(s.seller_id) : undefined;
        const orderedMedia = [...(s.service_media ?? [])].sort(
          (a: any, b: any) => Number(a?.position ?? 0) - Number(b?.position ?? 0),
        );
        const firstMedia = orderedMedia[0]?.media;
        return {
          ...s,
          service_media: orderedMedia,
          primary_media_path: firstMedia?.storage_path ?? null,
          primary_media_kind: firstMedia?.kind ?? "image",
          store: storeBySeller.get(s.seller_id) ?? null,
          seller_plan_name: badge?.plan_name ?? null,
          seller_plan_icon_key: badge?.icon_key ?? null,
          _searchScore: matchedServiceScores.get(s.id) ?? 1,
        };
      });

      const isSearch = Boolean(rawQ);
      const isSingleCategory = Boolean(data?.category?.trim());
      const seed = data?.seed?.trim() || "zitro-services-feed";

      const diversified = diversifyMarketplaceStream(
        enriched,
        (item) => ({
          id: item.id,
          sellerKey: item.store?.slug || item.seller_id || "service-seller",
          categoryKey: item.category?.slug || item.category?.name || "service-category",
          subcategoryKey: item.subcategory?.slug || item.subcategory?.name || null,
          baseScore: item._searchScore,
          qualityScore: Number(item.quality_score ?? 6),
          freshnessTimestamp: item.last_discovery_refresh_at ?? item.published_at ?? item.created_at,
          publishedAt: item.published_at ?? item.created_at,
          isVerifiedSeller: Boolean(item.seller?.is_verified),
        }),
        {
          mode: isSearch ? "search" : isSingleCategory ? "category" : "feed",
          seed,
          sellerCooldownTarget: 10,
          maxPerSellerInShortWindow: 2,
          categoryCooldownTarget: 6,
          maxPerCategoryInWindow: 2,
        }
      );

      const total = count ?? diversified.length;
      const pagedItems = diversified.slice(offset, offset + pageSize);
      const hasMore = offset + pagedItems.length < diversified.length && pagedItems.length > 0;

      return {
        items: pagedItems,
        total,
        hasMore,
      };
    } catch (err) {
      console.error("getServicesMarketplaceFn error:", err);
      return { items: [], total: 0, hasMore: false };
    }
  });

export const getServiceFn = createServerFn({ method: "GET" })
  .inputValidator((i: { slug: string }) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const { data: s, error } = await (sb as any)
        .from("services")
        .select(`
          id,
          title,
          slug,
          description,
          amount,
          currency_code,
          price_unit,
          is_starting_price,
          city,
          state,
          country_code,
          published_at,
          created_at,
          updated_at,
          seller_id,
          quota_paused_at,
          quota_pause_reason,
          is_promoted,
          category:categories(id,name,slug),
          subcategory:subcategories(id,name,slug),
          seller:sellers!services_seller_id_fkey(id,is_verified,whatsapp_e164,status,mode),
          service_media(id,position,caption,media:media_assets(storage_path,kind)),
          service_attribute_values(id,value_text,value_number,value_bool,attr:attribute_definitions(key,label,unit,data_type,sort_order))
        `)
        .eq("slug", data.slug)
        .eq("status", "published")
        .maybeSingle();

      if (error) {
        console.error("getServiceFn query error:", error);
        return null;
      }
      if (!s) {
        const { data: lc } = await (sb as any).rpc("resolve_public_url_lifecycle", {
          p_entity_type: "service",
          p_slug: data.slug,
        });
        if (lc?.outcome === "redirect" && lc?.target_path) {
          return {
            lifecycleStatus: "redirect" as const,
            redirectStatus: Number(lc.http_status || 301),
            targetPath: String(lc.target_path),
          };
        }
        if (lc?.outcome === "temporarily_unavailable") {
          safeSetHeader("X-Robots-Tag", "noindex, follow");
          safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60");
          return {
            lifecycleStatus: "temporarily_unavailable" as const,
            reason: String(lc.reason || "plan_quota_exceeded"),
            entity: lc.entity ?? null,
          };
        }
        if (lc?.outcome === "gone") {
          safeSetHeader("X-Robots-Tag", "noindex, follow");
          safeSetHeader("X-Zitro-Http-Status", "410");
          safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=120");
          return {
            lifecycleStatus: "gone" as const,
            reason: String(lc.reason || "permanently_removed"),
            entity: lc.entity ?? null,
          };
        }
        return null;
      }
      if (s.seller && s.seller.status !== "active") {
        safeSetHeader("X-Robots-Tag", "noindex, follow");
        return {
          lifecycleStatus: "temporarily_unavailable" as const,
          reason: "seller_inactive",
          entity: {
            id: s.id,
            slug: s.slug,
            title: s.title,
            category_slug: (s.category as any)?.slug ?? null,
            category_name: (s.category as any)?.name ?? null,
          },
        };
      }

      if ((s as any).quota_paused_at) {
        safeSetHeader("X-Robots-Tag", "noindex, follow");
        return {
          lifecycleStatus: "temporarily_unavailable" as const,
          reason: String((s as any).quota_pause_reason || "free_visibility_entitlement"),
          entity: {
            id: s.id,
            slug: s.slug,
            title: s.title,
            category_slug: (s.category as any)?.slug ?? null,
            category_name: (s.category as any)?.name ?? null,
          },
        };
      }

      const [{ data: store }, svcBadgeMap] = await Promise.all([
        sb
          .from("storefronts")
          .select("display_name,slug,city,state,bio,tagline,logo_path,created_at,avatar:media_assets!storefronts_avatar_media_id_fkey(storage_path)")
          .eq("seller_id", s.seller_id)
          .maybeSingle(),
        fetchSellerPlanBadgeMap(sb, [s.seller_id]),
      ]);

      safeSetHeader("X-Robots-Tag", "index, follow, max-image-preview:large");
      safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60, stale-while-revalidate=300");

      return {
        lifecycleStatus: "active" as const,
        service: s,
        store: store ?? null,
        sellerPlanMark: svcBadgeMap.get(s.seller_id) ?? null,
        media: (s.service_media ?? [])
          .sort((a: any, b: any) => (a.position ?? 0) - (b.position ?? 0))
          .map((m: any) => ({
            id: m.id,
            caption: m.caption,
            storage_path: m.media?.storage_path ?? null,
            kind: m.media?.kind ?? "image",
          })),
        attributes: (s.service_attribute_values ?? [])
          .map((v: any) => {
            const val =
              v.value_text ??
              (v.value_number !== null
                ? `${v.value_number}${v.attr?.unit ? " " + v.attr.unit : ""}`
                : v.value_bool
                ? "Yes"
                : "No");
            return {
              label: v.attr?.label ?? "",
              value: val,
              order: v.attr?.sort_order ?? 0,
            };
          })
          .sort((a: any, b: any) => a.order - b.order),
      };
    } catch (err) {
      console.error("getServiceFn error:", err);
      return null;
    }
  });


export const CATEGORY_LANDING_PAGE_SIZE = 24;

export const getCategoryLandingFn = createServerFn({ method: "GET" })
  .inputValidator((i: { category: string; sub?: string | undefined; page?: number | undefined; limit?: number | undefined }) => i)
  .handler(async ({ data }) => {
    try {
      const sb = await db();
      const catSlug = (data.category ?? "").trim();
      if (!catSlug) return null;

      const subSlug = (data.sub ?? "").trim();
      const lookupRedirect = async (oldPath: string) => {
        const { data: redir } = await (sb as any)
          .from("seo_url_redirects")
          .select("target_path,http_status")
          .eq("old_path", oldPath)
          .maybeSingle();
        if (redir?.target_path) {
          return {
            redirectTo: redir.target_path as string,
            statusCode: (redir.http_status === 302 ? 302 : 301) as 301 | 302,
          };
        }
        return null;
      };

      const { data: catRow, error: catErr } = await sb
        .from("categories")
        .select(
          "id,name,slug,niche_id,image_media_id,media:media_assets!categories_image_media_id_fkey(storage_path),niche:niches(id,name,slug,mode,description)"
        )
        .eq("slug", catSlug)
        .eq("is_active", true)
        .maybeSingle();

      if (catErr) return null;
      if (!catRow) {
        return await lookupRedirect(subSlug ? `/c/${catSlug}/${subSlug}` : `/c/${catSlug}`);
      }

      const nicheObj = (catRow as any).niche as {
        id: string;
        name: string;
        slug: string;
        mode: "product" | "service";
        description: string | null;
      } | null;
      const mode: "product" | "service" = nicheObj?.mode === "service" ? "service" : "product";

      const [subsRes, siblingsRes, countsRes] = await Promise.all([
        sb
          .from("subcategories")
          .select("id,name,slug,category_id")
          .eq("category_id", catRow.id)
          .eq("is_active", true)
          .order("sort_order"),
        sb
          .from("categories")
          .select("id,name,slug,media:media_assets!categories_image_media_id_fkey(storage_path)")
          .eq("niche_id", catRow.niche_id)
          .eq("is_active", true)
          .neq("id", catRow.id)
          .order("sort_order")
          .limit(24),
        getCachedActiveTaxonomyCounts(sb),
      ]);

      const countPayload = (countsRes?.data ?? {}) as {
        product_categories?: Array<{ category_id: string; count: number }>;
        product_subcategories?: Array<{ subcategory_id: string; count: number }>;
        service_categories?: Array<{ category_id: string; count: number }>;
        service_subcategories?: Array<{ subcategory_id: string; count: number }>;
      };

      const catItemCounts = new Map<string, number>();
      const subItemCounts = new Map<string, number>();
      for (const row of [...(countPayload.product_categories ?? []), ...(countPayload.service_categories ?? [])]) {
        if (row.category_id) catItemCounts.set(row.category_id, (catItemCounts.get(row.category_id) ?? 0) + Number(row.count ?? 0));
      }
      for (const row of [...(countPayload.product_subcategories ?? []), ...(countPayload.service_subcategories ?? [])]) {
        if (row.subcategory_id) subItemCounts.set(row.subcategory_id, (subItemCounts.get(row.subcategory_id) ?? 0) + Number(row.count ?? 0));
      }

      const subcategories = (subsRes.data ?? []).map((s: any) => ({
        id: s.id as string,
        name: s.name as string,
        slug: s.slug as string,
        description: (s.description as string | null) ?? null,
        category_id: s.category_id as string,
        active_count: subItemCounts.get(s.id as string) ?? 0,
      }));

      let activeSub: (typeof subcategories)[number] | null = null;
      if (subSlug) {
        const foundSub = subcategories.find((s) => s.slug === subSlug);
        if (!foundSub) {
          return await lookupRedirect(`/c/${catSlug}/${subSlug}`);
        }
        activeSub = foundSub;
      }

      const siblingCategories = (siblingsRes.data ?? []).map((c: any) => ({
        id: c.id as string,
        name: c.name as string,
        slug: c.slug as string,
        image_path: (c.media?.storage_path as string | null) ?? null,
        active_count: catItemCounts.get(c.id as string) ?? 0,
      }));

      const page = Math.max(1, Math.floor(data.page ?? 1));
      const pageSize = Math.max(1, Math.min(data.limit ?? CATEGORY_LANDING_PAGE_SIZE, 48));

      const categoryInfo = {
        id: catRow.id as string,
        name: catRow.name as string,
        slug: catRow.slug as string,
        description: ((catRow as any).description as string | null) ?? null,
        image_path: ((catRow as any).media?.storage_path as string | null) ?? null,
        niche: nicheObj,
      };

      if (mode === "service") {
        const svcRes = await getServicesMarketplaceFn({
          data: {
            category: categoryInfo.slug,
            ...(activeSub ? { subcategory: activeSub.slug } : {}),
            page,
            limit: pageSize,
            seed: `cat-svc-${categoryInfo.slug}-${activeSub?.slug ?? "all"}`,
          },
        });
        const total = svcRes.total ?? 0;
        const totalPages = Math.max(1, Math.ceil(total / pageSize));
        safeSetHeader("X-Robots-Tag", total === 0 ? "noindex, follow" : "index, follow, max-image-preview:large");
        safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60, stale-while-revalidate=300");
        return {
          mode,
          category: categoryInfo,
          subcategory: activeSub,
          subcategories,
          siblingCategories,
          page,
          pageSize,
          total,
          totalPages,
          hasMore: svcRes.hasMore,
          products: [] as any[],
          services: svcRes.items ?? [],
        };
      }

      const prodRes = await searchListingsFn({
        data: {
          category: categoryInfo.slug,
          ...(activeSub ? { subcategory: activeSub.slug } : {}),
          page,
          limit: pageSize,
          seed: `cat-prod-${categoryInfo.slug}-${activeSub?.slug ?? "all"}`,
        },
      });
      let locationLinks: Array<{
        canonical_path: string;
        label: string;
        listing_count: number;
      }> = [];
      if (categoryInfo?.id) {
        try {
          const geoSb = await db();
          let geoQuery = (geoSb as any)
            .from("geo_seo_landing_stats")
            .select("canonical_path, location_name, country_name, eligible_listing_count")
            .eq("is_indexable", true)
            .eq("category_id", categoryInfo.id);

          if (activeSub?.id) {
            geoQuery = geoQuery.eq("subcategory_id", activeSub.id);
          } else {
            geoQuery = geoQuery.is("subcategory_id", null);
          }

          const { data: geoRows } = await geoQuery
            .order("eligible_listing_count", { ascending: false })
            .limit(12);

          locationLinks = ((geoRows ?? []) as Array<{
            canonical_path: string;
            location_name: string | null;
            country_name: string | null;
            eligible_listing_count: number | null;
          }>)
            .filter((r) => Boolean(r.canonical_path))
            .map((r) => ({
              canonical_path: r.canonical_path,
              label: r.location_name || r.country_name || "Location",
              listing_count: Number(r.eligible_listing_count ?? 0),
            }));
        } catch {
          locationLinks = [];
        }
      }

      const total = prodRes.total ?? 0;
      const totalPages = Math.max(1, Math.ceil(total / pageSize));
      safeSetHeader("X-Robots-Tag", total === 0 ? "noindex, follow" : "index, follow, max-image-preview:large");
      safeSetHeader("Cache-Control", "public, max-age=0, s-maxage=60, stale-while-revalidate=300");
      return {
        mode,
        category: { ...categoryInfo, locationLinks },
        subcategory: activeSub,
        subcategories,
        siblingCategories,
        locationLinks,
        page,
        pageSize,
        total,
        totalPages,
        hasMore: prodRes.hasMore,
        products: prodRes.rows ?? [],
        services: [] as any[],
      };
    } catch (err) {
      console.error("getCategoryLandingFn error:", err);
      return null;
    }
  });

export const getListingConversationFn = createServerFn({ method: "GET" })
  .inputValidator((i: { entityType: string; slug: string }) => i)
  .handler(async ({ data }) => {
    if (data.entityType !== "product" && data.entityType !== "service") {
      return { found: false as const };
    }
    try {
      const sb = await db();
      const { data: rpcData, error } = await (sb as any).rpc(
        "get_listing_conversation_context",
        {
          p_entity_type: data.entityType,
          p_slug: data.slug,
        }
      );
      if (error || !rpcData?.found) {
        return { found: false as const };
      }
      return rpcData as { found: true; [key: string]: any };
    } catch (err) {
      console.error("getListingConversationFn error:", err);
      return { found: false as const };
    }
  });
