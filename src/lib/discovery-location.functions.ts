import { createServerFn } from "@tanstack/react-start";
import { getRequest, setResponseHeader } from "@tanstack/react-start/server";
import {
  WORLDWIDE_LOCATION,
  normalizeCanonicalLocationRow,
  type CanonicalLocation,
  type DiscoveryLocationSource,
} from "./geo-contract";
import type { GeoFeatureFlags } from "./feature-flags";

export const DISCOVERY_LOCATION_COOKIE = "zm_disc_loc";

export type DiscoveryLocationPayload = {
  location: CanonicalLocation;
  source: DiscoveryLocationSource;
  updatedAt: number;
};

export function parseDiscoveryCookieHeader(cookieHeader: string | null | undefined): DiscoveryLocationPayload | null {
  if (!cookieHeader) return null;
  const pairs = cookieHeader.split(";");
  for (const part of pairs) {
    const idx = part.indexOf("=");
    if (idx === -1) continue;
    const name = part.slice(0, idx).trim();
    if (name !== DISCOVERY_LOCATION_COOKIE) continue;
    const rawVal = part.slice(idx + 1).trim();
    if (!rawVal) return null;
    try {
      const parsed = JSON.parse(decodeURIComponent(rawVal)) as Partial<DiscoveryLocationPayload>;
      if (!parsed || !parsed.location) return null;
      if (parsed.location.entity_type === "worldwide") {
        return {
          location: WORLDWIDE_LOCATION,
          source: parsed.source === "manual" ? "manual" : "worldwide",
          updatedAt: Number(parsed.updatedAt) || Date.now(),
        };
      }
      const norm = normalizeCanonicalLocationRow(parsed.location as unknown as Record<string, unknown>);
      if (!norm) return null;
      return {
        location: norm,
        source: (parsed.source as DiscoveryLocationSource) || "manual",
        updatedAt: Number(parsed.updatedAt) || Date.now(),
      };
    } catch {
      return null;
    }
  }
  return null;
}

export type EdgeGeoHeaders = {
  countryCode: string | null;
  regionName: string | null;
  cityName: string | null;
  latitude: number | null;
  longitude: number | null;
};

export function extractCloudflareEdgeGeo(request: Request | undefined | null): EdgeGeoHeaders | null {
  if (!request) return null;
  const cf = (request as Request & { cf?: Record<string, unknown> }).cf;
  const rawCountry =
    (cf?.["country"] ? String(cf["country"]) : null) ||
    request.headers.get("cf-ipcountry") ||
    request.headers.get("x-vercel-ip-country") ||
    null;

  const countryCode =
    rawCountry && /^[A-Za-z]{2}$/.test(rawCountry.trim()) && rawCountry.toUpperCase() !== "XX" && rawCountry.toUpperCase() !== "T1"
      ? rawCountry.trim().toUpperCase()
      : null;

  const regionName =
    (cf?.["region"] ? String(cf["region"]) : null) ||
    request.headers.get("cf-region") ||
    null;

  const cityName =
    (cf?.["city"] ? String(cf["city"]) : null) ||
    request.headers.get("cf-ipcity") ||
    null;

  const latRaw = cf?.["latitude"] ?? request.headers.get("cf-iplatitude");
  const lngRaw = cf?.["longitude"] ?? request.headers.get("cf-iplongitude");
  const latitude = latRaw !== null && latRaw !== undefined && Number.isFinite(Number(latRaw)) ? Number(latRaw) : null;
  const longitude = lngRaw !== null && lngRaw !== undefined && Number.isFinite(Number(lngRaw)) ? Number(lngRaw) : null;

  if (!countryCode && !cityName && latitude === null) return null;
  return { countryCode, regionName, cityName, latitude, longitude };
}

export type DiscoveryBootstrapResult = {
  flags: GeoFeatureFlags;
  resolved: DiscoveryLocationPayload;
  edgeLocation: CanonicalLocation | null;
};

async function resolveDiscoveryBootstrapInternal(opts?: {
  setPrivateHeader?: boolean;
}): Promise<DiscoveryBootstrapResult> {
  if (opts?.setPrivateHeader) {
    try {
      setResponseHeader("Cache-Control", "private, no-store");
    } catch {
      // Safe outside active HTTP response context
    }
  }

  const { getGeoFeatureFlags } = await import("./feature-flags.server");
  const flags = await getGeoFeatureFlags();
  const request = (() => {
    try {
      return getRequest();
    } catch {
      return undefined;
    }
  })();

  const cookiePayload = parseDiscoveryCookieHeader(request?.headers.get("cookie"));
  let edgeLocation: CanonicalLocation | null = null;

  const edge = extractCloudflareEdgeGeo(request);
  if (edge && (edge.countryCode || edge.cityName || (edge.latitude !== null && edge.longitude !== null))) {
    try {
      const { cachedEdgeJson, quantizeCoordForCache } = await import("./edge-cache.server");
      const qLat = quantizeCoordForCache(edge.latitude, 0.02);
      const qLng = quantizeCoordForCache(edge.longitude, 0.02);
      const edgeCacheKey = `edge-loc:${(edge.countryCode || "xx").toLowerCase()}:${(edge.regionName || "any").toLowerCase()}:${(edge.cityName || "any").toLowerCase()}:${qLat ?? "n"}:${qLng ?? "n"}`;

      edgeLocation = await cachedEdgeJson<CanonicalLocation | null>({
        key: edgeCacheKey,
        sMaxAge: 300,
        staleWhileRevalidate: 900,
        shouldCache: (v) => v !== null,
        loader: async () => {
          const { publicDb } = await import("./public-db.server");
          const sb = publicDb();
          const { data: rows } = await (sb as any).rpc("resolve_edge_location_v1", {
            p_country_code: edge.countryCode,
            p_region_name: edge.regionName,
            p_city_name: edge.cityName,
            p_lat: edge.latitude,
            p_lng: edge.longitude,
          });
          const first = Array.isArray(rows) ? rows[0] : null;
          if (!first) return null;
          return normalizeCanonicalLocationRow({
            ...first,
            location_precision: "approximate_ip",
          });
        },
      });
    } catch (err) {
      console.warn("[discovery-location] edge location resolution fallback:", err);
    }
  }

  if (cookiePayload) {
    return { flags, resolved: cookiePayload, edgeLocation };
  }

  if (edgeLocation) {
    return {
      flags,
      resolved: {
        location: edgeLocation,
        source: "edge",
        updatedAt: Date.now(),
      },
      edgeLocation,
    };
  }

  return {
    flags,
    resolved: {
      location: WORLDWIDE_LOCATION,
      source: "worldwide",
      updatedAt: Date.now(),
    },
    edgeLocation: null,
  };
}

/**
 * Resolve initial visitor discovery location safely on the server:
 *   1. Functional user selection cookie (`zm_disc_loc`) if set.
 *   2. Cloudflare edge (`request.cf`) mapped to a canonical DB entity (`approximate_ip`).
 *   3. Worldwide fallback.
 *
 * Strict Cache Isolation (Section 13.4): marks response `private, no-store` so no visitor's
 * location cookie or edge detection can ever be cached and served to another visitor.
 */
export const getDiscoveryBootstrapFn = createServerFn({ method: "GET" }).handler(
  async (): Promise<DiscoveryBootstrapResult> =>
    resolveDiscoveryBootstrapInternal({ setPrivateHeader: true }),
);

/**
 * Loader-safe variant used inside public route SSR loaders (`/`, `/search`) so it does not
 * override outer HTML `Cache-Control` (outer Worker edge cache already keys by geo bucket).
 */
export const getLoaderDiscoveryContextFn = createServerFn({ method: "GET" }).handler(
  async (): Promise<DiscoveryBootstrapResult> =>
    resolveDiscoveryBootstrapInternal({ setPrivateHeader: false }),
);
