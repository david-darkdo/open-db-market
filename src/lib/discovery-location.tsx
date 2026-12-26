import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { useQuery } from "@tanstack/react-query";
import { useAuth } from "@/lib/auth";
import { supabase } from "@/integrations/supabase/client";
import {
  DEFAULT_GEO_FEATURE_FLAGS,
  type GeoFeatureFlags,
} from "@/lib/feature-flags";
import {
  WORLDWIDE_LOCATION,
  normalizeCanonicalLocationRow,
  type CanonicalLocation,
  type DiscoveryLocationSource,
} from "@/lib/geo-contract";
import {
  DISCOVERY_LOCATION_COOKIE,
  getDiscoveryBootstrapFn,
  type DiscoveryLocationPayload,
} from "@/lib/discovery-location.functions";

const STORAGE_KEY = "zm_discovery_location_v1";

export type DiscoveryLocationState = {
  location: CanonicalLocation;
  source: DiscoveryLocationSource;
  edgeLocation: CanonicalLocation | null;
  flags: GeoFeatureFlags;
  ready: boolean;
  gpsPending: boolean;
  gpsError: string | null;
  /** Explicit manual selection (overrides passive detection & cookie staleness). Never mutates seller/listing location. */
  setManualLocation: (loc: CanonicalLocation) => void;
  /** Reset discovery scope to Worldwide (explicit choice). */
  setWorldwide: () => void;
  /** Reset manual/GPS overrides back to the automatically detected/default location. */
  resetToDetected: () => void;
  /** Expand discovery to parent scope (city -> region -> country -> worldwide). */
  expandScope: (target: "region" | "country" | "worldwide") => void;
  /** Opt-in browser GPS request ONLY when explicitly invoked by user click. */
  requestOptInGps: () => Promise<boolean>;
};

const DiscoveryLocationContext = createContext<DiscoveryLocationState>({
  location: WORLDWIDE_LOCATION,
  source: "worldwide",
  edgeLocation: null,
  flags: DEFAULT_GEO_FEATURE_FLAGS,
  ready: false,
  gpsPending: false,
  gpsError: null,
  setManualLocation: () => {},
  setWorldwide: () => {},
  resetToDetected: () => {},
  expandScope: () => {},
  requestOptInGps: async () => false,
});

/**
 * Pure priority resolver implementing Section 9 exact precedence:
 *   1. Explicit manual or URL location
 *   2. Saved account discovery preference
 *   3. Opt-in browser GPS
 *   4. Cloudflare edge location (approximate)
 *   5. Worldwide fallback
 */
export function resolveDiscoveryPriority(inputs: {
  manual?: CanonicalLocation | null;
  account?: CanonicalLocation | null;
  gps?: CanonicalLocation | null;
  edge?: CanonicalLocation | null;
}): { location: CanonicalLocation; source: DiscoveryLocationSource } {
  if (inputs.manual) {
    return {
      location: inputs.manual,
      source: inputs.manual.entity_type === "worldwide" ? "worldwide" : "manual",
    };
  }
  if (inputs.account) {
    return {
      location: inputs.account,
      source: inputs.account.entity_type === "worldwide" ? "worldwide" : "account",
    };
  }
  if (inputs.gps) {
    return { location: inputs.gps, source: "gps" };
  }
  if (inputs.edge) {
    return { location: inputs.edge, source: "edge" };
  }
  return { location: WORLDWIDE_LOCATION, source: "worldwide" };
}

function writeDiscoveryCookie(payload: DiscoveryLocationPayload) {
  if (typeof document === "undefined") return;
  try {
    // Store quantized ~2.2 km cell (0.02°) rather than exact raw GPS coordinates in persistent cookies
    const roundCell = (n: number | null | undefined) =>
      typeof n === "number" && Number.isFinite(n)
        ? Number((Math.round(n / 0.02) * 0.02).toFixed(4))
        : null;
    const safeLocation: CanonicalLocation =
      payload.source === "gps"
        ? {
            ...payload.location,
            latitude: roundCell(payload.location.latitude),
            longitude: roundCell(payload.location.longitude),
            precision: "approximate_city",
          }
        : payload.location;
    const serialized = encodeURIComponent(
      JSON.stringify({
        location: safeLocation,
        source: payload.source,
        updatedAt: payload.updatedAt,
      }),
    );
    document.cookie = `${DISCOVERY_LOCATION_COOKIE}=${serialized}; Path=/; Max-Age=${60 * 60 * 24 * 30}; SameSite=Lax`;
  } catch {
    // Non-fatal
  }
}

function readLocalDiscoveryPayload(): DiscoveryLocationPayload | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<DiscoveryLocationPayload>;
    if (!parsed?.location) return null;
    if (parsed.location.entity_type === "worldwide") {
      return {
        location: WORLDWIDE_LOCATION,
        source: "manual",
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

function persistLocalDiscoveryPayload(payload: DiscoveryLocationPayload) {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(STORAGE_KEY, JSON.stringify(payload));
  } catch {
    // Non-fatal
  }
  writeDiscoveryCookie(payload);
}

export function DiscoveryLocationProvider({ children }: { children: ReactNode }) {
  const { user } = useAuth();
  const [manualOverride, setManualOverride] = useState<CanonicalLocation | null | undefined>(undefined);
  const [accountLoc, setAccountLoc] = useState<CanonicalLocation | null>(null);
  const [gpsLoc, setGpsLoc] = useState<CanonicalLocation | null>(null);
  const [mounted, setMounted] = useState(false);
  const [gpsPending, setGpsPending] = useState(false);
  const [gpsError, setGpsError] = useState<string | null>(null);

  const bootstrapQuery = useQuery({
    queryKey: ["discovery-bootstrap"],
    queryFn: () => getDiscoveryBootstrapFn(),
    staleTime: 5 * 60_000,
    gcTime: 10 * 60_000,
  });

  const flags = bootstrapQuery.data?.flags ?? DEFAULT_GEO_FEATURE_FLAGS;
  const edgeLoc = bootstrapQuery.data?.edgeLocation ?? null;
  const bootResolved = bootstrapQuery.data?.resolved;
  const serverManualLoc =
    bootResolved?.source === "manual"
      ? bootResolved.location
      : bootResolved?.location?.entity_type === "worldwide" && edgeLoc
        ? WORLDWIDE_LOCATION
        : null;
  const manualLoc = manualOverride !== undefined ? manualOverride : serverManualLoc;
  const ready = Boolean(bootstrapQuery.data || bootstrapQuery.isFetched || mounted);

  // Sync client-only localStorage selection once mounted (SSR relies on zm_disc_loc cookie + edge geo)
  useEffect(() => {
    setMounted(true);
    const stored = readLocalDiscoveryPayload();
    if (stored && !serverManualLoc) {
      setManualOverride(stored.location);
    }
    // Silent background neighborhood refresh ONLY when user previously granted browser geolocation permission
    // and has not chosen a manual override, throttled to once per 15 minutes per session to protect Supabase.
    if (
      !stored &&
      typeof navigator !== "undefined" &&
      navigator.geolocation &&
      "permissions" in navigator &&
      typeof navigator.permissions?.query === "function"
    ) {
      const throttleKey = "zm_gps_silent_checked_at";
      const lastChecked = (() => {
        try {
          return Number(window.sessionStorage.getItem(throttleKey) || "0");
        } catch {
          return 0;
        }
      })();
      if (Date.now() - lastChecked >= 15 * 60_000) {
        void navigator.permissions
          .query({ name: "geolocation" as PermissionName })
          .then((perm) => {
            if (perm.state !== "granted") return;
            try {
              window.sessionStorage.setItem(throttleKey, String(Date.now()));
            } catch {
              // Non-fatal
            }
            navigator.geolocation.getCurrentPosition(
              async (pos) => {
                try {
                  const { data: rows } = await (supabase as any).rpc("resolve_edge_location_v1", {
                    p_country_code: null,
                    p_region_name: null,
                    p_city_name: null,
                    p_lat: pos.coords.latitude,
                    p_lng: pos.coords.longitude,
                  });
                  const first = Array.isArray(rows) ? rows[0] : null;
                  const canonical = first
                    ? normalizeCanonicalLocationRow({
                        ...first,
                        latitude: pos.coords.latitude,
                        longitude: pos.coords.longitude,
                        location_precision: "gps_precise",
                      })
                    : null;
                  if (canonical) {
                    setGpsLoc(canonical);
                    writeDiscoveryCookie({
                      location: canonical,
                      source: "gps",
                      updatedAt: Date.now(),
                    });
                  }
                } catch {
                  // Silent non-blocking refresh
                }
              },
              () => {
                // Silent failure; edge IP / cookie location remains active
              },
              { enableHighAccuracy: false, timeout: 6_000, maximumAge: 600_000 },
            );
          })
          .catch(() => {
            // Safari/unsupported Permissions API fallback: rely on explicit opt-in or Cloudflare edge headers
          });
      }
    }
  }, []);

  // 2. Load saved account discovery preference when signed in (read-only; never modifies seller/listing locations)
  useEffect(() => {
    if (!user?.id) {
      setAccountLoc(null);
      return;
    }
    let active = true;
    (supabase as any)
      .from("user_location_preferences")
      .select("country_code,region_id,city_id,locality_id,location_label")
      .eq("user_id", user.id)
      .maybeSingle()
      .then(async ({ data }: { data: any }) => {
        if (!active || !data) return;
        const query = data.location_label || null;
        if (!query && !data.country_code) return;
        const { data: rows } = await (supabase as any).rpc("resolve_canonical_location_v1", {
          p_country_slug: null,
          p_location_slug: null,
          p_query: query,
          p_country_code: data.country_code || null,
          p_entity_type: null,
        });
        const first = Array.isArray(rows) ? rows[0] : null;
        if (active && first) {
          setAccountLoc(normalizeCanonicalLocationRow(first));
        }
      })
      .catch(() => {});

    return () => {
      active = false;
    };
  }, [user?.id]);

  const persistAccountPreference = useCallback(
    async (loc: CanonicalLocation) => {
      if (!user?.id) return;
      try {
        await (supabase as any).from("user_location_preferences").upsert(
          {
            user_id: user.id,
            country_code: loc.country_code,
            region_id: loc.region_id,
            city_id: loc.city_id,
            locality_id: loc.locality_id,
            location_label: loc.display_label,
            updated_at: new Date().toISOString(),
          },
          { onConflict: "user_id" },
        );
      } catch {
        // Non-fatal; manual cookie/localStorage remains active
      }
    },
    [user?.id],
  );

  const setManualLocation = useCallback(
    (loc: CanonicalLocation) => {
      setGpsError(null);
      setManualOverride(loc);
      const payload: DiscoveryLocationPayload = {
        location: loc,
        source: loc.entity_type === "worldwide" ? "worldwide" : "manual",
        updatedAt: Date.now(),
      };
      persistLocalDiscoveryPayload(payload);
      void persistAccountPreference(loc);
    },
    [persistAccountPreference],
  );

  const setWorldwide = useCallback(() => {
    setManualLocation(WORLDWIDE_LOCATION);
  }, [setManualLocation]);

  const resetToDetected = useCallback(() => {
    setGpsError(null);
    setManualOverride(null);
    setGpsLoc(null);
    if (typeof window !== "undefined") {
      try {
        window.localStorage.removeItem(STORAGE_KEY);
      } catch {
        // Non-fatal
      }
    }
    if (typeof document !== "undefined") {
      try {
        document.cookie = `${DISCOVERY_LOCATION_COOKIE}=; Path=/; Max-Age=0; SameSite=Lax`;
      } catch {
        // Non-fatal
      }
    }
  }, []);

  const resolved = useMemo(
    () =>
      resolveDiscoveryPriority({
        manual: manualLoc,
        account: accountLoc,
        gps: gpsLoc,
        edge: edgeLoc,
      }),
    [manualLoc, accountLoc, gpsLoc, edgeLoc],
  );

  const expandScope = useCallback(
    (target: "region" | "country" | "worldwide") => {
      const cur = resolved.location;
      if (target === "worldwide") {
        setWorldwide();
        return;
      }
      if (target === "country" && cur.country_code && cur.country_name) {
        setManualLocation({
          ...WORLDWIDE_LOCATION,
          entity_type: "country",
          entity_id: cur.country_code,
          country_code: cur.country_code,
          country_name: cur.country_name,
          country_slug: cur.country_slug,
          display_label: cur.country_name,
          precision: "approximate_country",
        });
        return;
      }
      if (target === "region" && cur.region_id && cur.region_name && cur.country_code) {
        setManualLocation({
          ...WORLDWIDE_LOCATION,
          entity_type: "region",
          entity_id: cur.region_id,
          country_code: cur.country_code,
          country_name: cur.country_name,
          country_slug: cur.country_slug,
          region_id: cur.region_id,
          region_name: cur.region_name,
          region_slug: cur.region_slug,
          display_label: cur.country_name ? `${cur.region_name}, ${cur.country_name}` : cur.region_name,
          precision: "approximate_region",
        });
      }
    },
    [resolved.location, setManualLocation, setWorldwide],
  );

  const requestOptInGps = useCallback(async (): Promise<boolean> => {
    if (typeof navigator === "undefined" || !navigator.geolocation) {
      setGpsError("GPS is not supported in this browser.");
      return false;
    }
    setGpsPending(true);
    setGpsError(null);

    try {
      const coords = await new Promise<GeolocationCoordinates>((resolve, reject) => {
        navigator.geolocation.getCurrentPosition(
          (pos) => resolve(pos.coords),
          (err) => reject(err),
          { enableHighAccuracy: false, timeout: 10_000, maximumAge: 300_000 },
        );
      });

      const { data: rows } = await (supabase as any).rpc("resolve_edge_location_v1", {
        p_country_code: null,
        p_region_name: null,
        p_city_name: null,
        p_lat: coords.latitude,
        p_lng: coords.longitude,
      });
      const first = Array.isArray(rows) ? rows[0] : null;
      const canonical = first
        ? normalizeCanonicalLocationRow({
            ...first,
            latitude: coords.latitude,
            longitude: coords.longitude,
            location_precision: "gps_precise",
          })
        : null;

      if (canonical) {
        setGpsLoc(canonical);
        writeDiscoveryCookie({
          location: canonical,
          source: "gps",
          updatedAt: Date.now(),
        });
        // Clear stale manual selection so explicit GPS click takes effect immediately
        setManualOverride(null);
        if (typeof window !== "undefined") {
          try {
            window.localStorage.removeItem(STORAGE_KEY);
          } catch {
            // Non-fatal
          }
        }
        setGpsPending(false);
        return true;
      }

      setGpsError("Could not match your GPS coordinates to a known city.");
      setGpsPending(false);
      return false;
    } catch {
      setGpsError("Location permission was denied or unavailable.");
      setGpsPending(false);
      return false;
    }
  }, []);

  const value = useMemo<DiscoveryLocationState>(
    () => ({
      location: resolved.location,
      source: resolved.source,
      edgeLocation: edgeLoc,
      flags,
      ready,
      gpsPending,
      gpsError,
      setManualLocation,
      setWorldwide,
      resetToDetected,
      expandScope,
      requestOptInGps,
    }),
    [resolved, edgeLoc, flags, ready, gpsPending, gpsError, setManualLocation, setWorldwide, resetToDetected, expandScope, requestOptInGps],
  );

  return (
    <DiscoveryLocationContext.Provider value={value}>
      {children}
    </DiscoveryLocationContext.Provider>
  );
}

export function useDiscoveryLocation(): DiscoveryLocationState {
  return useContext(DiscoveryLocationContext);
}
