# Backend domains milestone (implemented, not certified)
- [x] Global foundations: countries/currencies tables, ISO currency + origin/destination on listings, seller/storefront country, profile locale.
- [x] Services vertical: services, service_media, service_requests (booking lifecycle) with RLS.
- [x] Seller subscriptions, verification requests, saved items, notifications tables with RLS.
- [x] Published-listing integrity: primary image and required attributes cannot be deleted while published.
- [x] Reconcile branding and canonical money; SQL is replay authority, custom snapshots are not live inventories.
- [ ] Certify live authorization, transitions, quotas and private data boundaries.

# Repair and reconciliation milestone
- [x] Canonical branding and compatibility-safe monetary backfill.
- [x] Global geography/localization structure and documented reference-data limits.
- [x] Implement booking guards, subscription lifecycle, verification history, trusted notifications, cart profile FK and admin audit.
- [x] Generated types, 33 unit/regression tests and public browser checks.
- [ ] Signed-in actor transition, quota 3-vs-4, concurrency, storage mutation and replay certification: blocked on isolated test environment and authorized test identities.
- [ ] Media delivery certification: existing product photo renders a gray placeholder; not repaired or certified in this milestone.

# Cloudinary media architecture
- [ ] Securely configure existing Cloudinary credentials in this project: no accessible Cloudinary connection or server credentials found. Preserve existing asset IDs/folders; no account creation or asset mutations.
- [ ] Replace existing upload/delivery internals and extend existing media metadata/relationships after setup; certify signing, ownership, private/public delivery and reference-aware cleanup before completion.

# Next milestone
- [ ] Service seller UI (provider profile, portfolio, service requests) wired to new tables.
- [ ] Admin command center backend RPCs + audit coverage.
- [ ] Verification/subscription/notification workflows in UI.
- [ ] Cart UI with per-seller WhatsApp checkout.

# Product-selling milestone (done earlier)
- [x] Seller onboarding, listing studio, publish, public feed/search/detail/showroom.

# Previous preview milestone
- [x] Marketplace home, search, sign-in and seller entry; build OK; local browser flows pass.
