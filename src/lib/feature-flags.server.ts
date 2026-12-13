import { publicDb } from "./public-db.server";
import {
  DEFAULT_GEO_FEATURE_FLAGS,
  DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG,
  DEFAULT_PRODUCT_BREADCRUMB_FLAG,
  parseGeoFeatureFlags,
  parseGeoSeoEligibilityConfig,
  parseProductBreadcrumbFlag,
  type GeoFeatureFlagKey,
  type GeoFeatureFlags,
  type GeoSeoEligibilityConfig,
  type ProductBreadcrumbFlagConfig,
} from "./feature-flags";

const CACHE_TTL_MS = 15_000;

let cachedPayload: {
  flags: GeoFeatureFlags;
  seoConfig: GeoSeoEligibilityConfig;
  productBreadcrumbFlag: ProductBreadcrumbFlagConfig;
  expiresAt: number;
} | null = null;

export function invalidateGeoFeatureFlagsCache() {
  cachedPayload = null;
}

function readProcessEnv(): Record<string, string | undefined> {
  if (typeof process === "undefined" || !process.env) return {};
  return process.env as Record<string, string | undefined>;
}

async function loadFlagsAndConfig(bypassCache = false): Promise<{
  flags: GeoFeatureFlags;
  seoConfig: GeoSeoEligibilityConfig;
  productBreadcrumbFlag: ProductBreadcrumbFlagConfig;
}> {
  const now = Date.now();
  if (!bypassCache && cachedPayload && cachedPayload.expiresAt > now) {
    return {
      flags: cachedPayload.flags,
      seoConfig: cachedPayload.seoConfig,
      productBreadcrumbFlag: cachedPayload.productBreadcrumbFlag,
    };
  }

  const env = readProcessEnv();
  try {
    const sb = publicDb();
    const { data, error } = await (sb as any).rpc("get_public_feature_flags");
    if (error) {
      console.error("[feature-flags] Failed to read public feature flags:", error.message);
      return {
        flags: parseGeoFeatureFlags(null, env),
        seoConfig: { ...DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG },
        productBreadcrumbFlag: parseProductBreadcrumbFlag(null, env),
      };
    }

    const raw = (data && typeof data === "object" ? data : null) as Record<string, unknown> | null;
    const flags = parseGeoFeatureFlags(raw, env);
    const seoConfig = parseGeoSeoEligibilityConfig(raw);
    const productBreadcrumbFlag = parseProductBreadcrumbFlag(raw, env);
    cachedPayload = { flags, seoConfig, productBreadcrumbFlag, expiresAt: now + CACHE_TTL_MS };
    return { flags, seoConfig, productBreadcrumbFlag };
  } catch (err) {
    console.error("[feature-flags] Exception reading feature flags:", err);
    return {
      flags: parseGeoFeatureFlags(null, env),
      seoConfig: { ...DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG },
      productBreadcrumbFlag: parseProductBreadcrumbFlag(null, env),
    };
  }
}

export async function getGeoFeatureFlags(opts?: { bypassCache?: boolean }): Promise<GeoFeatureFlags> {
  const { flags } = await loadFlagsAndConfig(opts?.bypassCache ?? false);
  return flags;
}

export async function isGeoFlagEnabled(key: GeoFeatureFlagKey, opts?: { bypassCache?: boolean }): Promise<boolean> {
  const flags = await getGeoFeatureFlags(opts);
  return flags[key] === true;
}

export async function getGeoSeoEligibilityConfig(opts?: { bypassCache?: boolean }): Promise<GeoSeoEligibilityConfig> {
  const { seoConfig } = await loadFlagsAndConfig(opts?.bypassCache ?? false);
  return seoConfig;
}

export async function getProductBreadcrumbFlag(opts?: { bypassCache?: boolean }): Promise<ProductBreadcrumbFlagConfig> {
  const { productBreadcrumbFlag } = await loadFlagsAndConfig(opts?.bypassCache ?? false);
  return productBreadcrumbFlag;
}
