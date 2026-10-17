# Open Markets — Backend Handover Contract (for Anti-Gravity)

Status of the Lovable-built foundation. Everything below reflects code and live database objects that actually exist; gaps are marked explicitly.

## Identity
- Product name: **Open Markets** (two words). Global marketplace, incl. China–Africa trade. Legacy identifiers (`dbm_*` migration names, `price_ngn` RPC output, storage paths) are compatibility exceptions, not branding.
- No payments/wallets/escrow/checkout. Plans and entitlements are backend capability definitions only.

## Source of truth
- Schema: versioned SQL migrations in `drizzle/migrations/` (0000–0006). `drizzle/schema.ts` is intentionally blank; never hand-edit `meta/_journal.json` or snapshots.
- Generated types: `src/integrations/supabase/types.ts` (regenerate after schema changes).
- Apply schema changes only via the Lovable migration tool; additive, zero-downtime migrations only.

## Media (Cloudinary)
- Binaries live in Cloudinary (cloud `lw0zczk9`); Postgres stores metadata only in `media_assets` (public_id, resource_type, delivery_type, dimensions/duration, moderation state) plus relationship tables (`listing_media`, `service_media`).
- Server-only adapter: `src/lib/cloudinary.server.ts` (signed uploads, signature verification, signed delivery URLs, reference-aware destroy). Client-safe policy: `src/lib/media-policy.ts` (MIME/size/dimension/duration limits, delivery decisions, transformations).
- Server functions: `src/lib/media.functions.ts`. Delivery route: `src/routes/media.$.ts` — public only for published content; drafts/evidence private; legacy storage objects keep working.
- **Credentials:** `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET` must be set in Project Settings → Secrets (server-only). Integration fails closed (throws `CloudinarySetupRequired`) when absent. No Supabase Storage fallback for new uploads.
- Rules: never delete a Cloudinary asset while any DB row references it; preserve existing asset IDs/folders; responsive transformations (`c_limit,w_{320,640,1280},f_auto,q_auto`) at delivery time.

## Core contracts
- **Auth/ownership:** accounts ≠ seller identity; `public.user_roles` + `has_role()` for admin; `owns_seller`/`owns_listing` helpers; RLS on every table.
- **Seller:** exclusive PRODUCT or SERVICE mode, niche locked after onboarding; onboarding via `create_seller_identity` / `create_global_seller_identity` RPCs.
- **Listings:** draft → published lifecycle guarded by `published_listing_integrity` and `published_mutation_guard` triggers; published primary media and required attributes cannot be deleted.
- **Money:** canonical `amount` + `currency_code` (ISO 4217); triggers sync legacy `price_ngn`/`price`/`price_ngn_monthly` at exact values — no conversion.
- **Related products:** same seller AND same manually assigned `family_id`.
- **Search:** `search_listings` RPC; build filters via `src/lib/search-input.ts`, omitting absent filters (never send undefined).
- **Service requests:** transition guard trigger; buyer owns requests, provider only assigned ones.
- **Cart:** `cart_items.user_id` FK to `profiles`; grouped by seller; seller-owned WhatsApp checkout.
- **Entitlements:** free plan = 3 active listings, enforced by `listing_quota_lock` trigger + `seller_entitlement()`; subscriptions via admin-only `admin_subscription_change`.
- **Verification:** `review_verification` RPC (admin), immutable `verification_history`, evidence snapshots, private evidence.
- **Audit/notifications:** written only by guarded triggers (`write_audit`, `lifecycle_events`); clients may only set `read_at`.

## Environment variables
- Browser: `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`, `VITE_SUPABASE_PROJECT_ID`.
- Server-only: `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `CLOUDINARY_*`.

## Known gaps (Anti-Gravity to complete)
- Cloudinary real upload/delivery test — blocked until owner enters secrets.
- Global reference data: only 6 countries / 7 currencies seeded; regions/cities unpopulated (extensible schema ready).
- Signed-in multi-actor runtime tests (quota 3-vs-4, concurrency, storage mutations) not yet executed — need authorized test identities.
- Service provider UI, admin command centre UI, cart UI — backend exists, UI deferred.

## Feed design memory (future UI milestone — do not build in Lovable)
Owner-supplied reference: black header, Open Markets branding with orange accents, product cards with seller identity/price/location/badges, five-item bottom nav. **Change vs reference:** remove the two tall "Products / See all" and "Services / See all" section rows; replace with two compact circular category carousels near the top — product categories auto-scroll right, service categories auto-scroll left, independently tappable, pausing for interaction/accessibility. Product grid begins immediately below. Category functionality is preserved, only the layout changes.

## UI handover materials (owner-supplied, 2026-10-17)
- **Full UI specification:** `docs/ui-foundation-spec.md` — Master UI Foundation & Complete Application Routes (54 route targets, design system, feed/search/cart/showroom reproduction rules, multi-seller cart with seller-grouped WhatsApp checkout).
- **Reference A — feed design:** `src/assets/feed-reference.png.asset.json` (CDN URL in the pointer; "DB MARKET" branding in the image is the visual reference only — ship as Open Markets).
- **Reference B — search/cart/profile design:** `src/assets/search-cart-profile-reference.png.asset.json`.
- These are authoritative visual specs for Anti-Gravity. Replace illustrative sample data with real backend data; reuse the contracts above; do not build this UI in Lovable.
