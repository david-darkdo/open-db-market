import { publicDb } from "./public-db.server";
import {
  DEFAULT_GEO_FEATURE_FLAGS,
  DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG,
  parseGeoFeatureFlags,
  parseGeoSeoEligibilityConfig,
  type GeoFeatureFlagKey,
  type GeoFeatureFlags,
  type GeoSeoEligibilityConfig,
} from "./feature-flags";

const CACHE_TTL_MS = 15_000;

let cachedPayload: {
  flags: GeoFeatureFlags;
  seoConfig: GeoSeoEligibilityConfig;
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
}> {
  const now = Date.now();
  if (!bypassCache && cachedPayload && cachedPayload.expiresAt > now) {
    return { flags: cachedPayload.flags, seoConfig: cachedPayload.seoConfig };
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
      };
    }

    const raw = (data && typeof data === "object" ? data : null) as Record<string, unknown> | null;
    const flags = parseGeoFeatureFlags(raw, env);
    const seoConfig = parseGeoSeoEligibilityConfig(raw);
    cachedPayload = { flags, seoConfig, expiresAt: now + CACHE_TTL_MS };
    return { flags, seoConfig };
  } catch (err) {
    console.error("[feature-flags] Exception reading feature flags:", err);
    return {
      flags: { ...DEFAULT_GEO_FEATURE_FLAGS },
      seoConfig: { ...DEFAULT_GEO_SEO_ELIGIBILITY_CONFIG },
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
