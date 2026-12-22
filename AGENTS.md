<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->

- Keep preview sample inventory in a client-safe demo module, separate from persisted listing reads, so demo content is never mistaken for seller data.
- Keep seller tools under the managed authenticated layout and use the browser database client with owner RLS for writes; public showroom reads use anonymous server functions to keep drafts private.
- ProductSeller owns onboarding and the draft/media/publication workflow, using existing database guards as authoritative validation.
- Reusable catalogue families use catalogue_families and listings.catalogue_family_id; preserve legacy seller family references for existing products, and constrain related queries by seller plus the applicable family field.
- Showroom avatar/cover and taxonomy images reference media_assets IDs through the single upload adapter; media visibility and reference counts include every relationship to protect private assets and cleanup.
- Build RPC filters through the typed search-input helper, omitting absent filters to use database defaults rather than sending undefined.
- Schema source of truth is versioned SQL migrations under drizzle/migrations (drizzle/schema.ts stays blank); never hand-edit the journal.
- Canonical money uses amount (amount_monthly for plans) and currency_code; compatibility triggers synchronize legacy monetary columns so historical RPCs and clients preserve exact values without conversion.
- SQL migrations are replay authority; custom Drizzle snapshots remain tool-generated empty metadata and must not be interpreted as live-schema inventories.
- Trusted lifecycle notifications and immutable histories are written only by guarded database triggers; client notification writes are limited to read_at.
- Legacy dbm migration names, price_ngn RPC output, and infrastructure identifiers remain compatibility exceptions, never product branding.
- Published listings are protected by the published_listing_integrity trigger: primary image and required attributes cannot be deleted while published.
- Media binaries go through the single server-only Cloudinary adapter (src/lib/cloudinary.server.ts) and media.functions.ts; Cloudinary rows are registered only by the server after signature verification, legacy storage rows stay readable, so clients cannot forge assets.

- Product location_country is independent of origin_country and ships_to; structured cities derive location names and country to avoid origin/location confusion.
- Unified directory search reads separate services and storefronts through RLS; products retain the indexed search_listings contract for compatibility.
- Admin capabilities are database functions that check is_admin() and write audit rows (admin_moderate, admin_set_seller_status, admin_overview, admin_list_accounts, admin_taxonomy_usage); the /admin layout gate is UX only.
- Plan limits live in plan_entitlements (allowed keys are a DB check constraint) and are enforced by triggers via seller_entitlement(); never hardcode limits in UI.
- Drawer and subscription cards use useSubscriptionState's account-scoped cache and resolveActiveSubscription; only a currently valid subscription row proves activation, so legacy plan references and receipts cannot display ACTIVE.
- Recommendations (recommend_listings) are a separate discovery signal and exclude the same-seller+same-family related set.
- FileDropzone owns selection validation and local drag events; upload-batch serializes files with per-file recovery while each flow retains its existing upload helper, roles, query refresh and database guards.

- All public route <head> tags go through buildSeoHead in src/lib/seo.ts; canonical/og URLs use the fixed SITE_ORIGIN, never the request origin, so preview hosts never become canonical.
- The homepage strips default search params (stripSearchParams) so `/` is served directly; filtered feed and search views are noindex,follow until dedicated category pages exist.
- Code for manual payments, plan target_mode and bank accounts targets migrations 0017–0031, which are not applied to this workspace database; those calls are cast to any until the generated types match the production schema. Re-tighten them once types are regenerated from production.
- Route search params use zod schemas (Standard Schema) with defaults plus stripSearchParams, so links may omit filters and default values never appear in URLs.

- Customer Service scope is enforced only in SECURITY DEFINER RPCs (customer_service_directory, customer_service_log_contact, customer_service_contact_history) via _cs_in_scope; agents get no direct read on other accounts, and src/lib/customer-service.ts accountInScope must mirror the SQL rule.
- Use narrow migration-backed type extensions for production read contracts absent from managed generated types; keep generated files untouched and preserve client credentials and RLS.
