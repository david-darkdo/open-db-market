import { describe, expect, it } from "vitest";
import { resolveDiscoveryPriority } from "@/lib/discovery-location";
import {
  DISCOVERY_LOCATION_COOKIE,
  extractCloudflareEdgeGeo,
  parseDiscoveryCookieHeader,
} from "@/lib/discovery-location.functions";
import { WORLDWIDE_LOCATION, type CanonicalLocation } from "@/lib/geo-contract";

const ABUJA: CanonicalLocation = {
  ...WORLDWIDE_LOCATION,
  entity_type: "city",
  entity_id: "b3b79611-9b8d-44d6-a037-b76bc97acee5",
  country_code: "NG",
  country_name: "Nigeria",
  country_slug: "nigeria",
  region_name: "Federal Capital Territory (FCT)",
  city_id: "b3b79611-9b8d-44d6-a037-b76bc97acee5",
  city_name: "Abuja",
  city_slug: "abuja",
  display_label: "Abuja, Nigeria",
  latitude: 9.05785,
  longitude: 7.49508,
  precision: "approximate_city",
};

const LONDON: CanonicalLocation = {
  ...WORLDWIDE_LOCATION,
  entity_type: "city",
  entity_id: "a96bbdcf-1098-41b9-a19d-6cb653526bb6",
  country_code: "GB",
  country_name: "United Kingdom",
  country_slug: "united-kingdom",
  region_name: "England",
  city_id: "a96bbdcf-1098-41b9-a19d-6cb653526bb6",
  city_name: "London",
  city_slug: "london",
  display_label: "London, United Kingdom",
  latitude: 51.5074,
  longitude: -0.1278,
  precision: "approximate_ip",
};

const LAGOS: CanonicalLocation = {
  ...WORLDWIDE_LOCATION,
  entity_type: "city",
  entity_id: "246026a7-17cb-49e3-a1cb-44fea265f489",
  country_code: "NG",
  country_name: "Nigeria",
  country_slug: "nigeria",
  region_name: "Lagos",
  city_id: "246026a7-17cb-49e3-a1cb-44fea265f489",
  city_name: "Lagos",
  city_slug: "lagos",
  display_label: "Lagos, Nigeria",
  latitude: 6.45407,
  longitude: 3.39467,
  precision: "approximate_city",
};

describe("Stage 5 — Local-First Discovery Priority & Edge Extraction", () => {
  it("enforces exact 5-level priority: Manual > Account > Opt-in GPS > Edge > Worldwide", () => {
    // 1. Manual overrides account, GPS, and edge
    expect(
      resolveDiscoveryPriority({ manual: LAGOS, account: ABUJA, gps: LONDON, edge: LONDON }),
    ).toEqual({ location: LAGOS, source: "manual" });

    // 2. Account overrides GPS and edge when no manual override
    expect(resolveDiscoveryPriority({ account: ABUJA, gps: LONDON, edge: LONDON })).toEqual({
      location: ABUJA,
      source: "account",
    });

    // 3. Opt-in GPS overrides edge
    expect(resolveDiscoveryPriority({ gps: { ...ABUJA, precision: "gps_precise" }, edge: LONDON })).toEqual({
      location: { ...ABUJA, precision: "gps_precise" },
      source: "gps",
    });

    // 4. Edge location used passively when no manual/account/GPS
    expect(resolveDiscoveryPriority({ edge: LONDON })).toEqual({
      location: LONDON,
      source: "edge",
    });

    // 5. Worldwide fallback when all absent
    expect(resolveDiscoveryPriority({})).toEqual({
      location: WORLDWIDE_LOCATION,
      source: "worldwide",
    });

    // Explicit manual Worldwide overrides passive edge detection
    expect(resolveDiscoveryPriority({ manual: WORLDWIDE_LOCATION, edge: LONDON })).toEqual({
      location: WORLDWIDE_LOCATION,
      source: "worldwide",
    });
  });

  it("extracts Cloudflare request.cf and header geo safely while ignoring XX/T1", () => {
    const req = new Request("https://zitromarket.com/", {
      headers: {
        "cf-ipcountry": "GB",
        "cf-ipcity": "London",
        "cf-iplatitude": "51.5074",
        "cf-iplongitude": "-0.1278",
      },
    });
    expect(extractCloudflareEdgeGeo(req)).toEqual({
      countryCode: "GB",
      regionName: null,
      cityName: "London",
      latitude: 51.5074,
      longitude: -0.1278,
    });

    const torReq = new Request("https://zitromarket.com/", { headers: { "cf-ipcountry": "T1" } });
    expect(extractCloudflareEdgeGeo(torReq)).toBeNull();
  });

  it("parses functional discovery cookie cleanly and rejects malformed payloads", () => {
    const encoded = encodeURIComponent(
      JSON.stringify({ location: ABUJA, source: "manual", updatedAt: 1700000000000 }),
    );
    const parsed = parseDiscoveryCookieHeader(`other=1; ${DISCOVERY_LOCATION_COOKIE}=${encoded}`);
    expect(parsed?.location.city_name).toBe("Abuja");
    expect(parsed?.source).toBe("manual");

    expect(parseDiscoveryCookieHeader(`${DISCOVERY_LOCATION_COOKIE}=not-valid-json`)).toBeNull();
    expect(parseDiscoveryCookieHeader(null)).toBeNull();
  });
});
