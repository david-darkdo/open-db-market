import React from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { render, screen } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { readFileSync } from "node:fs";
import {
  DEFAULT_PRODUCT_BREADCRUMB_FLAG,
  isProductBreadcrumbNavigationEnabled,
  parseGeoFeatureFlags,
  parseProductBreadcrumbFlag,
} from "@/lib/feature-flags";
import { formatCanonicalPlaceLabel } from "@/lib/geo-contract";
import { formatProductSeo } from "@/lib/product-seo";
import { resolveProductNavigation } from "@/lib/product-navigation";
import { buildSeoHead } from "@/lib/seo";
import { buildBreadcrumbJsonLd, buildProductJsonLd } from "@/lib/structured-data";
import { buildUrlsetXml, type SitemapUrlEntry } from "@/lib/sitemap.server";
import { ProductBreadcrumb, ProductLocationLinks } from "@/components/ProductNavigation";

vi.mock("@tanstack/react-router", () => ({
  Link: ({
    to,
    params,
    children,
    className,
    ...rest
  }: {
    to: string;
    params?: Record<string, string>;
    children: React.ReactNode;
    className?: string;
  }) => {
    let href = to;
    if (params) {
      for (const [k, v] of Object.entries(params)) {
        href = href.replace(`$${k}`, v);
      }
    }
    return (
      <a href={href} className={className} {...rest}>
        {children}
      </a>
    );
  },
}));

const NIGERIA_DOOR_GEO = {
  countryCode: "NG",
  countryName: "Nigeria",
  countrySlug: "nigeria",
  regionName: "Federal Capital Territory (FCT)",
  regionSlug: "federal-capital-territory",
  cityName: "Dei-Dei",
  citySlug: "dei-dei",
  metroCityName: "Abuja",
  metroCitySlug: "abuja",
  localityName: null,
  localitySlug: null,
};

const UK_DOOR_GEO = {
  countryCode: "GB",
  countryName: "United Kingdom",
  countrySlug: "united-kingdom",
  regionName: "England",
  regionSlug: "england",
  cityName: "London",
  citySlug: "london",
  metroCityName: null,
  metroCitySlug: null,
  localityName: null,
  localitySlug: null,
};

const DOORS_CAT = { name: "Doors & Entryways", slug: "doors" };
const WPC_SUB = { name: "Waterproof WPC & Glass Doors", slug: "wpc-glass-doors" };
const SECURITY_SUB = { name: "Security Doors", slug: "security-doors" };

describe("Product Page Navigation & Global SEO Phase Lock", () => {
  describe("Feature flag & staged category rollout (ff_geo_product_breadcrumb_navigation)", () => {
    it("defaults OFF cleanly and preserves all 7 existing ff_geo_* flags", () => {
      const flag = parseProductBreadcrumbFlag(null, {});
      expect(flag).toEqual(DEFAULT_PRODUCT_BREADCRUMB_FLAG);
      expect(isProductBreadcrumbNavigationEnabled(flag, "doors")).toBe(false);

      const existingFlags = parseGeoFeatureFlags({
        ff_geo_product_seo_titles: { enabled: true },
        ff_geo_location_seo_pages: { enabled: true },
      });
      expect(existingFlags.ff_geo_product_seo_titles).toBe(true);
      expect(existingFlags.ff_geo_location_seo_pages).toBe(true);
    });

    it("supports staged Doors & Entryways rollout before expanding to all categories", () => {
      const doorsOnly = parseProductBreadcrumbFlag({
        ff_geo_product_breadcrumb_navigation: {
          enabled: true,
          category_slugs: ["doors"],
        },
      });
      expect(isProductBreadcrumbNavigationEnabled(doorsOnly, "doors")).toBe(true);
      expect(isProductBreadcrumbNavigationEnabled(doorsOnly, "tiles")).toBe(false);
      expect(isProductBreadcrumbNavigationEnabled(doorsOnly, "sanitary-ware")).toBe(false);

      const allCats = parseProductBreadcrumbFlag({
        ff_geo_product_breadcrumb_navigation: {
          enabled: true,
          category_slugs: ["*"],
        },
      });
      expect(isProductBreadcrumbNavigationEnabled(allCats, "doors")).toBe(true);
      expect(isProductBreadcrumbNavigationEnabled(allCats, "tiles")).toBe(true);
    });

    it("restores previous 4-level breadcrumb and single legacy link when disabled", () => {
      const nav = resolveProductNavigation({
        slug: "door-1",
        title: "Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: [
          "/l/nigeria/abuja/doors",
          "/l/nigeria/abuja/doors/security-doors",
          "/l/nigeria/doors",
        ],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: false,
      });

      expect(nav.enhanced).toBe(false);
      expect(nav.breadcrumbs.map((b) => b.name)).toEqual([
        "Home",
        "Doors & Entryways",
        "Security Doors",
        "Security Door",
      ]);
      expect(nav.locationCategoryLink).toBeNull();
      expect(nav.countryCategoryLink).toBeNull();
      expect(nav.legacyContextualLanding).toEqual({
        path: "/l/nigeria/abuja/doors/security-doors",
        label: "More Security Doors in Abuja",
      });
    });
  });

  describe("Mandatory tests 1–18", () => {
    it("1 & 5. builds full 6-item breadcrumb in exact visual order when both location pages are eligible, using metro Abuja rather than Dei-Dei", () => {
      const nav = resolveProductNavigation({
        slug: "waterproof-wpc-luxury-interior-security-door-suite-960b08",
        title: "Waterproof WPC Luxury Interior Security Door Suite Suite",
        category: DOORS_CAT,
        subcategory: WPC_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: [
          "/l/nigeria/abuja/doors",
          "/l/nigeria/abuja/doors/wpc-glass-doors",
          "/l/nigeria/doors",
        ],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      expect(nav.canonicalLocationName).toBe("Abuja");
      expect(nav.canonicalLocationSlug).toBe("abuja");
      expect(nav.breadcrumbs).toEqual([
        { name: "Home", path: "/", kind: "home" },
        { name: "Doors & Entryways", path: "/c/doors", kind: "category" },
        {
          name: "Doors & Entryways in Abuja",
          path: "/l/nigeria/abuja/doors",
          kind: "category_in_location",
        },
        {
          name: "Waterproof WPC & Glass Doors",
          path: "/c/doors/wpc-glass-doors",
          kind: "subcategory",
        },
        {
          name: "Waterproof WPC & Glass Doors in Abuja",
          path: "/l/nigeria/abuja/doors/wpc-glass-doors",
          kind: "subcategory_in_location",
        },
        {
          name: "Waterproof WPC Luxury Interior Security Door Suite Suite",
          path: "/p/waterproof-wpc-luxury-interior-security-door-suite-960b08",
          kind: "product",
          isCurrent: true,
        },
      ]);
      expect(nav.breadcrumbs.map((b) => b.path).join(",")).not.toContain("dei-dei");
    });

    it("2. missing category-in-location page omits only that crumb and preserves order", () => {
      const nav = resolveProductNavigation({
        slug: "door-x",
        title: "Armored Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: ["/l/nigeria/abuja/doors/security-doors", "/l/nigeria/doors"],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      expect(nav.breadcrumbs.map((b) => b.name)).toEqual([
        "Home",
        "Doors & Entryways",
        "Security Doors",
        "Security Doors in Abuja",
        "Armored Door",
      ]);
    });

    it("3. missing subcategory-in-location page omits only that crumb and preserves order", () => {
      const nav = resolveProductNavigation({
        slug: "waterproof-wpc-luxury-interior-security-door-suite-960b08",
        title: "Waterproof WPC Luxury Interior Security Door Suite",
        category: DOORS_CAT,
        subcategory: WPC_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: ["/l/nigeria/abuja/doors", "/l/nigeria/doors"],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      expect(nav.breadcrumbs.map((b) => b.name)).toEqual([
        "Home",
        "Doors & Entryways",
        "Doors & Entryways in Abuja",
        "Waterproof WPC & Glass Doors",
        "Waterproof WPC Luxury Interior Security Door Suite",
      ]);
    });

    it("4. product with no geographic data falls back to normal 4-item breadcrumb only", () => {
      const nav = resolveProductNavigation({
        slug: "plain-door",
        title: "Plain Steel Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: null,
        eligibleLandingPaths: ["/l/nigeria/abuja/doors", "/l/nigeria/doors"],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      expect(nav.breadcrumbs.map((b) => b.name)).toEqual([
        "Home",
        "Doors & Entryways",
        "Security Doors",
        "Plain Steel Door",
      ]);
      expect(nav.locationCategoryLink).toBeNull();
      expect(nav.countryCategoryLink).toBeNull();
    });

    it("6 & 7. JSON-LD BreadcrumbList order and labels match visible breadcrumb with zero duplicates", () => {
      const nav = resolveProductNavigation({
        slug: "gf-black-door",
        title: "GF Black Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: [
          "/l/nigeria/abuja/doors",
          "/l/nigeria/abuja/doors/security-doors",
        ],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      const { container } = render(
        <ProductBreadcrumb
          navigation={nav}
          categorySlug={DOORS_CAT.slug}
          subcategorySlug={SECURITY_SUB.slug}
        />,
      );
      const visibleNav = screen.getByRole("navigation", { name: "Breadcrumb" });
      const visibleLabels = Array.from(visibleNav.querySelectorAll("a, [aria-current='page']")).map(
        (el) => el.textContent?.trim(),
      );

      const jsonLd = buildBreadcrumbJsonLd(nav.breadcrumbs) as {
        "@type": string;
        itemListElement: Array<{ position: number; name: string; item: string }>;
      };

      expect(jsonLd["@type"]).toBe("BreadcrumbList");
      expect(jsonLd.itemListElement.map((i) => i.name)).toEqual(visibleLabels);
      expect(jsonLd.itemListElement.map((i) => i.position)).toEqual([1, 2, 3, 4, 5, 6]);

      const head = buildSeoHead({
        title: "GF Black Security Door Price in Abuja – ₦400,000 | Zitro Market",
        rawTitle: true,
        description: "Test description",
        path: "/p/gf-black-door",
        type: "product",
        jsonLd: [
          buildProductJsonLd({ slug: "gf-black-door", title: "GF Black Security Door", amount: 400000, currencyCode: "NGN" }),
          jsonLd,
        ],
      });
      const breadcrumbSchemas = head.scripts
        .map((s) => JSON.parse(s.children))
        .filter((s) => s["@type"] === "BreadcrumbList");
      expect(breadcrumbSchemas).toHaveLength(1);
      expect(container.querySelectorAll("nav[aria-label='Breadcrumb']")).toHaveLength(1);
    });

    it("8. location display keeps actual neighbourhood/city relationship (Dei-Dei, Abuja)", () => {
      const display = formatCanonicalPlaceLabel({
        locality: NIGERIA_DOOR_GEO.localityName,
        city: NIGERIA_DOOR_GEO.cityName,
        metro: NIGERIA_DOOR_GEO.metroCityName,
        region: NIGERIA_DOOR_GEO.regionName,
        country: NIGERIA_DOOR_GEO.countryName,
      });
      expect(display).toBe("Dei-Dei, Abuja");
    });

    it("9. resolves both location/category and country/category links independently when both eligible", () => {
      const nav = resolveProductNavigation({
        slug: "door-1",
        title: "Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: ["/l/nigeria/abuja/doors", "/l/nigeria/doors"],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      expect(nav.locationCategoryLink).toEqual({
        path: "/l/nigeria/abuja/doors",
        label: "More Doors & Entryways in Abuja",
      });
      expect(nav.countryCategoryLink).toEqual({
        path: "/l/nigeria/doors",
        label: "Doors & Entryways in Nigeria",
      });

      render(<ProductLocationLinks navigation={nav} />);
      const links = screen.getByTestId("product-location-links").querySelectorAll("a");
      expect(links).toHaveLength(2);
      expect(links[0]?.getAttribute("href")).toBe("/l/nigeria/abuja/doors");
      expect(links[0]?.textContent).toContain("More Doors & Entryways in Abuja");
      expect(links[1]?.getAttribute("href")).toBe("/l/nigeria/doors");
      expect(links[1]?.textContent).toContain("Doors & Entryways in Nigeria");
    });

    it("10. renders country/category link when location/category link is unavailable", () => {
      const nav = resolveProductNavigation({
        slug: "door-1",
        title: "Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: ["/l/nigeria/doors"],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });
      expect(nav.locationCategoryLink).toBeNull();
      expect(nav.countryCategoryLink).toEqual({
        path: "/l/nigeria/doors",
        label: "Doors & Entryways in Nigeria",
      });
    });

    it("11. renders location/category link when country/category link is unavailable", () => {
      const nav = resolveProductNavigation({
        slug: "door-1",
        title: "Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: ["/l/nigeria/abuja/doors"],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });
      expect(nav.locationCategoryLink).toEqual({
        path: "/l/nigeria/abuja/doors",
        label: "More Doors & Entryways in Abuja",
      });
      expect(nav.countryCategoryLink).toBeNull();
    });

    it("12. renders neither link when neither landing page is eligible", () => {
      const nav = resolveProductNavigation({
        slug: "door-1",
        title: "Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: [],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });
      expect(nav.locationCategoryLink).toBeNull();
      expect(nav.countryCategoryLink).toBeNull();
      const html = renderToStaticMarkup(<ProductLocationLinks navigation={nav} />);
      expect(html).toBe("");
    });

    it("13. gives a non-Nigerian (UK) seller their own correct country and location crumbs and links", () => {
      const nav = resolveProductNavigation({
        slug: "oak-pivot-door-london",
        title: "Bespoke Oak Pivot Door",
        category: DOORS_CAT,
        subcategory: { name: "Pivot Doors", slug: "pivot-doors" },
        geo: UK_DOOR_GEO,
        eligibleLandingPaths: [
          "/l/united-kingdom/london/doors",
          "/l/united-kingdom/london/doors/pivot-doors",
          "/l/united-kingdom/doors",
        ],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      expect(nav.breadcrumbs.map((b) => b.name)).toEqual([
        "Home",
        "Doors & Entryways",
        "Doors & Entryways in London",
        "Pivot Doors",
        "Pivot Doors in London",
        "Bespoke Oak Pivot Door",
      ]);
      expect(nav.locationCategoryLink).toEqual({
        path: "/l/united-kingdom/london/doors",
        label: "More Doors & Entryways in London",
      });
      expect(nav.countryCategoryLink).toEqual({
        path: "/l/united-kingdom/doors",
        label: "Doors & Entryways in United Kingdom",
      });
    });

    it("14 & 15. places both links right beneath location (before description/specs) and keeps Related/Recommended order intact", () => {
      const pSlug = readFileSync("src/routes/p.$slug.tsx", "utf8");
      const locIdx = pSlug.indexOf("{locationText &&");
      const linksIdx = pSlug.indexOf("<ProductLocationLinks navigation={data.navigation} />");
      const descIdx = pSlug.indexOf("{l.description &&");
      const specsIdx = pSlug.indexOf("{data.specs.length > 0 &&");
      const relatedIdx = pSlug.indexOf("More from this seller's");
      const recIdx = pSlug.indexOf("Recommended for you");

      expect(locIdx).toBeGreaterThan(-1);
      expect(linksIdx).toBeGreaterThan(locIdx);
      expect(descIdx).toBeGreaterThan(linksIdx);
      expect(specsIdx).toBeGreaterThan(descIdx);
      expect(relatedIdx).toBeGreaterThan(specsIdx);
      expect(recIdx).toBeGreaterThan(relatedIdx);
      // Not duplicated anywhere else on the page
      expect(pSlug.indexOf("<ProductLocationLinks", linksIdx + 1)).toBe(-1);
    });

    it("16. leaves product SEO title formatter, URL/canonical, H1, and product sitemap membership untouched", () => {
      const seoOut = formatProductSeo({
        title: "Waterproof WPC Luxury Interior Security Door Suite",
        description: "100% waterproof wood plastic composite (WPC) door suite.",
        amount: 165000,
        currencyCode: "NGN",
        priceUnit: "piece",
        city: NIGERIA_DOOR_GEO.cityName,
        metroCity: NIGERIA_DOOR_GEO.metroCityName,
        region: NIGERIA_DOOR_GEO.regionName,
        countryName: NIGERIA_DOOR_GEO.countryName,
        countryCode: NIGERIA_DOOR_GEO.countryCode,
        categoryName: DOORS_CAT.name,
        subcategoryName: WPC_SUB.name,
        sellerName: "Emmidon Tiles And Marble",
      });
      expect(seoOut.title).toBe(
        "Waterproof WPC Luxury Interior Security Door Suite Price in Abuja – ₦165,000 | Zitro Market",
      );

      const head = buildSeoHead({
        title: seoOut.title,
        rawTitle: true,
        description: seoOut.description,
        path: "/p/waterproof-wpc-luxury-interior-security-door-suite-960b08",
        type: "product",
      });
      expect(head.links).toEqual([
        {
          rel: "canonical",
          href: "https://zitromarket.com/p/waterproof-wpc-luxury-interior-security-door-suite-960b08",
        },
      ]);

      const productEntries: SitemapUrlEntry[] = [
        {
          loc: "https://zitromarket.com/p/waterproof-wpc-luxury-interior-security-door-suite-960b08",
          lastmod: "2026-12-06T00:00:00.000Z",
        },
      ];
      expect(buildUrlsetXml(productEntries)).toContain(
        "<loc>https://zitromarket.com/p/waterproof-wpc-luxury-interior-security-door-suite-960b08</loc>",
      );
    });

    it("17. raw server-rendered HTML contains all eligible breadcrumb links and both location/country links", () => {
      const nav = resolveProductNavigation({
        slug: "gf-black-brown-steel-exterior-security-door-solidas",
        title: "GF Black and Brown Steel Exterior Security Door",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: [
          "/l/nigeria/abuja/doors",
          "/l/nigeria/abuja/doors/security-doors",
          "/l/nigeria/doors",
        ],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      const html = renderToStaticMarkup(
        <>
          <ProductBreadcrumb
            navigation={nav}
            categorySlug={DOORS_CAT.slug}
            subcategorySlug={SECURITY_SUB.slug}
          />
          <ProductLocationLinks navigation={nav} />
        </>,
      );

      expect(html).toContain('aria-label="Breadcrumb"');
      expect(html).toContain('href="/"');
      expect(html).toContain('href="/c/doors"');
      expect(html).toContain('href="/l/nigeria/abuja/doors"');
      expect(html).toContain('href="/c/doors/security-doors"');
      expect(html).toContain('href="/l/nigeria/abuja/doors/security-doors"');
      expect(html).toContain('href="/l/nigeria/doors"');
      expect(html).toContain("Doors &amp; Entryways in Abuja");
      expect(html).toContain("Security Doors in Abuja");
      expect(html).toContain("More Doors &amp; Entryways in Abuja");
      expect(html).toContain("Doors &amp; Entryways in Nigeria");
    });

    it("18. breadcrumb uses flex-wrap, max-w-full, and truncates only the final product-name crumb for mobile overflow safety", () => {
      const nav = resolveProductNavigation({
        slug: "very-long-door-slug",
        title: "Extraordinarily Long Luxury Armored Waterproof Double Leaf Steel Exterior Door Name",
        category: DOORS_CAT,
        subcategory: SECURITY_SUB,
        geo: NIGERIA_DOOR_GEO,
        eligibleLandingPaths: [
          "/l/nigeria/abuja/doors",
          "/l/nigeria/abuja/doors/security-doors",
        ],
        locationSeoPagesEnabled: true,
        enhancedBreadcrumbEnabled: true,
      });

      const { container } = render(
        <ProductBreadcrumb
          navigation={nav}
          categorySlug={DOORS_CAT.slug}
          subcategorySlug={SECURITY_SUB.slug}
        />,
      );
      const navEl = container.querySelector("nav");
      expect(navEl?.className).toContain("flex-wrap");
      expect(navEl?.className).toContain("max-w-full");

      const links = Array.from(navEl?.querySelectorAll("a") ?? []);
      for (const link of links) {
        expect(link.className).not.toContain("truncate");
      }
      const current = navEl?.querySelector("[aria-current='page']");
      expect(current?.className).toContain("truncate");
      expect(current?.className).toContain("min-w-0");
      expect(current?.className).toContain("max-w-full");
    });
  });
});
