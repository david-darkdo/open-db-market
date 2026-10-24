import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { whatsappLink, priceLabel } from "@/lib/format";
import type { CardService } from "@/components/ServiceCard";
import { validateUploadRequest, allowedResourceTypes } from "@/lib/media-policy";

describe("ServiceCard & WhatsApp Action", () => {
  const mockServiceStarting: CardService = {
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

  const mockServiceFixed: CardService = {
    ...mockServiceStarting,
    is_starting_price: false,
  };

  it("formats starting price with 'From' when is_starting_price is true", () => {
    expect(priceLabel(mockServiceStarting)).toBe("From ₦25,000 / job");
  });

  it("does NOT prefix fixed prices with 'From' when is_starting_price is false", () => {
    expect(priceLabel(mockServiceFixed)).toBe("₦25,000 / job");
  });

  it("generates a valid WhatsApp enquiry URL with service context", () => {
    const waUrl = whatsappLink(
      mockServiceStarting.seller_whatsapp!,
      mockServiceStarting.seller_name!,
      [
        {
          title: mockServiceStarting.title,
          quantity: 1,
          url: `https://zitromarket.com/service/${mockServiceStarting.slug}`,
          price: priceLabel(mockServiceStarting),
        },
      ]
    );

    expect(waUrl).toContain("https://wa.me/2348012345678");
    expect(waUrl).toContain(encodeURIComponent(mockServiceStarting.title));
    expect(waUrl).toContain(encodeURIComponent(`https://zitromarket.com/service/${mockServiceStarting.slug}`));
  });

  it("verifies ServiceCard source has circular green WhatsApp button without text label", () => {
    const code = readFileSync("src/components/ServiceCard.tsx", "utf8");
    expect(code).toContain("bg-[#25D366]");
    expect(code).toContain("rounded-full");
    expect(code).toContain("size-7");
    expect(code).toContain("WhatsAppIcon");
    // Ensure no category badge or video label overlays are rendered on top of card media
    expect(code).not.toContain("absolute top-2 left-2 rounded-full");
  });
});

describe("Media Upload Rules: Products vs Services", () => {
  it("allows both images and videos for services and listings", () => {
    expect(allowedResourceTypes("listing", { existingImageCount: 1 })).toContain("image");
    expect(allowedResourceTypes("listing", { existingImageCount: 1 })).toContain("video");
    expect(allowedResourceTypes("service")).toContain("image");
    expect(allowedResourceTypes("service")).toContain("video");
  });

  it("rejects product video upload when no product image exists yet", () => {
    const err = validateUploadRequest(
      "listing",
      { type: "video/mp4", name: "demo.mp4", size: 1024 * 1024 },
      { existingImageCount: 0 }
    );
    expect(err).toBe("A valid product image must be uploaded before adding a video. The first product asset must be an image.");
  });

  it("permits product video upload when valid image already exists", () => {
    const err = validateUploadRequest(
      "listing",
      { type: "video/mp4", name: "demo.mp4", size: 1024 * 1024 },
      { existingImageCount: 1 }
    );
    expect(err).toBeNull();
  });

  it("permits service video upload even as first asset", () => {
    const err = validateUploadRequest("service", { type: "video/mp4", name: "portfolio.mp4", size: 1024 * 1024 });
    expect(err).toBeNull();
  });
});

describe("Search Experience & Privacy: No Inventory Disclosures & Decoupled Filters", () => {
  const code = readFileSync("src/routes/search.tsx", "utf8");

  it("decouples desktop Popover and mobile Sheet open states", () => {
    expect(code).toContain("desktopFilterOpen");
    expect(code).toContain("mobileFilterOpen");
  });

  it("does not disclose total inventory counts to public searchers", () => {
    expect(code).not.toContain("results found");
    expect(code).not.toContain("totalResults");
    expect(code).not.toContain("Products (${");
    expect(code).not.toContain("Services & Portfolios (${");
  });

  it("interleaves products and services in a unified stream for 'All' mode", () => {
    expect(code).toContain("mixedStream");
    expect(code).toContain("item.kind === 'product'");
    expect(code).toContain("<ServiceCard");
    expect(code).toContain("<ListingCard");
  });
});

describe("Category Marquees: Manual Drag/Swipe & Auto-Resume", () => {
  const code = readFileSync("src/components/CategoryCarousel.tsx", "utf8");

  it("supports pointer capture and drag in both directions", () => {
    expect(code).toContain("onPointerDown");
    expect(code).toContain("onPointerMove");
    expect(code).toContain("onPointerUp");
    expect(code).toContain("setPointerCapture");
    expect(code).toContain("touch-pan-y");
  });

  it("suppresses accidental click events following a drag gesture", () => {
    expect(code).toContain("suppressClickRef");
    expect(code).toContain("onClickCapture");
  });

  it("smoothly resumes the marquee animation after release", () => {
    expect(code).toContain("resumeTimerRef");
    expect(code).toContain("animationDelay");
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
