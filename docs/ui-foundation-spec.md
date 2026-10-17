# OPEN MARKETS — MASTER UI FOUNDATION & COMPLETE APPLICATION ROUTES
## Implementation Specification — Phase 1: Full UI Clone, Application Shell, Route Architecture & Functional Integration

**PROJECT:** Open Markets  
**PRODUCT:** Global Product & Services Marketplace  
**IMPLEMENTER:** Anti-Gravity  
**OBJECTIVE:** Build the complete, connected Open Markets frontend using the two supplied visual references as the exact design specifications.

---

# 1. PRIMARY MANDATE

You are continuing an existing Open Markets project.

This is NOT a new project, a redesign exercise, a prototype, or an opportunity to introduce a different visual direction.

Your task is to build the complete application UI foundation by reproducing the supplied reference images as closely as technically possible, while connecting every interface to the existing backend.

The owner will supply two visual references:

**REFERENCE A — ORIGINAL FEED DESIGN**

The Open Markets feed screenshot showing:
- Black brand header.
- Product and service category circles.
- Product listing cards.
- Orange brand accents.
- Five-item bottom navigation.
- Compact marketplace experience.

**REFERENCE B — SEARCH, CART AND PROFILE DESIGN**

The newly generated three-screen image showing:
- Search page.
- Multi-seller cart.
- Seller profile/showroom.

Treat these images as the authoritative visual specifications.

Do not merely take inspiration from them. Reproduce their layout, proportions, component hierarchy, visual density, spacing, typography, colors, card shapes, navigation positioning, and overall appearance as closely as possible.

Where the screenshot contains illustrative sample data, replace it with real Open Markets data. Do not hardcode the sample sellers, products, prices, ratings or locations.

The result must look like the supplied designs while behaving like a real commercial marketplace.

**IMPORTANT:** Do not sacrifice functionality to achieve visual similarity. Do not sacrifice visual accuracy because the backend already exists.

Both are mandatory.

---

# 2. FIRST ACTION: AUDIT BEFORE IMPLEMENTATION

Before writing UI code, inspect the current repository and establish the actual implementation state.

Inspect:

- Current framework and routing system.
- Existing layouts and components.
- Existing authentication/session implementation.
- Existing Supabase client and server-side access patterns.
- Existing database schema and migrations.
- Existing database functions and RPC contracts.
- Existing product and service data models.
- Existing seller identity and profile models.
- Existing media upload and delivery infrastructure.
- Existing Cloudinary integration.
- Existing cart and checkout logic.
- Existing search functions.
- Existing booking/request functionality.
- Existing admin authorization.
- Existing RLS policies.
- Existing application navigation.
- Current deployment configuration.

Do not create duplicate tables, duplicate database functions, duplicate authentication logic, duplicate media infrastructure, or parallel implementations.

Reuse and extend working infrastructure.

Where an existing feature is incomplete, repair it.

Where an existing database contract is insufficient, identify the precise gap and implement a compatible correction where possible.

Where a feature cannot be completed because an external dependency, missing credential, or unavailable backend capability prevents it, report the exact blocker. Do not simulate success.

Produce an internal implementation map before changing the UI:

| Interface | Existing backend contract | Existing implementation | Required work |
|---|---|---|---|
| Feed | Published product/service queries | Audit | Complete |
| Search | Search RPC and filters | Audit | Complete |
| Cart | Cart tables and seller relationships | Audit | Complete |
| Profile | Seller identity and showroom | Audit | Complete |
| Product detail | Product and media data | Audit | Complete |
| Service profile | Service and portfolio data | Audit | Complete |
| Create | Listing and upload functions | Audit | Complete |
| Admin | Privileged management functions | Audit | Complete |

This is an implementation audit, not permission to stop and submit another long planning document.

After the audit, proceed with the implementation.

---

# 3. GLOBAL DESIGN SYSTEM

Establish one reusable design system across every page.

## Brand identity

Product name: **OPEN MARKETS**

Global marketplace positioning. Do not describe the product as Africa-only.

Brand appearance:

- Primary header: near-black.
- Navigation: near-black.
- Primary accent: warm orange.
- Secondary accent: gold where appropriate.
- Main content: dark marketplace surfaces with clear contrast.
- Primary text: white or near-white.
- Secondary text: restrained grey.
- WhatsApp actions: authentic WhatsApp green.
- Verified seller indicators: orange/gold verification treatment.

The supplied screenshots determine the final appearance. Do not introduce a competing color scheme.

## Shared components

Build reusable components for:

- Brand header.
- Notification control.
- Three-line menu.
- Five-item bottom navigation.
- Category circles.
- Product cards.
- Seller identity row.
- Seller verification badge.
- Price and currency display.
- Location display.
- Rating display.
- Saved/favourite button.
- Filter controls.
- Search field.
- Product image gallery.
- Seller profile header.
- Cover image.
- Circular avatar.
- Profile tabs.
- WhatsApp contact button.
- Empty states.
- Loading states.
- Error states.
- Confirmation dialogs.
- Mobile drawers and menus.
- Pagination or infinite-loading controls.

Do not separately recreate these components on every page.

The components must be consistent and reusable.

## Responsive rules

Mobile-first implementation.

The mobile design is the primary visual target.

Tablet and desktop layouts must adapt without destroying the intended visual hierarchy.

Preserve:

- Correct safe-area spacing.
- Fixed bottom navigation on mobile.
- Appropriate scroll behavior.
- Touch-friendly controls.
- Image aspect ratios.
- Readable typography.
- No horizontal page overflow.
- No clipped content.
- No overlapping controls.

---

# 4. COMPLETE APPLICATION ROUTE ARCHITECTURE

This is one of the most important requirements.

The application must expose all major page panels and their corresponding routes.

Do not build only the homepage and leave other panels as missing routes or generic placeholders.

Every route must have a real page component, a defined layout, and a connection plan to the appropriate backend.

The routes below are the canonical route targets. If an equivalent existing route already exists, reuse it rather than creating a duplicate.

## A. Main navigation panels

1. `/` — Feed
2. `/search` — Search and discovery
3. `/create` — Create listing entry point
4. `/cart` — Shopping cart
5. `/profile` — Current user's account/profile

## B. Authentication panels

6. `/auth` — Authentication entry
7. `/auth/sign-in` — Sign in
8. `/auth/sign-up` — Registration
9. `/auth/forgot-password` — Password recovery
10. `/auth/reset-password` — Password reset
11. `/auth/verify` — Verification/callback state

Use the existing authentication system. Do not invent another one.

## C. Product discovery panels

12. `/products/:slug` — Product detail
13. `/categories/:slug` — Category results
14. `/categories/:slug/:subcategorySlug` — Subcategory results
15. `/saved` — Saved products/listings

## D. Seller/showroom panels

16. `/showroom/:slug` — Public seller showroom
17. `/showroom/:slug/products` — Seller's complete product collection
18. `/showroom/:slug/about` — Seller information
19. `/showroom/:slug/reviews` — Reviews, if the backend supports them
20. `/showroom/:slug/edit` — Owner profile editor

## E. Service panels

21. `/services` — Service discovery
22. `/services/:slug` — Service detail
23. `/providers/:slug` — Public service provider profile
24. `/providers/:slug/portfolio` — Provider portfolio
25. `/providers/:slug/edit` — Owner profile editor
26. `/bookings` — Customer booking/request history
27. `/bookings/:id` — Booking/request detail

## F. Seller creation and management panels

28. `/sell` — Seller entry/onboarding
29. `/sell/onboarding` — Seller identity and niche onboarding
30. `/sell/products/new` — Create product
31. `/sell/products/:id/edit` — Edit product
32. `/sell/services/new` — Create service
33. `/sell/services/:id/edit` — Edit service
34. `/sell/listings` — Seller listing management
35. `/sell/media` — Media management, if supported
36. `/sell/orders` — Seller order/enquiry management, where supported
37. `/sell/requests` — Seller service requests

## G. Account panels

38. `/account` — Account overview
39. `/account/settings` — Settings
40. `/account/notifications` — Notifications
41. `/account/saved` — Saved items
42. `/account/security` — Security and authentication
43. `/account/verification` — Verification status and submission

## H. Commercial and administrative panels

44. `/plans` — Plan information and entitlements
45. `/admin` — Admin Command Center
46. `/admin/sellers` — Seller management
47. `/admin/listings` — Listing moderation
48. `/admin/taxonomy` — Niche/category/subcategory management
49. `/admin/attributes` — Attribute management
50. `/admin/product-families` — Manual product-family management
51. `/admin/verification` — Verification review
52. `/admin/plans` — Plan and entitlement management
53. `/admin/audit` — Audit history
54. `/admin/settings` — Administrative configuration

Implement all 54 route targets as real route components.

Where a feature is genuinely unsupported by the existing backend, its panel must explain its current state honestly and identify the missing dependency. Do not make an attractive fake feature and present it as functional.

The routes must be reachable through the appropriate navigation, links, profile menus, listing actions, or administrative controls.

Do not put all 54 destinations in the five-item bottom navigation. The bottom navigation remains exactly the five primary destinations.

---

# 5. FEED — EXACT REPRODUCTION AND REQUIRED CORRECTION

The original feed screenshot is the authority.

Reproduce:

- Black Open Markets header.
- Notification bell.
- Three-line menu.
- Product category circles.
- Service category circles.
- Product cards in a two-column mobile grid.
- Product images.
- Product title.
- Price.
- Location.
- Seller identity.
- Seller verification badge where verified.
- Rating where supported.
- Saved/favourite interaction.
- Fixed five-item bottom navigation.

## Mandatory correction to the reference

The original image contains two tall category section-header strips.

Remove both complete strips:

**First strip to remove:**
- Products heading.
- See all.
- Scrolling-right label.

**Second strip to remove:**
- Services heading.
- See all.
- Scrolling-left label.

Do not remove the categories themselves.

Replace both strips with two compact category carousel rows placed close together:

**Product category carousel**
- Circular category images/icons.
- Continuous automatic movement to the right.
- Independently interactive.
- Category selection updates the product feed.

**Service category carousel**
- Circular category images/icons.
- Continuous automatic movement to the left.
- Independently interactive.
- Category selection updates service discovery.

Both rows must occupy minimal vertical space.

Animation requirements:

- Seamless continuous loop.
- No abrupt reset or visible jump.
- Pause on touch/drag or appropriate user interaction.
- Support manual horizontal scrolling.
- Respect reduced-motion preferences.
- Avoid competing with vertical page scrolling.
- Keep accessible labels and keyboard support.

The product feed starts immediately after these two compact rows.

The product cards must use the shared marketplace product-card component.

Do not create a second visual design for feed cards.

The feed must query real published marketplace records. No sample cards in production.

---

# 6. SEARCH PAGE — EXACT REPRODUCTION

Reproduce the supplied Search screenshot.

The search screen contains:

1. Open Markets header.
2. Search input.
3. Search/filter controls.
4. All, Products, Services and Sellers selection.
5. Product category circles.
6. Location filter.
7. Category filter.
8. Price filter.
9. Additional filter control.
10. Result count.
11. Sorting control.
12. Two-column listing results.
13. Five-item bottom navigation with Search active.

## Functional behavior

The search input must search actual backend data.

Support the existing global search contract across:

- Product names.
- Service names.
- Seller/showroom names.
- Descriptions.
- Niche.
- Category.
- Subcategory.
- Location.
- Supported structured attributes.

Use the existing indexed search RPC and database contract. Do not replace it with client-side filtering or a simple `ILIKE` query.

Search behavior:

- Debounced input.
- Loading indication.
- Search suggestions where supported.
- Clear search.
- Search history only if the backend supports it.
- Correct empty state.
- Error state with retry.
- Pagination or infinite loading.
- Stable sorting.
- Filter persistence while navigating where appropriate.

Selecting All, Products, Services or Sellers must change the actual search scope.

Selecting a category circle must filter results.

Filters must update the real query, not just change their selected appearance.

The product result card must reuse the same component used on the feed.

Tapping a product opens its real detail page.

Tapping a seller opens the correct public showroom.

Tapping a service opens the appropriate service/provider page.

---

# 7. CART PAGE — MULTI-SELLER CHECKOUT ARCHITECTURE

This requirement is critical.

The supplied Cart screenshot shows the intended structure.

Open Markets is a multi-vendor marketplace.

One buyer may add products from multiple independent sellers to one cart.

The cart must group the products by their actual seller identity.

Example:

**Seller A — Luxe Interiors**
- Sofa.
- Center table.
- Floor lamp.
- Seller A subtotal.
- Seller A WhatsApp checkout button.

**Seller B — TechHub Africa**
- Phone.
- Earbuds.
- Seller B subtotal.
- Seller B WhatsApp checkout button.

**Seller C — HomeStyle Pro**
- Furniture.
- Seller C subtotal.
- Seller C WhatsApp checkout button.

These are illustrative examples only. Real cart groups come from actual seller relationships.

## Mandatory seller grouping

Every seller group must have:

- Seller logo/avatar.
- Seller name.
- Verification badge where applicable.
- Seller location where available.
- Number of products.
- Each selected product.
- Product image.
- Product name.
- Unit price and currency.
- Quantity control.
- Remove control.
- Seller-specific subtotal.
- Seller-specific WhatsApp checkout button.

## WhatsApp button

The button must visually resemble the authentic WhatsApp action:

- Green background.
- White WhatsApp logo.
- White text.
- Rounded shape.
- Clear seller identity in the label.

Example:

`Chat on WhatsApp with Luxe Interiors`

Every seller group gets its own separate WhatsApp button.

The WhatsApp button must use that seller's own verified/contact-approved WhatsApp number from the backend.

It must never use Open Markets' central number.

It must never accidentally direct the buyer to another seller.

## Checkout behavior

Clicking a seller's WhatsApp button must:

1. Collect only the products in that seller's cart group.
2. Include product names.
3. Include quantities.
4. Include unit prices.
5. Include the relevant currency.
6. Calculate the seller-specific subtotal.
7. Generate a clear WhatsApp message.
8. Open the correct seller's WhatsApp conversation.

The message must identify the buyer's requested items clearly.

The cart must not combine multiple sellers into one WhatsApp checkout.

Each seller's group is an independent checkout handoff.

## Quantity and persistence

- Increment quantity.
- Decrement quantity.
- Prevent invalid quantities.
- Remove an item.
- Clear cart with confirmation.
- Persist cart changes.
- Recalculate seller subtotal immediately.
- Handle unavailable/unpublished products.
- Handle changed prices safely.
- Preserve currency information.

Do not invent a central payment gateway.

Do not build escrow, wallet, stored-value or electronic-money features.

The initial checkout model is seller-specific WhatsApp handoff.

---

# 8. PROFILE / SHOWROOM — FACEBOOK-STYLE STRUCTURE

The supplied Facebook-style profile image is the authority for the profile architecture.

The supplied Search/Cart/Profile image is the authority for the marketplace brand styling and showroom grid appearance.

Combine them correctly.

The public showroom must not look like the existing generic dark seller-information card.

It must become a real visual profile and commercial showroom.

## Exact structure

### A. Top header

- Open Markets brand/navigation.
- Appropriate back navigation.
- Share control where supported.
- Three-line menu at the top-right.

The three-line menu is the owner/visitor menu entry point.

### B. Cover image

A large landscape cover image spans the top of the showroom.

This is the background/cover image.

It belongs to the seller identity.

It must be editable by the owner using the existing media infrastructure.

### C. Overlapping profile image

A circular profile/logo/avatar image overlaps the bottom area of the cover image.

It must be visually prominent.

The owner can change it.

For a business showroom, use its brand logo or identity image.

For an individual seller, allow a personal profile image.

### D. Identity information

Below the cover/avatar area, display:

- Seller/showroom name.
- Verification indicator when actually verified.
- Seller handle/slug where supported.
- Location.
- Followers/following only if backed by actual data.
- Product count based on published listings.
- Description.

Do not invent follower counts, review counts or verification status.

### E. Seller attributes

After the description, display the seller's relevant attributes.

These are fixed profile information, not moving category carousels.

Examples include:

- Niche.
- Seller vertical.
- Seller type (individual or business).
- Location.
- Business/service attributes.
- Available contact information.
- Relevant profile metadata.

Only display fields that exist and are appropriate for public visibility.

Attributes must be visually grouped and readable.

They must not imitate the feed's animated product/service category circles.

### F. Owner actions

For the showroom owner:

- Edit Profile.
- Add Product, replacing Facebook's Add to Story.
- Owner menu through the three-line control.

The Add Product button must navigate to the actual product-creation flow.

Edit Profile must open the real profile editor.

For visitors:

- Do not show owner-only editing controls.
- Show appropriate contact/follow/save/share actions based on existing functionality.

### G. Divider and showroom grid

After the action buttons, insert the horizontal divider.

Immediately below that divider begins the showroom content grid.

The grid is the same shared product-card design used on the marketplace feed.

It must contain only the seller's actual published products.

The grid must support:

- Product image.
- Product name.
- Price/currency.
- Saved interaction.
- Product detail navigation.

Do not insert a large unrelated dashboard card between the profile actions and the showroom grid.

## Profile content tabs

Provide tabs appropriate to the seller's vertical.

Product showroom:
- Products.
- About.
- Reviews, only if supported.

Service provider:
- Services.
- Portfolio.
- About.
- Reviews, only if supported.

Use real backend data.

---

# 9. SERVICE PROVIDER PROFILE

Service providers are a separate seller vertical.

Do not force them into a product seller's showroom model.

However, preserve the same recognizable profile identity structure:

- Cover image.
- Overlapping profile image.
- Provider name.
- Verification status.
- Location.
- Description.
- Provider attributes.
- Owner editing actions.
- Portfolio and service content.

## Dynamic portfolio

The provider portfolio supports:

- Images.
- Videos.
- Work descriptions.
- Starting prices where applicable.
- Dynamic ordering.

Portfolio layout:

- Images occupy one grid cell.
- Videos span two columns/full width.
- Layout adapts responsively.
- Media opens into an appropriate viewer.
- Owner can upload, edit, reorder and remove their own work.

Use Cloudinary for media binaries.

## Service conversion

A service provider must support both:

1. Booking/request functionality.
2. WhatsApp enquiry.

Do not implement WhatsApp as the only service interaction.

Booking/request must connect to the existing service and booking backend.

If any booking lifecycle functionality is missing, implement it or clearly flag the exact missing contract.

---

# 10. PRODUCT DETAIL PAGE

Build the product detail route as a real commercial listing page.

Required:

- Main image.
- Additional product images.
- Installation images where applicable.
- Product name.
- Price and currency.
- Location.
- Description.
- Specifications.
- Relevant attributes.
- Seller identity.
- Seller verification status where supported.
- Save/favourite control.
- Add-to-cart action.
- Seller WhatsApp contact.
- Related products.

Related products must satisfy BOTH conditions:

1. Same seller.
2. Same manually assigned product family.

Never infer product families from title similarity.

Do not show arbitrary marketplace recommendations as if they are the seller's related products.

All displayed data must come from the actual listing and seller records.

---

# 11. CREATE / ADD PRODUCT — MIDDLE NAVIGATION BUTTON

The central plus button is the creation entry point.

It must not be decorative.

Tapping it opens the actual create flow.

The system must respect the user's seller identity and vertical.

Product seller:
- Create product.
- Upload product images.
- Upload installation images where applicable.
- Choose taxonomy.
- Complete dynamic attributes.
- Assign product family manually.
- Enter price/currency/unit.
- Save draft.
- Preview.
- Publish.

Service provider:
- Create service.
- Add service description.
- Add portfolio images/videos.
- Add starting price where applicable.
- Configure booking/request information.
- Publish.

Use existing server-side authorization and entitlements.

Never rely on UI visibility alone to enforce permissions.

---

# 12. AUTHENTICATION AND SELLER OWNERSHIP

All UI must respect the existing authentication system.

Preserve the agreed access model:

- Guests can browse.
- Account holders can use the appropriate buyer/seller functionality.
- Seller onboarding establishes seller identity.
- One seller identity belongs to one commercial vertical: PRODUCT or SERVICE.
- Seller niche is locked after onboarding unless an authorized administrative process changes it.
- Individual and business showroom identities are both supported.

Owner controls must be determined from authenticated backend ownership, not a client-provided seller ID.

Visitors must never receive owner editing permissions simply because a page is opened with an owner-style URL.

---

# 13. CLOUDINARY AND MEDIA CONNECTIONS

Use the existing Cloudinary architecture.

Do not create a parallel upload system.

Media binaries should be hosted by Cloudinary.

Supabase stores media metadata and relationships.

Connect Cloudinary to:

- Product primary images.
- Additional product images.
- Installation images.
- Seller cover images.
- Seller profile/avatar images.
- Service portfolio images.
- Service portfolio videos.

Use the existing signed upload and verification functions.

Respect:

- Authentication.
- Ownership.
- Resource type.
- File-size limits.
- Allowed formats.
- Private/draft media.
- Published media delivery rules.
- Safe deletion and reference integrity.

Never expose Cloudinary API secrets in browser code.

Do not silently fall back to Supabase Storage for new uploads.

If a required credential is missing, flag the exact configuration requirement.

---

# 14. ADMIN COMMAND CENTER

The Admin Command Center must exist as a real route and page panel.

It is a privileged management environment, not a public marketplace page.

Build its initial UI foundation with:

- Admin overview.
- Seller management.
- Listing moderation.
- Taxonomy management.
- Category/subcategory management.
- Dynamic attribute management.
- Product-family management.
- Verification review.
- Plan/entitlement management.
- Audit history.
- Administrative settings.

All administrative actions require server-side role verification.

Do not use client-side hiding as the security boundary.

If the current backend does not support a particular administrative action, identify the missing RPC/table/policy and implement the safe backend addition where possible.

Do not invent payment processing.

Plan information and entitlement management are allowed; payment gateway integration is outside this milestone.

---

# 15. FUNCTIONALITY CONTRACT

Every visible control must have a defined behavior.

No dead buttons.

No fake links.

No decorative controls pretending to be functional.

Examples:

| Control | Expected behavior |
|---|---|
| Brand logo | Navigate to feed |
| Notification | Open notifications |
| Three-line menu | Open relevant navigation/actions |
| Category circle | Apply category selection |
| Search input | Query backend |
| Filter | Update real results |
| Product card | Open correct product detail |
| Seller name/avatar | Open correct showroom |
| Save icon | Persist saved state |
| Add to cart | Persist cart item |
| Quantity control | Update cart quantity |
| Seller WhatsApp | Open that seller's WhatsApp checkout |
| Edit Profile | Open owner profile editor |
| Add Product | Open product creation |
| Create plus | Open creation selector |
| Booking action | Create real booking/request |
| Publish | Persist listing publication |
| Admin action | Execute authorized operation |

For every asynchronous action, provide:

- Loading state.
- Success feedback.
- Failure feedback.
- Retry where appropriate.
- Correct persisted state after refresh.

Do not show success before the backend confirms the operation.

---

# 16. DATA AND BACKEND INTEGRATION RULES

Use the existing Open Markets Supabase project and existing backend.

Do not create a new Supabase project.

Do not duplicate existing tables or migrations.

Do not bypass RLS.

Use typed database contracts and the existing RPC functions.

If an RPC is incomplete, repair it in a backward-compatible way.

Ensure:

- Seller ownership.
- Buyer ownership.
- Published listing visibility.
- Draft privacy.
- Correct seller relationships.
- Correct cart grouping.
- Correct currency display.
- Correct media associations.
- Correct booking ownership.
- Correct administrative privileges.

All UI must work with real data.

If the database is empty, display a proper empty state. Do not fill production with invented sample listings.

---

# 17. IMPLEMENTATION ORDER

Build the full UI foundation in this order.

### PHASE 1 — Application shell and all page panels

- Establish design tokens.
- Establish shared header.
- Establish shared bottom navigation.
- Establish routing.
- Create all 54 route targets.
- Establish shared components.
- Establish authentication-aware layouts.
- Establish global loading/error/empty states.
- Ensure every page can be opened and navigated to.

Do not leave missing routes.

### PHASE 2 — Search

- Exact visual reproduction.
- Search RPC connection.
- Search scope controls.
- Category circles.
- Filters.
- Sorting.
- Result cards.
- Pagination.
- Product/seller/service navigation.

### PHASE 3 — Cart

- Exact visual reproduction.
- Persisted cart.
- Seller grouping.
- Seller-specific subtotals.
- Quantity changes.
- Removal.
- Seller-specific green WhatsApp checkout.
- Correct WhatsApp message construction.

### PHASE 4 — Profile and showroom

- Facebook-style cover and overlapping avatar.
- Seller identity.
- Description.
- Fixed attributes.
- Owner/visitor differences.
- Edit Profile.
- Add Product.
- Product grid.
- Public showroom routes.

### PHASE 5 — Product detail and service provider profiles

- Product detail.
- Related products.
- Service profile.
- Dynamic portfolio.
- Booking/request.
- WhatsApp enquiry.

### PHASE 6 — Create and upload studio

- Product upload.
- Service creation.
- Cloudinary integration.
- Drafts.
- Editing.
- Preview.
- Publication.

### PHASE 7 — Account and Command Center

- Account.
- Notifications.
- Saved items.
- Verification.
- Seller management.
- Admin management panels.

### PHASE 8 — Full integration and certification

Test all routes and their backend connections.

Correct the visual differences.

Resolve actual failures.

Do not claim completion based on a successful build alone.

---

# 18. VISUAL ACCEPTANCE CRITERIA

The supplied images are the visual acceptance authority.

For each of the three newly generated screens:

- Search must match the supplied Search screen.
- Cart must match the supplied multi-seller Cart screen.
- Profile must match the supplied Profile/Showroom screen, combined with the more precise Facebook-style profile structure previously supplied.

For Feed:

- Match the original feed screenshot.
- Apply the explicit removal of both tall section-header strips.
- Retain both category carousels.
- Place them close together.
- Animate product categories right and service categories left.
- Start the product grid immediately beneath them.

Do not reinterpret the design into a generic dashboard.

Do not replace the five-item navigation.

Do not turn the showroom into the existing large dark information card.

Do not substitute generic templates for the supplied layouts.

Visual validation must be performed at mobile viewport sizes first.

Compare actual screenshots with the supplied images and correct layout differences before declaring each screen complete.

---

# 19. ENGINEERING ACCEPTANCE CRITERIA

Before declaring the UI foundation complete:

1. All 54 routes resolve.
2. All major page panels are reachable.
3. No broken navigation.
4. No dead primary controls.
5. No horizontal overflow on mobile.
6. No console-breaking runtime errors.
7. No unresolved TypeScript/build errors.
8. Real database records render correctly.
9. Seller ownership is enforced.
10. Search filters operate against real backend queries.
11. Cart grouping is correct for multiple sellers.
12. Each WhatsApp button resolves the correct seller's number.
13. Profile owner controls are restricted to the owner.
14. Visitors cannot modify seller information.
15. Cloudinary media uploads and delivery use the established architecture.
16. Service booking/request functions correctly.
17. Admin routes are protected by actual server-side authorization.
18. Refreshing a page preserves the expected persisted state.
19. Loading, error and empty states are implemented.
20. Responsive visual comparisons have been completed.

---

# 20. CREDIT AND IMPLEMENTATION MANAGEMENT

Use implementation credits strategically.

- Inspect before changing.
- Reuse existing components.
- Reuse existing database functions.
- Avoid rewriting working backend logic.
- Avoid duplicate architecture.
- Do not repeatedly regenerate plans.
- Do not spend credits on repeated explanations.
- Implement complete vertical slices.
- Batch related code changes.
- Run efficient verification after each meaningful stage.
- Do not spend time generating unnecessary decorative imagery.
- Do not stop halfway through a stage simply to provide a status response.

Work strategically, but do not sacrifice correctness.

If the available execution window or external approval prevents continuation, state exactly what was completed, what remains, and the precise continuation point.

---

# 21. DEPLOYMENT AND ENVIRONMENT RULES

For the existing Anti-Gravity project:

- Use the existing production repository and configuration.
- Do not create an unrelated deployment.
- Do not mistake a preview deployment for production.
- Do not claim production success from a local build.
- Verify the correct Vercel project, branch and environment before deployment.
- Do not expose secrets.
- Do not change unrelated project configurations.

Do not deploy until the UI implementation passes the agreed build and verification checks and the owner has authorized the deployment.

The immediate milestone is implementation and verification, not a succession of failed preview deployments.

---

# 22. REQUIRED COMPLETION REPORT

At the end of this implementation, report:

**A. Page panels**
- All routes created.
- Routes that are functional.
- Routes with genuine backend limitations.

**B. Visual implementation**
- Feed.
- Search.
- Cart.
- Profile/showroom.
- Product detail.
- Service provider.
- Create/upload.
- Admin.

**C. Backend connections**
- Queries.
- RPCs.
- Mutations.
- Cloudinary.
- Authentication.
- Cart.
- WhatsApp.
- Booking.
- Authorization.

**D. Verification**
- Build result.
- Type-check result.
- Test results.
- Mobile viewport results.
- Console errors.
- Known blockers.

**E. Repository**
- Changed files.
- Commit SHA.
- Current branch.
- Migration changes, if any.

**F. Outstanding work**
Only list real remaining issues, with the reason each cannot yet be completed.

Do not describe a page as functional if it is only visually complete.

Do not describe a page as visually complete if it does not match the supplied design.

---

# FINAL DIRECTIVE

Build Open Markets as one connected global marketplace.

The owner has already supplied the visual direction, product requirements, backend architecture and expected behavior.

Do not reinterpret the project.

Do not restart it.

Do not duplicate its foundations.

Do not stop after producing a plan or a set of empty page panels.

Build the complete UI foundation, reproduce the supplied screens as closely as possible, connect every possible function to the existing backend, and clearly flag only those functions that genuinely cannot be completed.

The intended result is an application that looks like the supplied Open Markets designs and behaves like a professional, fully connected marketplace.

**Visual fidelity + complete routes + real functionality + secure backend integration = acceptance.**