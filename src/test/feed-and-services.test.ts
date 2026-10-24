import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { whatsappLink, priceLabel } from "@/lib/format";
import type { CardService } from "@/components/ServiceCard";

describe("ServiceCard & WhatsApp Action", () => {
  const mockService: CardService = {
    id: "svc-123",
    slug: "expert-plumbing-install",
    title: "Expert Plumbing & Pipe Installation",
    description: "Full residential and industrial pipe fitting.",
    amount: "25000",
    currency_code: "NGN",
    price_unit: "job",
    is_starting_price: true,
    city: "Lagos",
    state: "Lagos",
    primary_media_path: "services/pipe.jpg",
    primary_media_kind: "image",
    category_name: "Plumbing & Water Systems",
    seller_id: "seller-123",
    seller_name: "Flow Master Plumbing",
    seller_slug: "flow-master",
    seller_avatar_path: "avatars/flow.jpg",
    seller_verified: true,
    seller_whatsapp: "+2348012345678",
  };

  it("formats starting price and unit correctly", () => {
    expect(priceLabel(mockService)).toBe("From ₦25,000 / job");
  });

  it("generates a valid WhatsApp enquiry URL with product context", () => {
    const waUrl = whatsappLink(
      mockService.seller_whatsapp!,
      mockService.seller_name!,
      [
        {
          title: mockService.title,
          quantity: 1,
          url: `https://zitromarket.com/service/${mockService.slug}`,
          price: priceLabel(mockService),
        },
      ]
    );

    expect(waUrl).toContain("https://wa.me/2348012345678");
    expect(waUrl).toContain(encodeURIComponent(mockService.title));
    expect(waUrl).toContain(encodeURIComponent(`https://zitromarket.com/service/${mockService.slug}`));
  });
});

describe("Migration 0030: Seller Search Security & Directory Privacy Boundary", () => {
  const sql = readFileSync("drizzle/migrations/0030_seller_search_security_and_directory.sql", "utf8");

  it("enforces minimum query length >= 2 at database boundary", () => {
    expect(sql).toContain("length(btrim(p_query)) >= 2");
  });

  it("requires active seller status for discovery", () => {
    expect(sql).toContain("s.status = 'active'");
  });

  it("requires verified published presence (listing or service) before a seller can appear", () => {
    expect(sql).toContain("EXISTS (");
    expect(sql).toContain("FROM public.listings l");
    expect(sql).toContain("l.seller_id = s.id AND l.status = 'published'");
    expect(sql).toContain("FROM public.services sv");
    expect(sql).toContain("sv.seller_id = s.id AND sv.status = 'published'");
  });
});

describe("Product Family Relationships & Error Hardening", () => {
  it("verifies public.functions source has error boundary and does not swallow related query errors", () => {
    const code = readFileSync("src/lib/public.functions.ts", "utf8");
    expect(code).toContain("console.warn(\"[getListingFn] related products query error:\"");
    expect(code).toContain("recommend_listings");
  });

  it("verifies service detail function getServiceFn exists and resolves seller details", () => {
    const code = readFileSync("src/lib/public.functions.ts", "utf8");
    expect(code).toContain("export const getServiceFn = createServerFn");
    expect(code).toContain("service_attribute_values");
  });
});
