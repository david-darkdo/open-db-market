export const GEO_FEATURE_FLAG_KEYS = [
  "ff_geo_product_seo_titles",
  "ff_geo_location_seo_pages",
  "ff_geo_location_sitemaps",
  "ff_geo_local_first_feed",
  "ff_geo_location_search_v3",
  "ff_geo_map_v2",
  "ff_geo_seller_precision_pins",
] as const;

export type GeoFeatureFlagKey = (typeof GEO_FEATURE_FLAG_KEYS)[number];

export type GeoFeatureFlags = Record<GeoFeatureFlagKey, boolean>;

export const DEFAULT_GEO_FEATURE_FLAGS: GeoFeatureFlags = {
  ff_geo_product_seo_titles: false,
  ff_geo_location_seo_pages: false,
  ff_geo_location_sitemaps: false,
  ff_geo_local_first_feed: false,
  ff_geo_location_search_v3: false,
  ff_geo_map_v2: false,
  ff_geo_seller_precision_pins: false,
};

export type GeoSeoEligibilityConfig = {
  min_listings: number;
  min_distinct_sellers: number;
  include_country_category: boolean;
  include_location_category: boolean;
  include_location_subcategory: boolean;
};

export const DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG: GeoSeoEligibilityConfig = {
  min_listings: 3,
  min_distinct_sellers: 1,
  include_country_category: true,
  include_location_category: true,
  include_location_subcategory: true,
};

function parseBoolFlag(val: unknown): boolean {
  if (typeof val === "boolean") return val;
  if (typeof val === "string") return val.toLowerCase() === "true" || val === "1";
  if (val && typeof val === "object" && "enabled" in val) {
    return Boolean((val as { enabled?: unknown }).enabled);
  }
  return false;
}

function parseEnvOverride(raw: string | undefined): boolean | null {
  if (raw === undefined || raw === "") return null;
  const norm = raw.trim().toLowerCase();
  if (norm === "true" || norm === "1" || norm === "on") return true;
  if (norm === "false" || norm === "0" || norm === "off") return false;
  return null;
}

/**
 * Resolve all 7 independent global-discovery feature flags.
 * Precedence:
 *   1. Emergency global kill-switch (`FF_GEO_KILL_SWITCH=true`) -> forces all flags false.
 *   2. Per-flag environment override (`FF_GEO_PRODUCT_SEO_TITLES=true|false`, etc.).
 *   3. Database `app_settings` value (defaulting to false).
 */
export function parseGeoFeatureFlags(
  dbRows: Record<string, unknown> | null | undefined,
  env: Record<string, string | undefined> = {},
): GeoFeatureFlags {
  if (parseEnvOverride(env["FF_GEO_KILL_SWITCH"]) === true) {
    return { ...DEFAULT_GEO_FEATURE_FLAGS };
  }

  const resolved: GeoFeatureFlags = { ...DEFAULT_GEO_FEATURE_FLAGS };
  for (const key of GEO_FEATURE_FLAG_KEYS) {
    const envKey = key.toUpperCase();
    const envVal = parseEnvOverride(env[envKey]);
    if (envVal !== null) {
      resolved[key] = envVal;
    } else if (dbRows && key in dbRows) {
      resolved[key] = parseBoolFlag(dbRows[key]);
    }
  }
  return resolved;
}

export function parseGeoSeoEligibilityConfig(
  dbRows: Record<string, unknown> | null | undefined,
): GeoSeoEligibilityConfig {
  const raw = dbRows?.["geo_seo_eligibility_config"];
  if (!raw || typeof raw !== "object") {
    return { ...DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG };
  }
  const obj = raw as Record<string, unknown>;
  const minListings = Number(obj["min_listings"]);
  const minSellers = Number(obj["min_distinct_sellers"]);
  return {
    min_listings: Number.isFinite(minListings) && minListings >= 1 ? Math.floor(minListings) : DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG.min_listings,
    min_distinct_sellers: Number.isFinite(minSellers) && minSellers >= 1 ? Math.floor(minSellers) : DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG.min_distinct_sellers,
    include_country_category: obj["include_country_category"] !== false,
    include_location_category: obj["include_location_category"] !== false,
    include_location_subcategory: obj["include_location_subcategory"] !== false,
  };
}
