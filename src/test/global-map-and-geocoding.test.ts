import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { resolveDynamicMapView, WORLDWIDE_MAP_VIEW } from "@/lib/map-provider";
import { checkGeocodeRateLimit, normalizeGeocodeQuery } from "@/lib/geocoding.functions";

describe("Stage 6 — Intelligent Global Map & Progressive Geocoding", () => {
  it("resolves dynamic initial map center and zoom across locality, city, region, country, and worldwide fallback", () => {
    expect(resolveDynamicMapView(null)).toEqual(WORLDWIDE_MAP_VIEW);
    expect(resolveDynamicMapView({ entity_type: "worldwide", latitude: null, longitude: null })).toEqual(
      WORLDWIDE_MAP_VIEW,
    );
    expect(resolveDynamicMapView({ entity_type: "city", latitude: 51.5074, longitude: -0.1278 })).toEqual({
      center: [-0.1278, 51.5074],
      zoom: 11,
    });
    expect(resolveDynamicMapView({ entity_type: "locality", latitude: 9.1136, longitude: 7.2589 })).toEqual({
      center: [7.2589, 9.1136],
      zoom: 13,
    });
    expect(resolveDynamicMapView({ entity_type: "region", latitude: 9.05, longitude: 7.49 })).toEqual({
      center: [7.49, 9.05],
      zoom: 7,
    });
    expect(resolveDynamicMapView({ entity_type: "country", latitude: 54.0, longitude: -2.0 })).toEqual({
      center: [-2.0, 54.0],
      zoom: 5,
    });
  });

  it("removes hardcoded Nigeria/Naira assumptions from MarketplaceMap and includes GeoJSON clustering + detail links", () => {
    const src = readFileSync("src/components/map/MarketplaceMap.tsx", "utf8");
    expect(src).not.toContain("formatNaira");
    expect(src).not.toContain('|| "Nigeria"');
    expect(src).not.toContain("(Defaulted to Abuja)");
    expect(src).toContain("formatMoney");
    expect(src).toContain("cluster: true");
    expect(src).toContain("getClusterLeaves");
    expect(src).toContain("View details");
    expect(src).toContain("approx. city");
    expect(src).toContain("exact pin");
  });

  it("enforces server geocoding rate limiting and deterministic query normalization", () => {
    expect(normalizeGeocodeQuery("  14 Oxford   Street ", "gb")).toBe("GB:14 oxford street");

    const userKey = `rate-test-${Date.now()}`;
    const base = 1_700_000_000_000;
    for (let i = 0; i < 6; i++) {
      expect(checkGeocodeRateLimit(userKey, base + i * 1000)).toBe(true);
    }
    // 7th request within 60s window must be rejected
    expect(checkGeocodeRateLimit(userKey, base + 10_000)).toBe(false);
    // After 60s window elapses, allowed again
    expect(checkGeocodeRateLimit(userKey, base + 65_000)).toBe(true);
  });
});
