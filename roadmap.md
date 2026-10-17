# Backend domains milestone (implemented, not certified)
- [x] Global foundations: countries/currencies tables, ISO currency + origin/destination on listings, seller/storefront country, profile locale.
- [x] Services vertical: services, service_media, service_requests (booking lifecycle) with RLS.
- [x] Seller subscriptions, verification requests, saved items, notifications tables with RLS.
- [x] Published-listing integrity: primary image and required attributes cannot be deleted while published.
- [ ] Reconcile branding, canonical money and actual schema tracking.
- [ ] Certify live authorization, transitions, quotas and private data boundaries.

# Repair and reconciliation milestone
- [ ] Canonical branding and compatibility-safe monetary backfill.
- [ ] Global geography/localization structure and documented reference-data limits.
- [ ] Booking guards, subscriptions, verification history, notifications, cart ownership and admin audit.
- [ ] Runtime tests, generated types and schema tracking reconciliation.

# Next milestone
- [ ] Service seller UI (provider profile, portfolio, service requests) wired to new tables.
- [ ] Admin command center backend RPCs + audit coverage.
- [ ] Verification/subscription/notification workflows in UI.
- [ ] Cart UI with per-seller WhatsApp checkout.

# Product-selling milestone (done earlier)
- [x] Seller onboarding, listing studio, publish, public feed/search/detail/showroom.

# Previous preview milestone
- [x] Marketplace home, search, sign-in and seller entry; build OK; local browser flows pass.
