# Zitro Market — Global Discovery Architecture Audit (read-only)

No code, data, migration or deployment was changed. This plan is the only file written. Approving it does not start any building; the next step is architectural reconciliation.

## 1. Vision as understood
A global commercial discovery platform with:
- Products, services, providers, showrooms and businesses as distinct public entities.
- Discovery by search engines and by an internal search that understands intent, names, aliases, specifications and location.
- Measurement and admin tooling, so discovery is observable and can be improved.

Nigeria and China–Africa trade are the first markets, not the boundary.

## 2. Current architecture found (verified from git)
- **This workspace is behind GitHub.** Workspace HEAD is `f7affec`. `origin/main` is `395f9ae`, six commits ahead, and includes PR #16 (`ece4ba4`, `feat/search-discovery-reconciled`) and the Vercel cron fix. The workspace has no commits that GitHub lacks, so it fast-forwards cleanly.
- **Changes on `origin/main`:** 36 files, about 5,900 lines added.
  - Migrations 0032 (family attribute guard) and 0033 (search discovery engine).
  - `src/lib/sitemap.server.ts` (10,000 URLs per shard, reads 1,000 rows at a time, `SITE_ORIGIN` canonicals) and `src/routes/sitemaps.$name.ts`.
  - `src/lib/structured-data.ts`.
  - Category pages `src/routes/c.$category.index.tsx` and `c.$category.$sub.tsx`, plus `CategoryLandingView.tsx`.
  - `src/lib/indexnow.server.ts` and `src/routes/indexnow[.]txt.ts`.
  - The scheduled worker `src/routes/api.cron.seo-dispatch.ts`.
  - `src/routes/admin.seo.tsx` and `src/lib/seo-admin.functions.ts`.
  - Discovery helpers (`query-normalizer`, `ranking`, `diversify`).
  - A new test suite, `sitemap-discovery-scalability.test.ts`.
  - `vercel.json` with a daily cron at `0 0 * * *`.
- **Migration 0033 contents:**
  - The `seo_discovery_outbox` table. Grants and admin-only policies are present.
  - Triggers on listings, services, storefronts, categories, subcategories, sellers and subscriptions.
  - Queue functions `claim_seo_discovery_queue`, `report_seo_discovery_batch` and `retry_failed_seo_discovery_events`. Claiming is limited to an admin or the service role.
  - `get_seo_discovery_queue_stats`.
  - Eligibility helpers `is_seller_discovery_eligible` and `is_showroom_discovery_eligible`.
- **Existing internal search (already in this workspace's database):**
  - `search_listings` (full text and trigram typo matching, `search_synonyms`, filters, pagination).
  - `search_directory` (products, services and storefronts mixed in one ranked list).
  - `recommend_listings` and `showroom_facets`.
  - `catalogue_search_enrichment` (a trigger that fills `search_text`).

## 3. Implemented vs unverified
| Item | Status |
|---|---|
| Code on GitHub `main` | Verified present |
| Code in this workspace or the preview | Not present until synced |
| 0033 applied to production (`rfpctudoprcavdgovqyf`) | **Unverified.** No access, and the file proves nothing |
| 0033 in this workspace's database | Verified **absent**: no `seo_discovery_outbox` table |
| Drizzle journal | Stops at 0017; 0018–0033 are not tracked. Replay authority is broken |
| Vercel deployment and cron running | Unverified |
| `CRON_SECRET`, `SUPABASE_SERVICE_ROLE_KEY`, IndexNow key set on Vercel | Unverified (names only, from code) |
| GSC and Bing properties | Unverified; no connector linked |
| The claimed 25/25 tests | Not re-run here |

## 4. Search Discovery Engine assessment
- **Sound:**
  - One database outbox fed by triggers.
  - A worker that claims batches with leases and retries.
  - Canonicals always built from `SITE_ORIGIN`.
  - Sharded sitemap index.
  - Header-only cron secret (query-string secrets are rejected).
- **Weak:**
  - The worker runs once a day. That's fine for sitemaps but slow for IndexNow on unpublish or delete. Accept it, or move to an hourly external scheduler.
  - The worker uses the service-role key from Vercel's environment. That's acceptable on the server only, but it must be the key of the production project, not this Lovable one.
  - `enqueue_seo_discovery_url` is executable by any signed-in user. Its guard must be checked: it could become an outbox-spam vector.
  - No dead-letter table is visible. Failures need a terminal state after a set number of attempts, with an admin view.
  - Lastmod comes from `updated_at`, which changes on non-content updates (for example the `touch_parent_listing` trigger). That makes freshness signals noisy.
- **Must not claim:** that submission means indexing. IndexNow reaches Bing, Yandex, Seznam and Naver; Google doesn't take part, so Google relies on sitemaps plus Search Console.

## 5. Internal search assessment
- `search_directory` mixes entity types in one list. That causes the "tiles returns seller profiles" problem the owner describes.
- There is no intent step, no per-entity tabs at the database level, no search logging, no zero-result tracking, no autocomplete, and no multilingual analyser. The full-text config is effectively English or simple.
- Synonyms are a flat term → expansions table. There are no per-locale aliases and no family- or attribute-scoped aliases.
- Attributes can be filtered but aren't in the ranking. Exact model or specification tokens aren't protected from fuzzy matching.
- **Recommended UX:** tabs All, Products, Services, Providers, Showrooms, Locations. Users stays hidden until there's a privacy-safe public user profile. "Providers" and "Showrooms" can merge as "Sellers" if the owner prefers. All shows the dominant intent's section first, then up to 3–4 items from each other section.

## 6. Hybrid search and catalogue intelligence (target)
```text
query -> normalize (case, accents, units, locale) -> exact/model-token match
      -> alias resolver (catalogue_aliases: term, locale, scope=family|category|brand)
      -> intent classifier (rules first: "installation/repair" => service,
         "dealer/showroom/shop" => seller, else product; logged with confidence)
      -> per-entity retrieval: FTS + trigram + optional pgvector (top-k)
      -> fusion (reciprocal rank) + business signals (quality, freshness, verified, distance)
      -> diversification (seller cap) -> grouped response
```
- Use pgvector in the same Postgres database. Don't add a separate search service yet.
- Embeddings cover titles, descriptions and family names only, generated in the background.
- Semantic matches can never outrank an exact model or specification match.
- Keep the `search_listings` and `search_directory` interfaces. Add a new `search_v2` function next to them and switch over behind a setting.

## 7. URLs and canonicals
- Keep: `/p/{slug}`, `/s/{slug}`, `/service/{slug}`, `/c/{category}`, `/c/{category}/{sub}`.
- Add later: a `slug_redirects` table so slug changes send a 301, and 410 for permanently removed items.
- Brand pages only once brands are a real entity. Location pages (`/l/{country}/{city}`) only when inventory there passes a minimum count, to avoid thin pages.
- Filters, sort and search stay noindex,follow. Pagination uses `?page=n` with a self-canonical on each page.
- Defer language prefixes and hreflang until real translated content exists.

## 8. Sitemaps and external discovery
- Partitions: static, categories, products-N, services-N, showrooms-N. Add an info partition when the information pages exist; skip location partitions until location pages exist.
- Eligibility: published, public seller, active, not suspended, has a slug, canonical.
- Register the sitemap index in GSC and Bing via domain properties (DNS verification).
- Read Search Console performance data through the OAuth connector; Google's URL Inspection API runs about 2,000 checks a day per property, so sample rather than inspect every URL.
- Don't use Google's Indexing API: it is only for job postings and livestreams.

## 9. Information pages and AI-readable content
- Real pages: /about, /how-it-works, /buyers, /sellers, /trust-safety, /policies/*, /help with FAQ, each linking into live categories. Add Organization and WebSite (SearchAction) structured data.
- Add FAQPage markup only where the questions are visible on the page.
- llms.txt: cheap to keep as a short index of key pages, but no major engine commits to using it. Low priority; no promises.

## 10. Discovery Command Center
Modules: health overview, sitemap inventory, URL inspector (eligibility explained), outbox queue, IndexNow history, worker runs, retries and dead letters, GSC, Bing, diagnostics (canonical, robots, structured data).
- Separate labels throughout: "Submitted by us" vs "Reported by Google/Bing".
- Admin-only server functions, actions recorded in the audit log, paginated, no keys in the browser.
- Needs new tables `seo_worker_runs` and `seo_submissions`.

## 11. Search Intelligence Command Center (Phase 2)
- Needs `search_events`: query hash, normalized query, intent, result counts by type, clicks, enquiries. No PII; IP addresses not stored.
- Views: top and zero-result queries, intent mix, alias hits, ranking explanation per result, candidate aliases, A/B test flags.

## 12. International and map readiness
- Have: countries, regions and cities with latitude and longitude, `nearest_city`, and currency codes.
- Missing: coordinates on listings and services (city level only), service coverage radius or areas, locale-aware text search, unit normalization, translations tables.
- Recommendation: add PostGIS with a `geography(Point)` column plus a GiST index on storefronts, listings and services, and coverage polygons or radius for services. A bounding-box search function can come later. Build the data model now, the map UI later.

## 13. Security, performance, reliability
- Tracking: re-number 0018–0033 into the Drizzle journal or document an alternative replay process. This is the biggest integrity risk.
- Two databases: this workspace's database is behind production. Never point the preview at production; keep production keys only on Vercel.
- Check `enqueue_seo_discovery_url` guards, and the `security definer` search_path on every new function.
- Sitemap generation reads every public row on each request. Cache it at the edge (cache headers exist) and add a snapshot table if it passes about 50,000 URLs.
- Once 0033 is applied, run the security linter and denied-access tests against production.

## 14–15. Phased roadmap and acceptance criteria
**Phase 0 — Reconcile (next, required).**
- Sync the workspace to `origin/main`.
- Read-only checks on production: schema and `pg_proc` for the 0033 objects, Vercel env var names, cron logs.
- Fix journal tracking.
- Accept when: the live production schema matches the migration files, all tests pass, and a sitemap request on production returns only eligible URLs.

**Phase 1 — Harden discovery.**
- Dead letters, worker-run log, guard on `enqueue_seo_discovery_url`, slug redirects and 410s, information pages, GSC and Bing linked.
- Accept when: a publish, unpublish or delete appears in the outbox within one trigger, is submitted, and is retried up to N times before dead-lettering; the admin page shows the real state; a non-admin is refused at the database level.

**Phase 2 — Search intelligence.**
- Search event logging, then aliases, intent, per-entity search with tabs, then pgvector fusion.
- Accept when: a judged query set (at least 100 queries across English and Chinese) improves nDCG@10 over the baseline; "tiles" puts products first; "tile installation" puts services first; exact model codes rank #1; zero-result rate drops.

**Phase 3 — Growth measurement.**
- GSC and Bing performance import (daily), landing-page attribution to enquiries, opportunity lists.

**Phase 4 — Trust and scale.**
- Verification tiers, quality scores, spam and duplicate detection, PostGIS, translations, load tests.

## 16–17. How to implement (Lovable and Anti-Gravity)
- One phase per pull request. Additive migrations that are recorded in the journal.
- Each migration runs on a non-production database first, then production after review.
- Feature setting for `search_v2`; the old search functions keep working.
- Anti-Gravity: start Phase 0 by producing evidence (production schema diff, Vercel cron logs, sitemap output), not new features.

## 18. Decisions needed from you
1. Canonical brand: Zitro Market or Open Markets.
2. Final tab set (keep Users?).
3. Cron frequency: daily on Vercel Hobby, or a paid or external scheduler.
4. Whether to adopt pgvector and PostGIS.
5. Which languages to launch with.
6. Who may approve production migrations.

## Not to build yet
Merchant Center feed, map UI, location and brand landing pages, hreflang, Indexing API, separate search service.

## Note on the request
I couldn't add this audit to the task list, because files other than the plan can't be edited in this mode. I'll add it once building is allowed.
