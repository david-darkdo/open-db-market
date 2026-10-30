# Read-only audit: Zitro Market Search Discovery Engine

Nothing was edited, migrated, published or connected. The only file written is this plan.

## Executive verdict
Anti-Gravity's claimed work is **not present** in this project. Commit `11ee45f7…` does not exist in the local repository (`git cat-file` fails), and there is no `feat/search-discovery-engine` branch locally or on `origin` (only `main` and the Lovable edit branch). There is no migration 0032, no `/admin/seo` page, no IndexNow or outbox code, no JSON-LD on any page, and no category landing pages. The sitemap is still the old 2-URL version. Claims about strict TypeScript and 25/25 tests can't be confirmed from here. Treat the handover as unverified until the branch is pushed to `origin`.

## Timeline and baseline (verified from git)
- 228 commits. HEAD is `a3d32f3` (30 Oct 2026, 17:49 +0100), the most recent of five catalogue family-specification fixes.
- Search and discovery commits from Lovable: `862f03a` location data, `a1de414` search RPC arguments fix, `6b2a8b8` worldwide taxonomy, `17b83fd` feed filters, search panel and seller search privacy, `512b84e` search UX alignment, `caf5dcb` discovery diversification, intelligent search, infinite scroll and automatic subscription listing refresh.
- Search foundation milestone (earlier turn, saved as `044cf3e`): `buildSeoHead`, fixed `SITE_ORIGIN`, homepage, search and services redirects removed, robots.txt hardened.

## Lovable implementation inventory
Implemented in code:
- **Search in the database:** migrations 0008, 0030 and 0031 (search_listings, directory search, similarity matching, synonyms and refresh). The search page has Load more; the feed scrolls infinitely; recommendations are separate from related products.
- **Page tags:** `src/lib/seo.ts` gives a canonical address, social tags, robots rules and an unused `jsonLd` slot. Filtered and search views are noindex,follow. Missing records return a genuine 404.
- **Admin:** 13 admin route files plus the layout. There is no SEO page.

Partial or defective:
- `src/routes/sitemap[.]xml.ts` is hardcoded to `/` and `/search`. It builds addresses from the **request origin**, which breaks the `SITE_ORIGIN` rule: a preview host could appear in the sitemap.
- No structured data, no breadcrumbs, no category or subcategory landing pages, no crawlable HTML pagination.
- `src/test/discovery-search-refresh.test.tsx` has 12 known failures (it tests helpers that don't exist yet) and is excluded from the typecheck.
- Three strict typecheck options are off in tsconfig.json.
- Code for migrations 0017–0031 is cast to `any`.

Not yet run in this audit: the search ranking and typo behaviour against live data, and a fresh test run (last result: 160/172 tests passed).

## Cross-environment risks
- This workspace's database is the Lovable-managed instance, not `rfpctudoprcavdgovqyf`. I did not query production and cannot see it.
- Migrations 0017–0031 are present in the code but not applied to this workspace's database. Production state is unknown.
- Anti-Gravity's migration 0032 can't be reviewed because it is absent. Applying it to production before review would put the database ahead of the code on `main`.
- Brand conflict: the site says "Zitro Market", while the project rules say "Open Markets". This needs a decision from you.

## Likely next steps by Anti-Gravity (inference)
It will probably push the branch, open a pull request into `main`, ask to apply 0032 to production, then set up GSC, Bing and the IndexNow key. The risk is a merge conflict with the newer Lovable commits on `main` (catalogue specifications) and with `seo.ts` and tsconfig.json.

## Recommended next milestone
Reconcile before building anything new:
1. Anti-Gravity pushes `feat/search-discovery-engine` to `origin` without merging.
2. Diff it against `a3d32f3`. Review 0032 against migrations 0001–0031 and the live production schema, read-only.
3. Merge only after the full test suite and typecheck pass on the merged result.
4. Apply 0032 to a non-production database first.

Acceptance tests:
- The sitemap uses `https://zitromarket.com` only.
- It lists only public published listings, public showrooms and services.
- Drafts and archived items are excluded.
- JSON-LD has no invented price, stock or ratings.
- `/admin/seo` is refused for non-admins at the database level.
- The outbox retries and removes duplicates.
- The 12 search test failures are resolved or the tests are removed with reason.

## Do not do yet
- Don't apply migration 0032 to production.
- Don't set up IndexNow or Search Console keys in production.
- Don't build a Merchant Center feed.
- Don't add new search features before the branch is reconciled.

## Owner decisions needed
- The canonical brand name.
- Which database zitromarket.com reads from.
- Whether strict TypeScript must be restored before the merge.
