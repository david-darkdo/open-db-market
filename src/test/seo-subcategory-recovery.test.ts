import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { resolveProductNavigation } from "@/lib/product-navigation";

describe("0134 SEO Subcategory Recovery & Outbox Fix", () => {
  const supabaseSql = readFileSync(
    "supabase/migrations/20261226020000_unify_subcat_seo_fix_outbox_claim_and_sync.sql",
    "utf8",
  );
  const drizzleSql = readFileSync(
    "drizzle/migrations/0134_unify_subcat_seo_fix_outbox_claim_and_sync.sql",
    "utf8",
  );

  it("keeps Supabase and Drizzle migration 0134 identical", () => {
    expect(drizzleSql).toBe(supabaseSql);
  });

  it("unifies location_subcategory seller threshold to 1 while retaining min_listings >= 3", () => {
    expect(supabaseSql).toContain("'{min_distinct_sellers_location_subcategory}'");
    expect(supabaseSql).toContain("'1'::jsonb");
    expect(supabaseSql).toContain("COALESCE((v_cfg->>'min_listings')::int, 3)");
    expect(supabaseSql).toContain(
      "COALESCE((v_cfg->>'min_distinct_sellers_location_subcategory')::int, 1)",
    );
  });

  it("fixes the ambiguous id reference in claim_seo_discovery_queue and supports location/static outbox items", () => {
    const claimBodyMatch = supabaseSql.match(
      /CREATE OR REPLACE FUNCTION public\.claim_seo_discovery_queue[\s\S]*?\$function\$([\s\S]*?)\$function\$;/,
    );
    expect(claimBodyMatch).not.toBeNull();
    const claimBody = claimBodyMatch![1];

    expect(claimBody).toContain("WHERE u_skip.id = v_candidate_id;");
    expect(claimBody).not.toMatch(/WHERE\s+id\s*=\s*v_candidate_id/);
    expect(claimBody).toContain("ELSIF v_entity_type = 'location' THEN");
    expect(claimBody).toContain("ELSIF v_entity_type = 'static' THEN");
    expect(supabaseSql).toContain("'location'::text");
    expect(supabaseSql).toContain("'static'::text");
    expect(supabaseSql).toContain("CREATE OR REPLACE FUNCTION public.queue_missing_indexnow_urls");
    expect(supabaseSql).toContain("PERFORM cron.alter_job(12, active => true);");
  });

  it("emits the full 6-crumb trail including Subcategory in Abuja for single-seller 7-listing handrails", () => {
    const nav = resolveProductNavigation({
      slug: "round-stainless-steel-pipe-gold-crown-spindle-railing-material-8f9112",
      title: "Round Stainless Steel Pipe & Gold Crown Spindle Railing Material",
      category: {
        name: "Stainless Steel & Hardware",
        slug: "stainless-steel",
      },
      subcategory: {
        name: "Stainless Steel Handrail Tubes & Rails",
        slug: "stainless-steel-handrail-tubes-rails",
      },
      geo: {
        countryCode: "NG",
        countryName: "Nigeria",
        countrySlug: "nigeria",
        regionName: "Federal Capital Territory",
        regionSlug: "federal-capital-territory",
        cityName: "Dei-Dei",
        citySlug: "dei-dei",
        metroCityName: "Abuja",
        metroCitySlug: "abuja",
        localityName: null,
        localitySlug: null,
      },
      eligibleLandingPaths: [
        "/l/nigeria/stainless-steel",
        "/l/nigeria/abuja/stainless-steel",
        "/l/nigeria/abuja/stainless-steel/stainless-steel-handrail-tubes-rails",
      ],
      locationSeoPagesEnabled: true,
      enhancedBreadcrumbEnabled: true,
    });

    expect(nav.breadcrumbs.map((b) => b.name)).toEqual([
      "Home",
      "Stainless Steel & Hardware",
      "Stainless Steel & Hardware in Abuja",
      "Stainless Steel Handrail Tubes & Rails",
      "Stainless Steel Handrail Tubes & Rails in Abuja",
      "Round Stainless Steel Pipe & Gold Crown Spindle Railing Material",
    ]);

    expect(nav.breadcrumbs[4]).toEqual({
      kind: "subcategory_in_location",
      name: "Stainless Steel Handrail Tubes & Rails in Abuja",
      path: "/l/nigeria/abuja/stainless-steel/stainless-steel-handrail-tubes-rails",
    });
  });

  it("queries indexable geo_seo_landing_stats links on category pages and renders crawlable location anchors", () => {
    const publicFns = readFileSync("src/lib/public.functions.ts", "utf8");
    const categoryView = readFileSync("src/components/CategoryLandingView.tsx", "utf8");

    expect(publicFns).toContain('.from("geo_seo_landing_stats")');
    expect(publicFns).toContain('.eq("is_indexable", true)');
    expect(publicFns).toContain("category: { ...categoryInfo, locationLinks }");
    expect(categoryView).toContain('aria-label="Popular locations"');
    expect(categoryView).toContain("href={loc.canonical_path}");
  });
});
