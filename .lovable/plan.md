# Post-Phase-1 Architecture Audit (read-only)

## What was audited
- **Version checked:** latest GitHub `main` as fetched, commit `2a7623a` (31 Oct 2026, 20:25 UTC). The only commits after the Phase 1 code (`395f9ae`) are plan-file updates. So the Phase 1 sign-off on 1 Nov changed settings, not code.
- **Not inspected:** the production database (`rfpctudoprcavdgovqyf`), Vercel, Search Console and Bing.
- **Owner's runtime claims are unverified from here:** environment keys set, deployment READY, IndexNow returning 202, outbox moving from pending to submitted, 211 assertions passing. The code supports these claims but can't prove them. 23 test files exist.
- **Workspace database:** it's separate and behind production. Its missing migrations are not treated as a production defect.

## 1. Phase 1 findings, ranked
### Critical
1. **Made-up stock status.** `buildProductJsonLd` (`src/lib/structured-data.ts:149`) always sets `availability: InStock`. No stock or availability column exists, so this breaks the "never invent data" rule and Google's structured-data policy. Fix: leave availability out, or derive it from a real field.
2. **Anyone signed in can fill the queue.** `enqueue_seo_discovery_url` is executable by any signed-in user and accepts any path not on a blocklist. It doesn't check that the page exists or is eligible. A user could flood IndexNow with junk addresses, which can get the site's key flagged. Fix: revoke access from signed-in users, so only triggers and the server can add entries, and check eligibility again at send time.

### High
3. **Queue capacity.** The worker runs once a day and sends at most 200 addresses per run, so busy days build a backlog that never clears. Fix: loop until the queue is empty or 10,000 addresses, raise the batch size (IndexNow accepts up to 10,000), or run hourly on an external scheduler.
4. **Silent failures.** Items move to dead-letter after 6 attempts. "Retry all" resets every failed item at once, with no per-item retry and no limit. There's no run history table (start, end, claimed, HTTP status), so a failed or skipped daily run is invisible.
5. **Sent only once.** Each event is sent a single time. If the page goes private again before sending, there's no recheck. The worker should confirm the page is still eligible (or properly removed) before submitting.
6. **Noisy "last updated" dates.** `lastmod` comes from `updated_at`, which changes on non-content edits such as the `touch_parent_listing` trigger. Use a dedicated `content_updated_at` field instead.

### Medium
7. **Duplicate rules.** Private paths are blocked in two places: the SQL function and `indexnow.server.ts`. Keep one source of truth (the canonical-path helper) and test that both agree.
8. **Missing structured data.** Category pages have breadcrumbs but no ItemList or CollectionPage. Showroom pages lack `address` and `areaServed` built from structured location data.
9. **No redirects or 410 responses.** Slug changes send no redirect, and permanently removed items return 404, not 410.

### Runtime unknowns (confirm with evidence)
- Production schema matches 0032–0033.
- The cron job runs daily (Vercel logs).
- The sitemap returns only eligible addresses at real data volume.
- Search Console and Bing properties are verified and the sitemap is submitted.

## 2. Global SEO scope
- **Do now:**
  - Information pages: /about, /how-it-works, /buyers, /sellers, /trust-safety, /policies/{terms, privacy, prohibited-items}, /help (FAQ visible on the page), all linking into live categories.
  - Add them to the existing static sitemap partition.
  - Organization and WebSite structured data on the homepage.
- **Already correct:** category and subcategory routes exist, and filtered and search pages are noindex,follow.
- **Later:** location, brand and editorial pages (only once inventory passes a minimum per page), hreflang and translated addresses, llms.txt (cheap but optional; no engine is obliged to read it).

## 3–4. Search: current state and how it handles real queries
**Current:**
- `search.tsx` interleaves products and services in one mixed stream.
- `search_listings` combines full-text, trigram typo matching and the flat `search_synonyms` table. `search_directory` merges products, services and storefronts in one ranked list.
- There are no tabs, no intent step, no search logging, no autocomplete, and no way to tell the language of a query (the text config is effectively English or simple).

**Reasoning through the owner's examples (from code, not live tests):**
- "tiles": storefront names and bios match as strongly as product titles, so sellers can crowd out products. Rendering never separates them.
- "tile installation": no intent step, so products that mention installation compete with services.
- "tile showroom": no concept of a seller entity; it comes down to text match only.
- An exact model code (for example "PG-6060"): text-search tokenisation and the trigram threshold can split or blur the code. Nothing pins an exact match to the top.
- A typo ("tlies"): trigram matching helps for titles only; synonyms don't cover misspellings.
- A location ("tiles in Lekki"): "Lekki" is treated as a word, not a city filter; there's no location parsing.

## Phase 2 target architecture
```text
query
 -> normalize (NFKC, lowercase, accents, units "60x60cm" -> dims, locale)
 -> tokens: model/spec codes (regex, exact) | location (cities gazetteer) | intent words
 -> alias resolver: catalogue_aliases(term, locale, scope_type, scope_id, weight)
 -> intent: rules first (install/repair/fix -> service; dealer/showroom/shop/store -> seller;
            default product), confidence logged; later learned from clicks
 -> per-entity retrieval in parallel (one RPC per tab):
      products  : exact code > alias family > FTS + trigram + attribute match
      services  : same, service taxonomy
      providers / showrooms : name + category served (NOT free bio text by default)
      users     : only public, opted-in profiles (defer until a privacy model exists)
      locations : cities/regions gazetteer
 -> optional pgvector top-k per entity, fused by reciprocal rank;
    a semantic hit never outranks an exact code or alias hit
 -> business signals: quality, verified, freshness, distance, seller diversity cap
 -> response { intent, tabs:{type:{items,total}}, suggestions }
```

**Tabs**
- All, Products, Services, Providers, Showrooms, Locations. Leave Users out until public profiles and a privacy model exist.
- All shows the dominant-intent section first (8 items), then 3–4 per other section, each with a "See all" link into its tab.
- Each tab loads only its own results, with cursor paging.

**Where the boundaries go**
- **Database:**
  - New tables `catalogue_aliases`, `search_events` (hashed session, normalized query, intent, counts by type, clicked entity, enquiry flag; no IP or raw user ID) and `search_judgements`.
  - New functions `search_v2_products`, `search_v2_services`, `search_v2_sellers`, `search_v2_locations` and `suggest_v2`.
  - All existing functions (`search_listings`, `search_directory`, `recommend_listings`) stay untouched.
- **Server:** a single `searchV2Fn` in `src/lib/search/` that normalizes and classifies the query, calls the functions above, and logs the search.
- **Browser:**
  - `/search` gets tabs behind an `app_settings.search_v2` switch (off, shadow, on). Shadow mode runs v2, logs it and still shows v1.
  - Autocomplete takes 10 per type and needs at least 2 characters, debounced.
- **Semantic search:**
  - Use pgvector in the same Postgres database, with embeddings for titles, family names and short descriptions generated in the background.
  - Adopt it only after the lexical-plus-alias version is measured. It needs owner approval for cost and the embedding model.

**Search Intelligence Command Center (comes after logging)**
- Views: top and zero-result queries, intent mix, alias hits, results by type, click-through and enquiry rate, ranking explanation per result, alias suggestions, shadow comparison of v1 against v2.

## 5. Phase 3 foundations (data only, no dashboards yet)
- Record the first landing page, referrer category (organic Google or Bing, AI assistants such as chatgpt.com, perplexity.ai and copilot, direct, social) and UTM tags on each WhatsApp or enquiry click.
- Store this in a first-party `discovery_attribution_events` table with no personal data.
- Import Search Console and Bing performance data later, through connectors.
- Revenue can't be measured, because checkout happens on WhatsApp outside the platform. Track enquiries as the conversion; anything beyond that needs a seller-reported outcome flow.

## 6. Phase 4 readiness
- **Have:**
  - Countries, regions, cities with coordinates, `nearest_city`, currencies, listing origin, location and shipping destinations.
  - Seller verification workflow, moderation tools, quality score.
- **Missing:**
  - Coordinates on listings and services.
  - Service coverage area or radius.
  - PostGIS and spatial indexes.
  - Units in a standard form (for example `60x60cm` in attributes).
  - Translation tables, language-aware search configs.
  - Duplicate and spam detection.
  - A caching layer for sitemaps and search.
- **Recommended now:** decide the coordinate model only (PostGIS geography plus a spatial index), so Phase 2 location search can reuse it. The map UI comes later.

## 7. Reconciling with my previous plan
- **Confirmed:** the outbox and worker design are sound, and so are the canonical policy and the sitemap sharding.
- **Corrected:**
  - Dead-letter does exist (after 6 attempts).
  - The workspace database gap is not a production defect.
  - The bigger issues are the invented `InStock` value and who can add to the queue.
- **Still open:** migration journal governance. Production schema must be recorded as matching the migration files on every release.

## Sequence and dependencies
1. **Phase 1.1 hardening, as a separate small PR first:**
   - Remove `InStock`.
   - Revoke queue access from signed-in users and recheck eligibility when sending.
   - Drain the queue in loops each run.
   - Add the worker-run log and per-item retry in /admin/seo.
   - Information pages in the static sitemap.
   - Slug redirects and 410s.

   Keep this separate from Phase 2 so search work can't hold up fixes for live risks.
2. **Phase 2a:** `search_events` logging plus a set of judged queries (at least 150 queries, English and Chinese, product, service, seller, code, typo and location cases). Measure v1 as the baseline.
3. **Phase 2b:** normalizer, aliases, intent and per-entity v2 functions in shadow mode.
4. **Phase 2c:** tabbed UI behind the switch, plus autocomplete.
5. **Phase 2d:** Search Intelligence Command Center.
6. **Phase 2e (optional):** pgvector fusion, if the measurements justify it.
7. **Phase 3, then Phase 4.**

## How migrations are governed
- One migration per PR, additive only, recorded in the journal.
- Applied to staging or the workspace database first. On production, take a read-only schema diff before and after.
- Rollback: every v2 object is new, so rollback means turning the switch to "off". Drops happen only in a later migration.
- Never edit applied migrations.

## Acceptance tests
- **Phase 1.1:**
  - No product structured data contains a stock status without a source field.
  - A signed-in user calling the queue function is refused.
  - Seeded 1,000 events drain in one run.
  - An item that went private before sending is skipped.
  - An item dead-letters after 6 failures and is visible with retry in the admin page.
  - Information pages return 200, have a canonical and appear in the static sitemap.
  - An old slug sends a 301 to the new one.
- **Phase 2:**
  - "tiles": at least 80% of top-10 All results are products.
  - "tile installation": services are first.
  - "tile showroom": showrooms are first.
  - An exact model code ranks the matching listing first.
  - "tlies" finds tile products.
  - "tiles Lekki" applies the city filter.
  - nDCG@10 at least +15% over v1 on the judged query set.
  - Search response under 300 ms at the 95th percentile with 100k listings.
  - Zero-result rate reported.
  - No private, draft or suspended items in any tab (denied-case tests).
- **Rollback drill:** switch to off → v1 behaves exactly as before.

## Do not build yet
- Map UI, PostGIS search endpoints, Users tab, vector search before the baseline is measured.
- Location, brand and editorial landing pages; hreflang.
- Merchant Center feed, Indexing API.
- GSC and Bing dashboards before data import exists.
- A separate search engine service (Typesense, Elastic) — Postgres is enough at this size.

## Decisions needed from you
1. Canonical brand (Zitro Market or Open Markets).
2. Final tabs: do Providers and Showrooms stay separate or merge as Sellers? Is Users ever public?
3. Launch languages for search (English and Simplified Chinese?).
4. Whether to adopt pgvector and which embedding provider (cost).
5. Worker frequency (Vercel plan or external scheduler).
6. What counts as a conversion beyond a WhatsApp or enquiry click.

## Note
I couldn't add this audit to the task list, because only the plan can be edited in this mode.
