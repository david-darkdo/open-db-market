# Zitro Market Beta: Feed, Search, Taxonomy & Service Cards

Status: specification only. No application code, database schema, production data or production deployment changed.
Repository: david-darkdo/open-db-market
Base commit: 36eddb4ba244018de852bda43bb86f013f4f746d
Working branch: beta/feed-search-service-architecture

## Decisions
- Preserve product category marquee moving left and service category marquee moving right.
- Keep the existing product card design and responsive grid.
- Category is the parent taxonomy level; subcategory is its child. Product family/catalogue family is a separate variant grouping.
- Category selection filters the feed in place. Service category selection must never redirect to Search.
- Search defaults to All and uses one trailing filter/sliders control; no permanent scope tabs or category carousel.
- Never expose an unfiltered directory of registered accounts.
- Services use the product-card visual system but have service-specific media and one WhatsApp enquiry action.

## Evidence from current main code
- `src/routes/index.tsx`: feed query is product-only; product categories update the home URL; service categories navigate to `/search`; taxonomy already loads active subcategories but they are not rendered.
- `src/components/CategoryCarousel.tsx`: stationary circular All control sits beside a duplicated marquee track in a clipped overflow container. Inspect its parent/background/stacking/width behavior when fixing the reported boxed/overlap appearance. Preserve motion direction, pause/focus/touch and reduced-motion behavior.
- `src/components/ListingCard.tsx`: established product card has square primary image, title, price, location, seller avatar/name/verification and compact cart action.
- `src/routes/search.tsx`: currently has All/Products/Services/Sellers tabs, only a product category carousel, and separate product/service/seller result paths. Sellers can be queried in explicit Sellers scope; All scope includes seller results when a query is present. Remove the broad Sellers tab and secure seller discovery at the database boundary.
- `src/routes/services.tsx`: service marketplace uses a distinct oversized presentation.
- `getServicesMarketplaceFn` in `src/lib/public.functions.ts`: fetches service media, attributes, seller and storefront, but category/subcategory filtering occurs in memory after a limited page is fetched; this can produce incomplete results and wrong totals. Move filters/count/pagination into SQL/RPC.
- `src/routes/s.$slug.tsx`: this is the seller showroom/profile, not an individual service detail route. Service sellers currently render oversized portfolio articles; product sellers render a card grid.
- `src/routes/p.$slug.tsx` and `getListingFn`: product detail already has gallery/specifications, same-seller family siblings and a separate `recommend_listings` recommendation query. If sections are absent, investigate family assignments, RPC output/errors and mapping before changing schema.

## Feed specification
Default: keep both opposite-direction belts and product cards; show no subcategory row.
When a product category is selected: remain on `/`, filter product results, and show a clean horizontal non-circular subcategory row between the category belts and cards. Populate it from active subcategories belonging to the selected category. Include All subcategories.
When a service category is selected: same in-place behavior and shared subcategory-row placement, filtering services; never navigate to Search.
Switching category or product/service mode clears incompatible subcategory state. All controls reset their own filters.
Marquee visual: All circle stays stationary and visually independent (no separate boxed panel); scrolling items stay clipped to their viewport and never paint over the All control. Preserve accessibility, keyboard/touch and reduced-motion support. Test mobile and desktop.

## Taxonomy and family behavior
- Category: e.g. Tiles & Slabs.
- Subcategories: Floor Tiles, Wall Tiles, Exterior Tiles, Surfaces, Porcelain Slabs, Marble, Borders, Step & Riser Tiles.
- Product family/catalogue family: variants such as 60×60 and 60×120, linked through existing family IDs.
- Product detail keeps gallery/specifications, then Related products (family siblings), then Recommended products (independent recommendation signal). Never conflate these sets.
- Distinguish true empty results from query/RPC failures; do not silently turn errors into empty sections.

## Search specification
- Clean default All view, one search field with a filter/sliders button at its trailing edge.
- Remove moving All Products category belt and the All/Products/Services/Sellers tab row.
- Filter popover/bottom sheet: listing type (All/Products/Services), category, dependent subcategory, location (country/state/city where supported); search term remains in the main input; Clear and Apply actions.
- Applied filters persist in URL state and support refresh/back/forward/share.
- Type change clears incompatible category/subcategory; category change clears subcategory.
- No seller directory by default. Seller/storefront matches may be a secondary group only after a meaningful non-empty query.
- Enforce public discoverability in SQL/RPC/RLS: only active, public, eligible storefronts/sellers with published marketplace presence. Never return auth.users, private profiles, pending/inactive/suspended accounts, emails, phone numbers or internal account data. Test empty query and private/inactive records. Hiding a button is not a security control.
- Keep a clean result insertion point for future promoted cards, but do not implement ads without an existing promotion contract.

## Unified service card and detail
- Share the product card layout primitives: same dimensions, image ratio, typography, spacing, seller identity and responsive grid.
- Product primary asset remains an image; retain Add to Cart.
- Service primary asset may be image or video. Video gets a restrained playable preview/play affordance; no autoplay with sound. Show title, starting price/price unit, location/coverage, seller avatar/name/verification.
- Service card has exactly one primary CTA: green WhatsApp icon + “Enquire on WhatsApp”. No Add to Cart and no redundant View Profile button. Seller avatar/name is the profile link.
- Service card body opens an individual service detail page, not the provider showroom.
- Add/confirm a distinct route such as `/service/$slug`; `/s/$slug` remains seller profile/showroom. Detail supports image/video gallery, description, service attributes/specifications, provider identity/location and encoded WhatsApp enquiry.
- Convert service-provider showroom portfolio articles to the same responsive service-card grid. Preserve owner-only management controls and subscription/entitlement visibility.

## Data/security requirements
Inspect schema, policies and RPCs for listings, services, listing_media, service_media, categories, subcategories, catalogue_families, product_families, storefronts, sellers and search_directory.
Apply filters before pagination/counting; return typed card records including primary media kind and seller identity. Confirm public service rows require published status and active/eligible seller entitlement. Keep subscription checks and RLS. Never trust client-provided seller IDs or visibility flags.

## Beta acceptance tests
1. Default feed preserves belt directions, existing product cards and no subcategory row.
2. Product and service category clicks stay on feed, reveal only the selected category's subcategories, and filter correct card types.
3. Switching category/mode resets incompatible subcategory; All resets filters.
4. All controls remain stationary; no marquee overlap; reduced motion, keyboard and touch work.
5. Search defaults to All; filter control applies type/category/subcategory/location and URL state survives navigation.
6. Empty search returns no seller directory; matching query returns only eligible public storefronts; private/inactive accounts never appear.
7. Product details preserve cart/gallery/specs; family-related and recommended sections remain distinct and are tested against real data/RPC.
8. Services display in product-like grid cards; support image/video primary media, price/location/provider identity and one WhatsApp CTA.
9. Service cards open service detail; seller identity opens provider profile; provider profile uses service-card grid.
10. Service filters and totals are correct across pagination; typecheck, lint, tests, build and mobile/desktop browser QA pass.

## Implementation order
1. Audit schema/RLS/RPCs and real taxonomy, family, media and service records. No production data mutation.
2. Implement feed mode/category/subcategory state and marquee layout repair.
3. Secure seller discovery at SQL/RPC boundary and implement URL-backed advanced search filters.
4. Build shared card primitives, service card, individual service detail route and service profile grid.
5. Diagnose related/recommended data and RPC root cause.
6. Run typecheck, lint, tests, build and beta QA. No production deployment or schema/data migration without review and explicit approval.

## Safeguards
Do not redesign product cards or reverse marquee directions; do not redirect service-category clicks; do not expose all accounts; do not treat product families as subcategories; do not remove product Add to Cart; do not add cart to services; do not add redundant View Profile CTA; do not deploy beta to production without approval.
