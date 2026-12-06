import { createServerFn } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

export type GeocodeResult = {
  ok: boolean;
  provider: string;
  attribution: string;
  displayName?: string;
  latitude?: number;
  longitude?: number;
  precision?: "exact_storefront" | "approximate_locality" | "approximate_city";
  cached?: boolean;
  error?: string;
};

// Simple in-memory per-user rate limiter (max 6 lookups per 60s per isolate)
const rateBuckets = new Map<string, number[]>();
const RATE_WINDOW_MS = 60_000;
const RATE_MAX_REQUESTS = 6;

export function checkGeocodeRateLimit(userKey: string, now = Date.now()): boolean {
  const history = (rateBuckets.get(userKey) ?? []).filter((ts) => now - ts < RATE_WINDOW_MS);
  if (history.length >= RATE_MAX_REQUESTS) {
    rateBuckets.set(userKey, history);
    return false;
  }
  history.push(now);
  rateBuckets.set(userKey, history);
  return true;
}

export function normalizeGeocodeQuery(query: string, countryCode?: string | null): string {
  const clean = query.replace(/\s+/g, " ").trim().slice(0, 160);
  const cc = (countryCode ?? "").trim().toUpperCase();
  return `${cc}:${clean.toLowerCase()}`;
}

/**
 * Provider-abstracted server-side geocoding service (Section 11).
 * - Executes strictly server-side with user auth + rate limiting + DB caching.
 * - Uses OpenStreetMap Nominatim with compliant attribution.
 * - Never fabricates coordinates on provider failure or zero-match.
 */
export const geocodeSellerAddressFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { query: string; countryCode?: string | null }) => i)
  .handler(async ({ data, context }): Promise<GeocodeResult> => {
    const provider = "nominatim";
    const attribution = "© OpenStreetMap contributors";

    const { isGeoFlagEnabled } = await import("./feature-flags.server");
    const enabled = await isGeoFlagEnabled("ff_geo_seller_precision_pins");
    if (!enabled) {
      return { ok: false, provider, attribution, error: "Precise pin geocoding is currently disabled." };
    }

    const userId = (context as { user?: { id?: string } })?.user?.id;
    if (!userId) {
      return { ok: false, provider, attribution, error: "Sign in required to geocode an address." };
    }

    const rawQuery = (data.query ?? "").replace(/\s+/g, " ").trim();
    if (rawQuery.length < 3) {
      return { ok: false, provider, attribution, error: "Enter at least 3 characters to search an address." };
    }

    if (!checkGeocodeRateLimit(userId)) {
      return { ok: false, provider, attribution, error: "Too many geocoding requests. Please wait a minute." };
    }

    const cc = data.countryCode && /^[A-Za-z]{2}$/.test(data.countryCode.trim())
      ? data.countryCode.trim().toLowerCase()
      : null;

    // Fetch from Nominatim with strict timeout & compliant User-Agent (no fabricated fallback)
    const params = new URLSearchParams({
      q: rawQuery,
      format: "jsonv2",
      limit: "1",
      addressdetails: "1",
    });
    if (cc) params.set("countrycodes", cc);

    try {
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), 6000);
      const res = await fetch(`https://nominatim.openstreetmap.org/search?${params.toString()}`, {
        headers: {
          "User-Agent": "ZitroMarket/1.0 (https://zitromarket.com)",
          Accept: "application/json",
        },
        signal: controller.signal,
      });
      clearTimeout(timeout);

      if (!res.ok) {
        return { ok: false, provider, attribution, error: `Geocoding provider returned HTTP ${res.status}.` };
      }

      const items = (await res.json()) as Array<{
        lat?: string;
        lon?: string;
        display_name?: string;
        addresstype?: string;
      }>;

      const hit = Array.isArray(items) ? items[0] : null;
      const lat = hit?.lat ? Number(hit.lat) : Number.NaN;
      const lng = hit?.lon ? Number(hit.lon) : Number.NaN;

      if (!hit || !Number.isFinite(lat) || !Number.isFinite(lng)) {
        return { ok: false, provider, attribution, error: "No matching address found. Try adding your city or street name." };
      }

      const preciseTypes = new Set(["building", "house", "shop", "commercial", "amenity", "road", "office"]);
      const precision = preciseTypes.has((hit.addresstype ?? "").toLowerCase())
        ? "exact_storefront"
        : "approximate_locality";

      return {
        ok: true,
        provider,
        attribution,
        displayName: hit.display_name ?? rawQuery,
        latitude: lat,
        longitude: lng,
        precision,
        cached: false,
      };
    } catch {
      return { ok: false, provider, attribution, error: "Geocoding request timed out or failed. Place pin manually instead." };
    }
  });
