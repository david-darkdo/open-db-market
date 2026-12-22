# Open Markets — Roadmap

## Done
- Customer Service workspace: admin assigns agents with country/region/city coverage; agents get a scoped directory (service providers, product merchants, customers), profile checks, WhatsApp/call templates and contact logs; scope enforced in database functions.
- Search discovery foundation: central SEO head builder (fixed production canonical origin, og/twitter, robots, JSON-LD slot), wired to home/product/showroom/service; homepage redirect removed; robots updated. Open for later: DB sitemaps, structured data content, breadcrumbs, category pages, IndexNow, GSC/Bing, Command Centre.
- Focused subscription display: shared account-scoped activation state, centred configured drawer icon and disabled active plan cards; 20 focused tests passed, signed-out drawer checked. Live activated-account checks unavailable; existing schema/type errors block clean certification.
- Backend foundation: schema, RLS, guards, search RPC, quotas, cart, Cloudinary adapter (migrations 0000–0006 applied)
- UI foundation: feed, search, cart (seller-grouped WhatsApp checkout), showroom, product detail, saved, profile, admin shell
- Admin taxonomy management (niches/categories/subcategories/families/attributes) in Command Center — RLS-enforced
- Showroom: owner Edit Profile + Add Product, clickable location/niche search links, boxed attributes removed
- Light/dark mode toggle (dark default, persisted, no flash)
- Showroom: direct seller Profile/Create navigation, independent avatar/cover uploads, structured profile editor, owner listing menus
- Catalogue: reusable category/subcategory families, dynamic attributes, admin edits/activation and category/attribute uploads; seed families including kitchen sinks/faucets
- Cloudinary: real product/avatar/cover uploads and signed public/owner delivery verified; acceptance product published, typo-searched, then archived
- Discovery/social: fuzzy seller/service directory RPC, separate service search and portfolio display, follow/like relationships and private identity reads

- Command Center: 11 admin pages; product/service architecture with family-scoped attributes and 8 field types; plan builder with DB-enforced limits (products, services, images, videos); listing moderation; accounts/plan assignment; verification review; analytics; activity trail; settings
- Recommendations (separate from same-seller/family related products) on product detail

- Spec 2: email code verification screen, 4-step seller onboarding (identity/mode/niche/profile), image editor (crop/zoom/rotate/flip) for avatar/cover, guided 6-step product upload with inline errors, photo reorder/primary, structured locations with device-location nearest city (NG/CN/GH/KE/US/GB reference cities), showroom category/subcategory filters with incremental loading, seller identity on cards, fixed All Products/All Services belts, search Load more

## Open
- PPC product visuals: linked GitHub main has no tuner or PPC persistence (latest SQL 0096). The accessible cloudflare-migration branch contains the tuner and SQL through 0126; full selected-tier persistence/payload/cache correction needs that source integrated by the owner. Legacy subscription decorations have been removed from main's shared product card and product feed enrichment; production is not verified.
- Customer Service operations: production rollout — apply the customer service migration to the production database as step 0060, then deploy the Worker (not possible from this workspace).
- Drag-and-drop uploads: reusable accessible target for product, service and showroom media; preserve helpers, editing and safeguards; test failure recovery and interactions.
- Verification code inside the email requires a custom email domain (auth email template must include the code)
- Service listing studio (service providers can onboard but not yet create services)
- Second-account follow/like uniqueness and isolation certification — requires a separate approved test identity
- Service creation/booking UI and real service upload verification — no service seller fixture currently available
- Signed-in non-admin denial of admin pages — needs a second approved test identity (anonymous denial verified)
- Service creation form does not yet capture service attributes (table + validation live)
- Legacy listing image placeholder (pre-Cloudinary media)
