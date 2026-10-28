# Open Markets / Zitro Market — Search Discovery Audit and Architecture (audit only)

Nothing was changed. Evidence below comes from read-only checks run in this session (28 Oct 2026). Anything not checked is listed as unverified.

## 1. Executive recommendation

Fix the basics before building an "engine". Right now search engines can see only 2 URLs, the homepage sends a temporary redirect to a URL with tracking-style parameters, and no page sets a canonical URL or structured data. In order of value:

1. Crawlable, canonical, server-rendered pages: remove the homepage redirect, add absolute canonical/og URLs, JSON-LD, and plain category/subcategory landing pages with links bots can follow.
2. One sitemap index built live from the database, split by page type and capped per file.
3. Search Console + Bing Webmaster verification and sitemap submission (done once).
4. IndexNow, triggered by a small outbox table and a scheduled sweep. Skip a queue service.
5. Merchant Center: **no-go for now**. Revisit once there are real listings with shipping/returns data.
6. SEO Command Centre as a read-only admin page that reads cached Search Console/Bing data. Build it after steps 1–4.

What changes from the original proposal: put crawlability and the redirect first, ahead of sitemaps. Use one outbox table with a sweep instead of DB triggers calling HTTP. Hold Merchant Center back. Image sitemaps only if needed. No hreflang until there are translated pages. The AntiGravity agent gets read-only access through connectors.

## 2. Verified findings

| Area | Evidence | Observation |
|---|---|---|
| Hosting | `curl -I https://zitromarket.com/` → `server: Vercel` | Production is on Vercel, as stated |
| Homepage | Same request → `307 location: /?mode=product&category=&sub=` | Temporary redirect to a parameter URL on the most important page. It splits signals and creates duplicates. **P0** |
| robots.txt | `public/robots.txt`, served live | Blocks /sell, /cart, /auth, /admin. `Sitemap: /sitemap.xml` is relative, but the standard needs an absolute URL. /profile, /saved, /settings, /subscription, /create, /media are not covered |
| Sitemap | `src/routes/sitemap[.]xml.ts`; live output | Hardcoded to 2 URLs (`/`, `/search`). No products, showrooms or services. `/search` should not be in it |
| Metadata | `src/lib/seo.ts` `pageHead()` | Has title, description, og/twitter tags and a noindex option. No canonical tag. og:image is the relative `/icon-512.png`, so listing images are never used. Brand text is "Zitro Market" |
| Detail pages | `src/routes/p.$slug.tsx`, `s.$slug.tsx`, `service.$slug.tsx` | Use `pageHead`. Descriptions are raw text with no length limit. No JSON-LD and no breadcrumbs. The "unavailable" state needs checking: it must return a real 404/410, not a 200 page |
| Rendering | TanStack Start SSR with route loaders | Pages can be server-rendered. Whether the HTML includes listing content was **not verified live** because the homepage redirect stopped the fetch and no live product slug was tested |
| Data (Lovable Cloud DB) | `listings`: published 2, draft 2, archived 2; `storefronts` 1; services 0 rows | Scale is tiny. Crawl budget and sharding are not concerns yet |
| Visibility helpers | `listing_is_public()`, `seller_is_public()`, `listings.status/published_at/updated_at/slug`, `sellers.status`, `storefronts.slug` | The eligibility rules already exist in the database and should be reused for the sitemap |

### Could not access or verify
- **Database mismatch, needs your answer:** this Lovable project is wired to backend ref `sykwnqhqhdpzncpmxzwb`. You named production as `rfpctudoprcavdgovqyf`. I can't confirm which one zitromarket.com reads from. Its sitemap uses its own domain and the code matches this repo, but the env values on Vercel are unknown.
- GitHub `main` vs this workspace: not compared, because there is no GitHub tool in this session.
- Vercel project settings, env-var names, redirects, crons: no access.
- Search Console / Bing: not connected, so property and indexing status is unknown.
- Current Google, Bing and Merchant Center limits are based on my knowledge, not checked in documentation this session. Re-check them before implementing.

## 3. Gap matrix

| # | Current | Risk | Recommendation | Priority |
|---|---|---|---|---|
| 1 | Homepage 307 to parameter URL | Index dilution, weak homepage | Serve `/` directly. Default mode lives in state, and parameters appear only after user action | P0 |
| 2 | No canonical | Duplicates from `?mode`, filters, sorting | Absolute canonical on every indexable page, built from one `SITE_URL` | P0 |
| 3 | Sitemap has 2 static URLs | Listings found only through links | DB-driven sitemap index (section 4) | P0 |
| 4 | robots: relative Sitemap, private routes missing | Sitemap ignored, private pages crawled | Absolute Sitemap line. Add Disallow and `noindex` for /profile, /saved, /settings, /subscription, /create | P0 |
| 5 | No JSON-LD | No rich results | Product/Offer, Organization, BreadcrumbList, LocalBusiness/Service (section 6) | P1 |
| 6 | og:image is the site icon | Weak sharing and image discovery | Cloudinary primary image as an absolute URL with fixed size | P1 |
| 7 | No category landing pages | No pages that collect category demand | `/c/{niche}/{category}/{sub}` server-rendered with paginated `<a href>` links | P1 |
| 8 | `/search` is indexable | Thin, near-infinite URLs | `noindex, follow` on all search results | P1 |
| 9 | Unknown removed-listing status | Soft-404s | 410 for deleted/archived, 404 unknown, 301 old slug → new | P1 |
| 10 | No ping on publish | Slow recrawl | IndexNow outbox (section 7) | P2 |
| 11 | No monitoring | Problems go unseen | GSC/Bing connectors + admin page | P2 |

## 4. Sitemap structure

```text
/sitemap.xml                  -> sitemapindex
/sitemaps/static.xml          -> /, /services, category landing pages
/sitemaps/products-{n}.xml    -> 10,000 URLs per file (well under the 50k / 50MB limit)
/sitemaps/showrooms-{n}.xml
/sitemaps/services-{n}.xml
```
- Order by `id`, then use keyset pagination for page n. File count = ceil(count/10000).
- `lastmod` = the row's own `updated_at` (`greatest` of the listing and its primary media). Never use build time or "now". Leave out `changefreq` and `priority`, which Google ignores.
- Cache for 1 hour at the edge. Use one absolute `SITE_URL` env value and never take the origin from the request, so preview hosts never leak in.
- Image sitemap extension: optional, and only after JSON-LD and `<img>` tags are correct.

## 5. Eligibility rules

- **Product:** `status='published'`, `published_at <= now()`, `listing_is_public(id)` true, seller `active`, has a primary image, valid slug, not rejected, archived or deleted.
- **Showroom:** `seller_is_public`, seller `active`, at least 1 public listing or service (avoids thin pages), slug present.
- **Service:** `status='published'`, seller active, `mode='service'`.
- **Category/subcategory:** `is_active` and at least N public items (start with N=1).
- **Never:** search, filter or sort parameters, cart, auth, admin, sell, profile, saved, settings, subscription, create, media proxy, drafts, preview hosts.
- Filters: allow `?page=` only, with a self-referencing canonical. Sorting and other filters canonicalize to the plain page and get `noindex`. Infinite scroll must also have real `?page=N` links.

## 6. Metadata and schema standards

- Title: `{title} — {category} | {brand}` up to about 60 characters. Description: cleaned text, 150–160 characters. Canonical and og:url absolute. og:image from the primary Cloudinary image.
- Product JSON-LD: `Product{name, image[], description, sku=id, brand?, category}` plus `Offer{price, priceCurrency, availability, url, seller:{Organization name}}`. Add Offer **only** when `amount` and `currency_code` exist. Leave out `availability` unless there is a stock field. Never invent GTIN, ratings, reviews or shipping. Hold off on ProductGroup because the catalogue families aren't variants.
- Showroom: `Organization` or `LocalBusiness` with address from the structured city, and `sameAs` only if real.
- Service: `Service{provider, areaServed, offers?}`.
- All pages: `BreadcrumbList` following the taxonomy, and site-wide `WebSite` + `Organization` on the homepage. Skip the SearchAction sitelinks box, which Google retired.

## 7. IndexNow design

- What it does: tells Bing, Yandex, Seznam, Naver and Yep that URLs changed. **Google does not take part.** It speeds up recrawling but guarantees nothing.
- Key: a random 32-character secret `INDEXNOW_KEY`, served at `/{key}.txt` by a server route. Never hardcode it in the browser.
- Flow: a database trigger only writes rows `(url, reason, created_at)` to an `seo_outbox` table on publish, unpublish, meaningful edit or slug change. It never makes network calls.
- A scheduled server route (every 10 min, protected by a shared secret header) takes up to 10k rows and removes duplicate URLs. It POSTs one batch to `api.indexnow.org` and marks rows `sent` or bumps `attempts`. After 5 failures with backoff a row becomes `dead`. 429 or 5xx means back off, and other 4xx stops the batch.
- A nightly sweep compares sitemap-eligible URLs with what was last sent, so missed events get fixed.

## 8. Google and Bing

- Search Console: a URL-prefix property for `https://zitromarket.com/`, verified with a META tag, plus the sitemap submitted once. Use the API for read-only search analytics, sitemap status and URL Inspection (spot checks only, about 2,000/day per property). There is no general indexing API for ecommerce, because the Indexing API is for job and livestream pages only.
- Bing: import the site from Search Console, submit the sitemap, and use IndexNow for changes. The Bing API is for reading stats.
- Both go through Lovable connectors (read-only by default) and are refreshed daily into a cache table.

## 9. Merchant Center: no-go for now

Blockers: only 2 published products, no stock or availability field, no shipping/returns policy data, and no identifiers. Checkout is through WhatsApp, so the landing page can't confirm purchase terms, and a multi-seller marketplace needs a clear seller of record. Country support for Nigeria-based merchants and target countries must be checked before committing. Revisit when there are 50+ eligible products and the shipping/return policy fields exist. The feed would then be a server route with the same eligibility rules as section 5.

## 10. AntiGravity and SEO Command Centre

- Access: read-only connectors for Search Console and Bing, a read-only database role or RPCs for counts, GitHub read access, and a Vercel read token. Writes such as sitemap resubmission or IndexNow replays need explicit approval and are logged in `audit_log`.
- Admin page `/admin/seo`: eligible vs submitted counts by type, outbox health (pending/dead), sitemap status, top queries and pages, a list of spot-checked URLs, and a "pages without image or price" quality report.

## 11. Roadmap

| Phase | Work | Acceptance |
|---|---|---|
| 0 | Confirm production database ref, set `SITE_URL`, connect GSC and Bing | Owner sign-off, property verified |
| 1 (P0) | Remove homepage redirect, canonical, robots fix, noindex private and search pages, correct 404/410/301 | `curl` shows 200 on `/`, absolute canonical, robots valid |
| 2 | Sitemap index from the database | Only eligible URLs, tests for each rule |
| 3 | JSON-LD, og images, breadcrumbs, category landing pages | Rich Results Test passes on samples |
| 4 | Outbox + IndexNow + nightly sweep | Publish → row → sent within 10 min, failures retried |
| 5 | Command Centre | Shows live counts and cached GSC data |
| 6 | Merchant Center review | Go/no-go checklist |

Rollback: each phase is its own change. The sitemap and IndexNow can be switched off with an env flag, and the outbox migration only adds tables.

## 12. Env and secrets (names only)

`SITE_URL`, `INDEXNOW_KEY`, `CRON_SECRET`, plus the GSC and Bing connector keys added when connecting. Merchant Center later.

## 13. Decisions needed

1. Which database does production use: `sykwnqhqhdpzncpmxzwb` (this project) or `rfpctudoprcavdgovqyf`?
2. Brand: "Zitro Market" is live but "Open Markets" is in project rules. Which name goes in titles and schema?
3. Should the `?mode=product` default move to `/` and `/services` paths?
4. Language plan: no hreflang until real translated pages exist. Is Chinese content planned, and at what URLs (`/zh/...`)?
5. Should archived listings return 410, or 404 with links to related items?
