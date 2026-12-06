import { describe, expect, it } from "vitest";
import { formatProductSeo } from "@/lib/product-seo";
import { buildSeoHead } from "@/lib/seo";

describe("Stage 2 — Automatic Product SEO Formatter (All 12 Acceptance Cases)", () => {
  it("1. formats Nigerian listing with NGN", () => {
    const res = formatProductSeo({
      title: "Security Door",
      amount: 85000,
      currencyCode: "NGN",
      city: "Abuja",
      countryName: "Nigeria",
      categoryName: "Doors",
      subcategoryName: "Security Doors",
    });
    expect(res.title).toBe("Security Door Price in Abuja – ₦85,000 | Zitro Market");
    expect(res.ogTitle).toBe(res.title);
    expect(res.twitterTitle).toBe(res.title);
    expect(res.description).toContain("Security Door");
    expect(res.description).toContain("₦85,000");
    expect(res.description).toContain("Abuja");
  });

  it("2. formats UK listing with GBP", () => {
    const res = formatProductSeo({
      title: "Oak Pivot Door",
      amount: 1250,
      currencyCode: "GBP",
      city: "London",
      countryName: "United Kingdom",
    });
    expect(res.title).toBe("Oak Pivot Door Price in London – £1,250 | Zitro Market");
  });

  it("3. formats US listing with USD", () => {
    const res = formatProductSeo({
      title: "Smart Deadbolt Lock",
      amount: 1200,
      currencyCode: "USD",
      city: "Houston",
      countryName: "United States",
    });
    expect(res.title).toBe("Smart Deadbolt Lock Price in Houston – $1,200 | Zitro Market");
  });

  it("4. formats Chinese listing with CNY", () => {
    const res = formatProductSeo({
      title: "Porcelain Floor Tile",
      amount: 4500,
      currencyCode: "CNY",
      city: "Foshan",
      countryName: "China",
    });
    expect(res.title).toBe("Porcelain Floor Tile Price in Foshan – ¥4,500 | Zitro Market");
  });

  it("5. handles missing price gracefully without saying Price on request in title", () => {
    const res = formatProductSeo({
      title: "Custom Marble Vanity",
      amount: null,
      currencyCode: "NGN",
      city: "Abuja",
      countryName: "Nigeria",
    });
    expect(res.title).toBe("Custom Marble Vanity in Abuja | Zitro Market");
    expect(res.title).not.toContain("Price on request");
    expect(res.formattedPrice).toBeNull();
  });

  it("6. handles missing location gracefully", () => {
    const res = formatProductSeo({
      title: "Stainless Kitchen Sink",
      amount: 45000,
      currencyCode: "NGN",
    });
    expect(res.title).toBe("Stainless Kitchen Sink Price – ₦45,000 | Zitro Market");
  });

  it("7. handles long product names cleanly without cutting price or brand", () => {
    const longName =
      "Heavy Duty Turkish Cast Aluminum Double Leaf Bulletproof Luxury Entry Security Door With Smart Biometric Handle";
    const res = formatProductSeo({
      title: longName,
      amount: 950000,
      currencyCode: "NGN",
      city: "Abuja",
      countryName: "Nigeria",
    });
    expect(res.title).toContain("₦950,000");
    expect(res.title).toContain("Abuja");
    expect(res.title).toContain("| Zitro Market");
    expect(res.title.length).toBeLessThanOrEqual(112);
    // Verify buildSeoHead with rawTitle preserves full price & brand
    const head = buildSeoHead({
      title: res.title,
      rawTitle: true,
      description: res.description,
      path: "/p/heavy-duty-door",
      type: "product",
    });
    const titleMeta = head.meta.find((m) => "title" in m);
    expect(titleMeta?.title).toBe(res.title);
  });

  it("8. avoids duplicating existing location phrase in product name", () => {
    const res = formatProductSeo({
      title: "Turkish Security Door in Abuja",
      amount: 120000,
      currencyCode: "NGN",
      city: "Abuja",
      countryName: "Nigeria",
    });
    expect(res.title).not.toMatch(/Abuja.*Abuja/i);
    expect(res.title).toBe("Turkish Security Door in Abuja Price – ₦120,000 | Zitro Market");
  });

  it("9. avoids duplicating existing price phrase or numeric price in product name", () => {
    const withPriceWord = formatProductSeo({
      title: "Security Door Price",
      amount: 85000,
      currencyCode: "NGN",
      city: "Abuja",
    });
    expect(withPriceWord.title).not.toMatch(/Price.*Price/i);
    expect(withPriceWord.title).toBe("Security Door Price in Abuja – ₦85,000 | Zitro Market");

    const withCurrencyValue = formatProductSeo({
      title: "Security Door ₦85,000",
      amount: 85000,
      currencyCode: "NGN",
      city: "Abuja",
    });
    expect(withCurrencyValue.title).toBe("Security Door ₦85,000 in Abuja | Zitro Market");
  });

  it("10. formats starting prices clearly", () => {
    const res = formatProductSeo({
      title: "Italian Floor Tiles",
      amount: 18500,
      currencyCode: "NGN",
      priceUnit: "carton",
      isStartingPrice: true,
      city: "Abuja",
    });
    expect(res.title).toBe("Italian Floor Tiles Price in Abuja – From ₦18,500 | Zitro Market");
    expect(res.description).toContain("From ₦18,500 / carton");
  });

  it("11. handles invalid or unsupported currency safely without throwing", () => {
    const res = formatProductSeo({
      title: "Solar Inverter",
      amount: 400,
      currencyCode: "ZZZ",
      city: "Lagos",
    });
    expect(res.title).toContain("400");
    expect(res.title).toContain("Lagos");
    expect(res.title).toContain("| Zitro Market");
  });

  it("12. handles district + verified metro relationship without mutating district identity", () => {
    const res = formatProductSeo({
      title: "Armored Entry Door",
      amount: 320000,
      currencyCode: "NGN",
      city: "Dei-Dei",
      metroCity: "Abuja",
      region: "Federal Capital Territory (FCT)",
      countryName: "Nigeria",
      sellerName: "DE ENREACH CONCEPT",
    });
    // SEO title targets canonical Abuja search intent
    expect(res.title).toBe("Armored Entry Door Price in Abuja – ₦320,000 | Zitro Market");
    // Description and location label preserve actual Dei-Dei, Abuja location
    expect(res.primaryLocationLabel).toBe("Dei-Dei, Abuja");
    expect(res.description).toContain("Dei-Dei, Abuja");
    expect(res.description).toContain("DE ENREACH CONCEPT");
  });

  it("never fabricates discounts, stock claims, or unverified specs in descriptions", () => {
    const res = formatProductSeo({
      title: "Ceramic Basin",
      amount: 35000,
      currencyCode: "NGN",
      city: "Kubwa",
      metroCity: "Abuja",
    });
    expect(res.description.toLowerCase()).not.toContain("discount");
    expect(res.description.toLowerCase()).not.toContain("in stock");
    expect(res.description.toLowerCase()).not.toContain("cheapest");
  });
});
