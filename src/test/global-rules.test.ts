import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { formatMoney } from "@/lib/format";

describe("currency-aware money display", () => {
  it("formats NGN with the naira symbol", () => {
    expect(formatMoney(1500, "NGN")).toBe("₦1,500");
  });
  it("formats CNY with the yuan symbol", () => {
    expect(formatMoney(200, "CNY")).toBe("¥200");
  });
  it("falls back to the ISO code for unknown currencies", () => {
    expect(formatMoney(10, "ZAR")).toBe("ZAR 10");
  });
  it("never invents a price for missing amounts", () => {
    expect(formatMoney(null, "NGN")).toBe("Price on request");
  });
});

describe("backend domain migration", () => {
  const sql = readFileSync("drizzle/migrations/0002_openmarkets_global_domains.sql", "utf8");

  it("stores an ISO currency code on every listing, defaulting to the configured market", () => {
    expect(sql).toContain("ADD COLUMN currency_code text NOT NULL DEFAULT 'NGN'");
  });
  it("records product origin country and destination markets", () => {
    expect(sql).toContain("ADD COLUMN origin_country text");
    expect(sql).toContain("ADD COLUMN ships_to text[]");
  });
  it("blocks deleting the primary image of a published listing", () => {
    expect(sql).toContain("PUBLISHED_INTEGRITY: replace the primary image");
  });
  it("blocks deleting a required attribute of a published listing", () => {
    expect(sql).toContain("required attribute");
  });
  it("gives every new table row-level security", () => {
    for (const t of ["countries", "currencies", "services", "service_media", "service_requests", "seller_subscriptions", "verification_requests", "saved_items", "notifications"]) {
      expect(sql).toContain(`ALTER TABLE public.${t} ENABLE ROW LEVEL SECURITY`);
    }
  });
  it("keeps saved items private to their owner", () => {
    expect(sql).toMatch(/saved_items[\s\S]*USING \(user_id = auth\.uid\(\)\)/);
  });
  it("lets buyers create requests only for published services", () => {
    expect(sql).toMatch(/buyer creates request[\s\S]*sv\.status = 'published'/);
  });
});
