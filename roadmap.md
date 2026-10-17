# Open Markets — Roadmap

## Done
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

## Open
- Structured region/city selection — blocked by absent region/city reference records; no invented locations
- Second-account follow/like uniqueness and isolation certification — requires a separate approved test identity
- Service creation/booking UI and real service upload verification — no service seller fixture currently available
- Signed-in non-admin denial of admin pages — needs a second approved test identity (anonymous denial verified)
- Service creation form does not yet capture service attributes (table + validation live)
- Legacy listing image placeholder (pre-Cloudinary media)
