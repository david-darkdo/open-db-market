import { describe, expect, it } from "vitest";
import {
  DEFAULT_GEO_FEATURE_FLAGS,
  GEO_FEATURE_FLAG_KEYS,
  parseGeoFeatureFlags,
  parseGeoSeoEligibilityConfig,
} from "@/lib/feature-flags";
import { formatMoney, priceLabel } from "@/lib/format";
import {
  formatCanonicalPlaceLabel,
  geoSlugify,
  normalizeCanonicalLocationRow,
} from "@/lib/geo-contract";

describe("Stage 1 — Global Geographic Foundation, Feature Flags & Currency Engine", () => {
  describe("Independent feature flags and emergency kill-switch", () => {
    it("defaults all 7 global-discovery flags to false", () => {
      expect(GEO_FEATURE_FLAG_KEYS).toHaveLength(7);
      const flags = parseGeoFeatureFlags(null, {});
      expect(flags).toEqual(DEFAULT_GEO_FEATURE_FLAGS);
      for (const k of GEO_FEATURE_FLAG_KEYS) {
        expect(flags[k]).toBe(false);
      }
    });

    it("enables individual flags independently without affecting others", () => {
      const flags = parseGeoFeatureFlags({
        ff_geo_product_seo_titles: { enabled: true },
        ff_geo_location_seo_pages: { enabled: false },
        ff_geo_local_first_feed: { enabled: true },
      });
      expect(flags.ff_geo_product_seo_titles).toBe(true);
      expect(flags.ff_geo_location_seo_pages).toBe(false);
      expect(flags.ff_geo_location_sitemaps).toBe(false);
      expect(flags.ff_geo_local_first_feed).toBe(true);
      expect(flags.ff_geo_location_search_v3).toBe(false);
      expect(flags.ff_geo_map_v2).toBe(false);
      expect(flags.ff_geo_seller_precision_pins).toBe(false);
    });

    it("enforces emergency env kill-switch and per-flag overrides", () => {
      const dbAllOn = Object.fromEntries(GEO_FEATURE_FLAG_KEYS.map((k) => [k, { enabled: true }]));
      const killed = parseGeoFeatureFlags(dbAllOn, { FF_GEO_KILL_SWITCH: "true" });
      for (const k of GEO_FEATURE_FLAG_KEYS) {
        expect(killed[k]).toBe(false);
      }

      const singleDisabled = parseGeoFeatureFlags(dbAllOn, { FF_GEO_LOCATION_SEO_PAGES: "false" });
      expect(singleDisabled.ff_geo_location_seo_pages).toBe(false);
      expect(singleDisabled.ff_geo_local_first_feed).toBe(true);
    });

    it("parses central SEO eligibility config safely with sane defaults", () => {
      expect(parseGeoSeoEligibilityConfig(null)).toEqual({
        min_listings: 3,
        min_distinct_sellers: 1,
        include_country_category: true,
        include_location_category: true,
        include_location_subcategory: true,
      });

      expect(
        parseGeoSeoEligibilityConfig({
          geo_seo_eligibility_config: {
            min_listings: 5,
            min_distinct_sellers: 2,
            include_location_subcategory: false,
          },
        }),
      ).toEqual({
        min_listings: 5,
        min_distinct_sellers: 2,
        include_country_category: true,
        include_location_category: true,
        include_location_subcategory: false,
      });
    });
  });

  describe("International ISO-4217 currency formatting", () => {
    it("formats NGN, GBP, USD, CNY, EUR and African currencies cleanly", () => {
      expect(formatMoney(85000, "NGN")).toBe("₦85,000");
      expect(formatMoney(1250, "GBP")).toBe("£1,250");
      expect(formatMoney(1200, "USD")).toBe("$1,200");
      expect(formatMoney(4500, "CNY")).toBe("¥4,500");
      expect(formatMoney(99.5, "EUR")).toBe("€99.50");
      expect(formatMoney(350, "GHS")).toBe("₵350");
      expect(formatMoney(15000, "KES")).toBe("KSh15,000");
      expect(formatMoney(2500, "ZAR")).toBe("ZAR 2,500");
    });

    it("respects zero-decimal and three-decimal ISO-4217 currencies", () => {
      expect(formatMoney(12500, "JPY")).toBe("¥12,500");
      expect(formatMoney(50000, "XOF")).toBe("CFA 50,000");
      expect(formatMoney(12.5, "KWD")).toBe("KD 12.50");
      expect(formatMoney(12.345, "KWD")).toBe("KD 12.345");
    });

    it("handles missing, invalid, negative prices and unknown currency codes without crashing", () => {
      expect(formatMoney(null, "NGN")).toBe("Price on request");
      expect(formatMoney(undefined, "GBP")).toBe("Price on request");
      expect(formatMoney("", "USD")).toBe("Price on request");
      expect(formatMoney(-10, "USD")).toBe("Price on request");
      expect(formatMoney(Number.NaN, "USD")).toBe("Price on request");
      expect(formatMoney(100, "XYZ")).toContain("100");
      expect(formatMoney(100, "NOT_A_CODE")).toBe("NOT_A_CODE 100");
      expect(priceLabel({ amount: 500, currency_code: "GBP", is_starting_price: true, price_unit: "unit" })).toBe(
        "From £500 / unit",
      );
    });
  });

  describe("Canonical location contract and slugify parity", () => {
    it("normalizes diacritics and punctuation deterministically", () => {
      expect(geoSlugify("Dei-Dei")).toBe("dei-dei");
      expect(geoSlugify("Île-de-France")).toBe("ile-de-france");
      expect(geoSlugify("Federal Capital Territory (FCT)")).toBe("federal-capital-territory-fct");
      expect(geoSlugify("United Kingdom")).toBe("united-kingdom");
    });

    it("formats honest canonical place labels without assuming Nigeria", () => {
      expect(
        formatCanonicalPlaceLabel({ city: "Dei-Dei", metro: "Abuja", country: "Nigeria" }),
      ).toBe("Dei-Dei, Abuja");
      expect(
        formatCanonicalPlaceLabel({ city: "London", region: "England", country: "United Kingdom" }),
      ).toBe("London, England, United Kingdom");
      expect(formatCanonicalPlaceLabel({})).toBe("");
    });

    it("normalizes SQL RPC rows into CanonicalLocation", () => {
      const loc = normalizeCanonicalLocationRow({
        entity_type: "city",
        entity_id: "d31d3100-c576-4a58-a22d-c45bd9e7fe36",
        country_code: "ng",
        country_name: "Nigeria",
        country_slug: "nigeria",
        region_id: "bafdf3c4-c576-4a58-a22d-c45bd9e7fe36",
        region_name: "Federal Capital Territory (FCT)",
        region_slug: "federal-capital-territory",
        city_id: "d31d3100-c576-4a58-a22d-c45bd9e7fe36",
        city_name: "Dei-Dei",
        city_slug: "dei-dei",
        metro_city_id: "b3b79611-9b8d-44d6-a037-b76bc97acee5",
        metro_city_name: "Abuja",
        metro_city_slug: "abuja",
        display_label: "Dei-Dei, Abuja",
        latitude: "9.1136",
        longitude: "7.2589",
        precision: "approximate_city",
        aliases: ["Deidei"],
      });
      expect(loc).not.toBeNull();
      expect(loc?.country_code).toBe("NG");
      expect(loc?.metro_city_slug).toBe("abuja");
      expect(loc?.latitude).toBeCloseTo(9.1136, 4);
    });
  });
});
