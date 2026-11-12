-- Migration: 0043_catalogue_completion_and_video_entitlement.sql
-- Description: Complete Fashion & Apparel + Electronics & Gadgets catalogue, 6-attribute specification engine, and subscription-based video entitlement overload.

-- =========================================================================
-- WORKSTREAM B: SUBSCRIPTION VIDEO ENTITLEMENT COMPATIBILITY
-- =========================================================================

DROP FUNCTION IF EXISTS public.seller_entitlement(uuid, text);

CREATE OR REPLACE FUNCTION public.seller_entitlement(_seller uuid DEFAULT NULL, _key text DEFAULT NULL, _seller_id uuid DEFAULT NULL)
RETURNS integer
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = COALESCE(_seller, _seller_id) AND status = 'active'
    ) THEN 0
    ELSE coalesce(
      (
        SELECT e.int_value
        FROM public.seller_subscriptions ss
        JOIN public.sellers s ON s.id = ss.seller_id
        JOIN public.plans p ON p.id = ss.plan_id AND p.is_active AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE ss.seller_id = COALESCE(_seller, _seller_id)
          AND ss.status = 'active'
          AND ss.starts_at <= now()
          AND ss.expires_at > now()
        ORDER BY ss.starts_at DESC, ss.created_at DESC
        LIMIT 1
      ),
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.id = s.plan_id AND p.is_active AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
          AND NOT EXISTS (SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id = COALESCE(_seller, _seller_id))
      ),
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.is_default AND p.is_active AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
          AND NOT EXISTS (SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id = COALESCE(_seller, _seller_id))
      ),
      0
    )
  END;
$function$;

COMMENT ON FUNCTION public.seller_entitlement(uuid, text, uuid) IS 'Authoritative seller entitlement resolution with dual parameter support (_seller and _seller_id)';

-- =========================================================================
-- WORKSTREAM A: CATEGORY RENAME & UNIFICATION (CLOTHING -> KIDS, BABY & UNISEX)
-- =========================================================================

UPDATE categories
SET name = 'Kids, Baby & Unisex Apparel',
    updated_at = now()
WHERE id = 'c2efddb5-b57a-475f-b21d-8cf410d85761' AND slug = 'clothing';

UPDATE categories
SET name = 'Men''s Clothing & Native Wear',
    updated_at = now()
WHERE id = 'd38fcadd-014f-4e3a-9fc2-65e432d6f325' AND slug = 'mens-clothing';

UPDATE categories
SET name = 'Women''s Clothing & Ready-to-Wear',
    updated_at = now()
WHERE id = '9d5353ae-e158-4d30-b1d7-d03761530165' AND slug = 'womens-clothing';

UPDATE categories
SET name = 'Fabrics & Textiles',
    updated_at = now()
WHERE id = '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0' AND slug = 'fabrics';

-- =========================================================================
-- WORKSTREAM A: INSERT MISSING SUBCATEGORIES
-- =========================================================================

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'baby-clothing', 'Baby & Infant Clothing (0-24m)', 1, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('bda3db69-4bbc-4402-a803-10df3dd872d1', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'boys-clothing', 'Boys'' Fashion & School Wear', 2, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('214cd858-0102-4af2-a24e-2ce70534e88f', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'girls-clothing', 'Girls'' Fashion & Dresses', 3, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'unisex-apparel', 'Unisex Casual & Streetwear', 4, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('c8489b17-896e-4e4d-a189-79368838a7f2', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'mens-hoodies-jackets', 'Hoodies, Sweatshirts & Outerwear', 5, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('2cc925e9-3c13-4204-aadb-b549c1438173', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'mens-traditional-accessories', 'Men''s Traditional Caps & Accessories', 6, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('b11c74c6-257e-485b-a2f1-971cdd4f64eb', '9d5353ae-e158-4d30-b1d7-d03761530165', 'abayas-modest', 'Abayas, Hijabs & Modest Fashion', 5, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('e95d2cba-c6f1-4c9e-acaa-913c372599e5', '9d5353ae-e158-4d30-b1d7-d03761530165', 'bridal-occasion', 'Bridal & Traditional Occasion Wear', 6, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('bd424986-0cdc-43e9-a8e5-d82ae6a346da', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'aso-oke-adire', 'Aso-Oke, Adire & Hand-Woven Textiles', 5, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('880e5ef9-3f18-4423-a051-411246b30f66', '34537d33-af4e-4193-b340-55836cd3e5ea', 'backpacks-school-bags', 'Backpacks & School Bags', 4, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('b7efc64e-53f5-4160-af0a-76d3d728f792', '34537d33-af4e-4193-b340-55836cd3e5ea', 'belts-small-leather', 'Leather Belts & Small Leather Goods', 5, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO subcategories (id, category_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('275a360f-1c39-4625-aa70-7f0ba7a0ddee', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'fashion-jewelry-accessories', 'Fashion Jewelry, Sunglasses & Accessories', 4, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

-- =========================================================================
-- WORKSTREAM A: INSERT FASHION CATALOGUE FAMILIES
-- =========================================================================

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'baby-rompers-onesies', 'Baby Rompers & Onesies', 1, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('abbcfc9c-92a3-41f5-ae62-6f2034829908', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'baby-sets-outfits', 'Baby Two-Piece Sets & Outfits', 2, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'boys-shirts-trousers', 'Boys'' Shirts, Polos & Trousers', 3, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('dad3a106-623a-41db-a1c8-a1041691dd2f', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'boys-native-senator', 'Boys'' Traditional Senator & Native Wear', 4, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'girls-casual-party-dresses', 'Girls'' Casual & Party Dresses', 5, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'girls-traditional-native', 'Girls'' Traditional & Native Outfits', 6, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('fc1f3b30-450c-4753-acca-eea147d41bfa', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'unisex-graphic-tees', 'Unisex Graphic T-Shirts & Oversized Tees', 7, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('2e88d29e-a224-4894-a868-af2248cefe62', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'unisex-hoodies-sweatshirts', 'Unisex Hoodies & Crewneck Sweatshirts', 8, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('7eb2256b-b12e-4e58-aa7f-232f672e34db', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'unisex-tracksuits-joggers', 'Unisex Tracksuits & Jogger Pants', 9, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('b50ee433-5429-4492-a3ff-efd0413ec65c', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'agbada-sets', 'Grand Agbada 3-Piece & 4-Piece Sets', 10, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('b8639f79-9e7a-470c-a13a-974e92178f68', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'senator-suits', 'Senator Wear & Tailored Native Suits', 11, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('6b5f915e-9852-410a-ade7-1a6e157a0762', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'kaftan-sets', 'Casual & Formal Kaftan Sets', 12, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('062c2986-d96c-4e37-a86e-2544ceee5b39', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', 'two-piece-suits', 'Men''s 2-Piece Corporate Suits', 13, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('038dcd26-201d-4b3e-a007-5b44d6ac3918', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', 'formal-dress-shirts', 'Formal Long-Sleeve Dress Shirts', 14, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('85d66187-e419-41ef-a26b-bf7ff9407ae3', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', 'ankara-rtw-dresses', 'Ready-to-Wear Ankara Dresses', 15, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('0e728e4c-1687-4301-a913-e6d06fad9aba', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', 'ball-gowns-evening-wear', 'Floor-Length Evening & Ball Gowns', 16, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'luxury-dubai-abayas', 'Luxury Dubai Abayas & Kimonos', 17, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('66ee05b3-7992-41c7-ae42-bf3079b961ba', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', 'ankara-wax-fabrics', 'Premium Ankara Wax Prints (6 Yards)', 18, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('0572544c-41f0-4b8f-a1a8-666dd61677ee', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', 'swiss-voile-dry-lace', 'Swiss Voile Dry Lace & Cotton Lace (5 Yards)', 19, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('a35b72b3-84ba-40f3-ac55-2dad808be64b', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'oxfords-derbies-monkstraps', 'Men''s Formal Dress Shoes (Oxford, Derby, Monk Strap)', 20, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('e11d0cc3-6363-41fe-af26-364729575c18', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'lifestyle-athletic-sneakers', 'Low-Top & High-Top Lifestyle Sneakers', 21, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('630d4e93-c4b8-4069-a265-bb01d4c6eb10', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', 'leather-totes-shoulder-bags', 'Leather Tote Bags & Shoulder Bags', 22, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('7a56558a-ecd8-4de3-aca4-63ce01824fa9', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', 'hardside-spinner-suitcases', 'Hardside Polycarbonate Spinner Suitcases', 23, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('8f224b9e-6ca2-47d5-a338-a64415c55112', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', 'mens-luxury-watches', 'Men''s Automatic & Chronograph Luxury Watches', 24, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('9b20473a-e539-4392-a8f2-f582830ccf9c', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', 'benin-edo-coral-crowns', 'Authentic Benin/Edo Royal Coral Beads & Crowns', 25, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', 'blazers-sport-coats', 'Tailored Blazers & Sport Coats', 26, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', 'casual-button-down-shirts', 'Casual Short-Sleeve & Floral Shirts', 27, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'mens-chinos-khakis', 'Men''s Chino Trousers & Khakis', 28, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('a232dc1d-b950-4881-ab0e-82e38f04baec', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'mens-denim-jeans', 'Men''s Denim Jeans', 29, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', 'mens-fleece-hoodies', 'Fleece Pullover & Zip Hoodies', 30, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('3486afde-5215-428c-aa95-2155cffadb3e', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', 'traditional-fila-caps', 'Traditional Fila & Aso-Oke Caps', 31, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('3796cb27-584e-4855-abf6-f9b143d6cf60', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', 'ankara-jumpsuits-playsuits', 'Ankara Jumpsuits & Playsuits', 32, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('ec7c2861-b0fd-429f-af6c-87a27fce78f2', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'womens-office-blouses', 'Corporate Work Blouses & Silk Shirts', 33, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('beb367d8-a83d-442c-ac54-e7d611558ffb', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'traditional-wedding-attire', 'Traditional Wedding Attire & George Outfits', 34, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('d0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'italian-cashmere-suiting', 'Super 150s-180s Wool & Cashmere Suiting', 35, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('e85ba141-2541-418b-abf5-45096e7cdade', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'handwoven-aso-oke', 'Complete Aso-Oke Sets (Gele + Ipele + Fila)', 36, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('d8f98903-0bf0-42c2-af23-22949f1cff87', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'mens-leather-loafers', 'Men''s Penny & Tassel Loafers', 37, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'womens-stiletto-block-heels', 'Women''s Stiletto & Block Heels', 38, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('6cd1147a-888c-4e80-afbe-9710d46200c4', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', 'northerner-half-shoes', 'Handcrafted Northern Half-Shoes & Babouche', 39, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('e6c2b1f6-0764-49ee-a92a-392dd5021957', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'leather-briefcases-laptop-bags', 'Executive Leather Briefcases & Laptop Bags', 40, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('ed604227-3e93-47bd-aa8f-fe79b910799a', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'mens-dress-casual-belts', 'Men''s Genuine Leather Dress & Reversible Belts', 41, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('a3fce77f-521b-4723-a9e1-82257ca0853b', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'gold-necklaces-pendants', '18K/24K Gold Necklaces, Chains & Pendants', 42, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

INSERT INTO catalogue_families (id, category_id, subcategory_id, slug, name, sort_order, is_active, created_at, updated_at)
VALUES ('4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', 'designer-sunglasses', 'Designer Polarized Sunglasses', 43, true, now(), now())
ON CONFLICT (category_id, slug) DO UPDATE
SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true, updated_at = now();

-- =========================================================================
-- WORKSTREAM A: INSERT FASHION ATTRIBUTES (EXACTLY 6 PER FAMILY)
-- =========================================================================

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dc3f75ea-2b25-4501-a71e-23419eba254b', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', '09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'fsh_bby_material', 'Material Composition', 'select'::attr_type, true, true, true, 1, ARRAY['100% Organic Cotton', 'Combed Cotton Blend', 'Bamboo Viscose', 'Fleece / Velour']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fd77d97f-c996-4854-a4ad-03e3d26fb6dc', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', '09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'fsh_bby_age', 'Age Group / Size', 'select'::attr_type, true, true, true, 2, ARRAY['0-3 Months', '3-6 Months', '6-9 Months', '9-12 Months', '12-18 Months', '18-24 Months']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2975ec5f-8152-4c48-a328-a788d1e20956', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', '09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'fsh_bby_closure', 'Closure Type', 'select'::attr_type, true, true, true, 3, ARRAY['Snap Buttons', 'Zipper Front', 'Envelope Neckline', 'Button Front']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('befd5dfc-19cc-4ce9-af0f-c419880e7f3e', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', '09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'fsh_bby_sleeve', 'Sleeve Length', 'select'::attr_type, false, true, true, 4, ARRAY['Short Sleeve', 'Long Sleeve', 'Sleeveless', 'Footed Long Sleeve']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c09f365a-67e1-4349-adaf-af376603900e', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', '09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'fsh_bby_color', 'Primary Colour', 'select'::attr_type, true, true, true, 5, ARRAY['White / Neutral', 'Pastel Blue', 'Soft Pink', 'Yellow', 'Multi-color Pack', 'Mint Green']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5ff1dcd2-18ba-457e-a6d4-adee7c76d41f', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', '09be1ba3-3ca7-41bc-a3fb-99c94fc71a4d', 'fsh_bby_pack', 'Pack Quantity', 'select'::attr_type, false, true, true, 6, ARRAY['Single Piece (1)', 'Pack of 3', 'Pack of 5', 'Gift Set (6+ Pieces)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('11d48ce5-b850-46ab-a6e6-39ce291b92f6', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'abbcfc9c-92a3-41f5-ae62-6f2034829908', 'fsh_bbyset_material', 'Fabric / Material', 'select'::attr_type, true, true, true, 1, ARRAY['Pure Cotton', 'Cotton-Linen Blend', 'Soft Knit Cotton', 'Velvet / Fleece']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('408fa30e-b78f-4803-ae60-347383a1ea66', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'abbcfc9c-92a3-41f5-ae62-6f2034829908', 'fsh_bbyset_age', 'Baby Size (Months)', 'select'::attr_type, true, true, true, 2, ARRAY['0-3 Months', '3-6 Months', '6-12 Months', '12-18 Months', '18-24 Months']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bec85527-5558-48dd-a3a5-24bb744e0645', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'abbcfc9c-92a3-41f5-ae62-6f2034829908', 'fsh_bbyset_pieces', 'Pieces Included', 'select'::attr_type, true, true, true, 3, ARRAY['2-Piece (Top + Shorts/Pants)', '3-Piece (Top + Pants + Cap)', '4-Piece Gift Set']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f8663b34-744a-4883-a9c0-7935a8e6e94a', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'abbcfc9c-92a3-41f5-ae62-6f2034829908', 'fsh_bbyset_gender', 'Gender Intended', 'select'::attr_type, true, true, true, 4, ARRAY['Baby Boy', 'Baby Girl', 'Unisex Neutral']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1c96e282-f3b7-4065-a8da-c374ff95fc14', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'abbcfc9c-92a3-41f5-ae62-6f2034829908', 'fsh_bbyset_color', 'Colour Palette', 'select'::attr_type, true, true, true, 5, ARRAY['Blue / Navy', 'Pink / Peach', 'Beige / Cream', 'Grey / White', 'Vibrant Print']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ecabfabd-848f-4adb-a7a6-1168e7794105', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '2bc93e1c-64ba-439c-ad6c-fefa845f95dd', 'abbcfc9c-92a3-41f5-ae62-6f2034829908', 'fsh_bbyset_occasion', 'Occasion', 'select'::attr_type, false, true, true, 6, ARRAY['Casual Daily Wear', 'Church / Dedication', 'Photoshoot / Birthday', 'Gifting']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f0b7a3e4-1a81-46b9-acc7-31427efeddb9', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'fsh_boy_age', 'Age / Size (Years)', 'select'::attr_type, true, true, true, 1, ARRAY['2-3 Years', '4-5 Years', '6-7 Years', '8-9 Years', '10-11 Years', '12-14 Years', '15-16 Years']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3eff19c5-8baf-455c-a0ec-4633deaf0bb5', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'fsh_boy_type', 'Garment Type', 'select'::attr_type, true, true, true, 2, ARRAY['Collared Polo Shirt', 'Button-Down Dress Shirt', 'Chino Pants', 'Denim Jeans', 'Cargo Shorts']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5f288f5c-6ffa-42cc-aa51-ebb864268cc8', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'fsh_boy_fabric', 'Fabric / Texture', 'select'::attr_type, true, true, true, 3, ARRAY['100% Cotton', 'Cotton Pique', 'Denim Twill', 'Cotton-Spandex Stretch']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c1116f8a-706b-4371-a043-37ff12e13a7d', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'fsh_boy_fit', 'Fit Type', 'select'::attr_type, false, true, true, 4, ARRAY['Regular Fit', 'Slim Fit', 'Relaxed Fit', 'Adjustable Waist']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8bc18393-ac42-4151-a062-6a817a761317', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'fsh_boy_color', 'Primary Colour', 'select'::attr_type, true, true, true, 5, ARRAY['White', 'Navy Blue', 'Black', 'Khaki / Beige', 'Red / Burgundy', 'Sky Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f87b8a6b-5a8b-4c79-a0f0-980accbcf5bc', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'fb4d585f-d359-4344-ace7-c8c0b44a6a8a', 'fsh_boy_sleeve', 'Sleeve Length', 'select'::attr_type, false, true, true, 6, ARRAY['Short Sleeve', 'Long Sleeve', 'Roll-up Sleeve', 'N/A (Trousers/Shorts)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('100f5598-894b-48c1-a387-edba53b4ca43', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'dad3a106-623a-41db-a1c8-a1041691dd2f', 'fsh_bnat_age', 'Boy Size / Age', 'select'::attr_type, true, true, true, 1, ARRAY['2-3 Years', '4-5 Years', '6-7 Years', '8-9 Years', '10-12 Years', '13-15 Years']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('de4051cf-1257-418c-a12b-1b6bcb27650c', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'dad3a106-623a-41db-a1c8-a1041691dd2f', 'fsh_bnat_style', 'Native Style', 'select'::attr_type, true, true, true, 2, ARRAY['Senator Suit (Top + Trousers)', 'Mini Agbada 3-Piece Set', 'Kaftan Set', 'Dashiki Native Wear']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5c7aabd3-3373-46fd-a5ca-259d73605cba', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'dad3a106-623a-41db-a1c8-a1041691dd2f', 'fsh_bnat_fabric', 'Fabric Material', 'select'::attr_type, true, true, true, 3, ARRAY['Italian Cashmere / Wool', 'High-Grade Cotton', 'Brocade / Jacquard', 'Polyester Suiting']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a8368d54-d288-463d-a621-9187203f3a9e', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'dad3a106-623a-41db-a1c8-a1041691dd2f', 'fsh_bnat_embroidery', 'Embroidery Work', 'select'::attr_type, false, true, true, 4, ARRAY['Chest Embroidery Detailing', 'Neckline & Pocket Stitching', 'Minimalist Plain Finish', 'Full Ornate Stitching']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('da9c9a01-4fd9-4b9e-aa48-92336dbc0f5a', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'dad3a106-623a-41db-a1c8-a1041691dd2f', 'fsh_bnat_color', 'Native Colour', 'select'::attr_type, true, true, true, 5, ARRAY['White', 'Royal Blue', 'Wine / Burgundy', 'Black', 'Emerald Green', 'Mustard / Gold']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('22834a31-51fa-405f-ac9a-25835b1b470f', 'c2efddb5-b57a-475f-b21d-8cf410d85761', 'bda3db69-4bbc-4402-a803-10df3dd872d1', 'dad3a106-623a-41db-a1c8-a1041691dd2f', 'fsh_bnat_fila', 'Includes Matching Cap (Fila)', 'boolean'::attr_type, false, true, true, 6, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a23aa939-cc43-427c-a560-fbbc73599b77', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'fsh_gdrs_age', 'Girls Size / Age', 'select'::attr_type, true, true, true, 1, ARRAY['2-3 Years', '4-5 Years', '6-7 Years', '8-9 Years', '10-11 Years', '12-14 Years']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c3980c71-b9cf-409e-a6a9-c78d500f451f', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'fsh_gdrs_style', 'Dress Style', 'select'::attr_type, true, true, true, 2, ARRAY['Ball Gown / Tulle Princess Dress', 'A-Line Casual Frock', 'Floral Tiered Sundress', 'Pleated Birthday Dress']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6294a997-cd29-4149-a2ea-8c7c86b6e96e', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'fsh_gdrs_material', 'Fabric / Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tulle & Satin', '100% Breathable Cotton', 'Chiffon & Organza', 'Lace Overlay with Cotton Lining']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c9e9874f-d7fd-43ba-a3ba-304efcbdd740', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'fsh_gdrs_length', 'Dress Length', 'select'::attr_type, false, true, true, 4, ARRAY['Knee Length', 'Tea / Mid-Calf Length', 'Floor / Ankle Length', 'Above Knee']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7e2a715d-81e7-4a4b-a188-3ad4b4a49eae', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'fsh_gdrs_color', 'Primary Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Pink / Blush', 'White / Ivory', 'Peach / Coral', 'Red', 'Sky Blue', 'Lilac / Purple']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2516618b-4109-451d-a377-2ca829d1419b', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'bc13fa0f-9a07-46fb-a55a-e9540227a4bf', 'fsh_gdrs_closure', 'Back Closure', 'select'::attr_type, false, true, true, 6, ARRAY['Concealed Back Zipper', 'Tie-Back Sash with Zipper', 'Button Back', 'Elastic Smocking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('09919ef6-b69e-4137-ac9a-13a43a45fb8f', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'fsh_gnat_age', 'Size / Age', 'select'::attr_type, true, true, true, 1, ARRAY['2-3 Years', '4-5 Years', '6-7 Years', '8-9 Years', '10-12 Years', '13-15 Years']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8863e22e-96d8-4fc6-a838-82db49a21421', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'fsh_gnat_style', 'Traditional Style', 'select'::attr_type, true, true, true, 2, ARRAY['Ankara Flared Dress', 'Iro & Buba Lace Set', 'Peplum Top & Flared Skirt', 'Ankara Jumpsuit / Dungarees']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('65d82cbc-cc14-4d2a-a802-ee9ee5e246be', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'fsh_gnat_fabric', 'Textile Type', 'select'::attr_type, true, true, true, 3, ARRAY['100% Real Cotton Ankara', 'Cord Lace / French Net', 'George Wrapper Fabric', 'Adire Silk / Cotton']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3348dd9f-53b9-40a4-a061-0f28e83ae763', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'fsh_gnat_color', 'Dominant Colours', 'select'::attr_type, true, true, true, 4, ARRAY['Multi-color Ankara Print', 'Gold & White Lace', 'Royal Blue / Turquoise', 'Wine / Burgundy', 'Pink & Purple']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3d40afed-c7a2-4eae-ac4a-17217f9c0ba6', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'fsh_gnat_headwrap', 'Includes Matching Headband/Gele', 'boolean'::attr_type, false, true, true, 5, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ec6bcfa4-0501-4e09-ad6c-df5557ab5e70', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '214cd858-0102-4af2-a24e-2ce70534e88f', 'c3e4abf5-0707-4c81-ab4e-df9d80fae398', 'fsh_gnat_lining', 'Inner Lining', 'select'::attr_type, false, true, true, 6, ARRAY['Full Soft Cotton Lining', 'Satin Lining', 'Unlined Breathable']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3d377fec-472c-490d-a83d-55b3fe3945b3', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'fc1f3b30-450c-4753-acca-eea147d41bfa', 'fsh_utsh_size', 'Available Sizes', 'select'::attr_type, true, true, true, 1, ARRAY['Small (S)', 'Medium (M)', 'Large (L)', 'Extra Large (XL)', '2XL', 'Oversized Free Size']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('65ab7b57-d4dd-4fa8-a2c1-f7427cae2629', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'fc1f3b30-450c-4753-acca-eea147d41bfa', 'fsh_utsh_fit', 'Fit Silhouette', 'select'::attr_type, true, true, true, 2, ARRAY['Oversized Drop-Shoulder', 'Standard Regular Fit', 'Boxy Streetwear Fit', 'Slim Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d51fd1ec-3199-4d1b-a8e7-107b3f8429e5', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'fc1f3b30-450c-4753-acca-eea147d41bfa', 'fsh_utsh_weight', 'Cotton Fabric Weight', 'select'::attr_type, false, true, true, 3, ARRAY['Heavyweight (220-280 GSM)', 'Medium Weight (180-200 GSM)', 'Lightweight (150-160 GSM)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9373a8a5-82f1-44cc-a09c-1374179f5aae', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'fc1f3b30-450c-4753-acca-eea147d41bfa', 'fsh_utsh_neckline', 'Neckline Style', 'select'::attr_type, false, true, true, 4, ARRAY['Thick Ribbed Crewneck', 'Standard Crewneck', 'V-Neckline']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2f4e8cea-1dbd-4485-ae9f-2f75ef83f379', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'fc1f3b30-450c-4753-acca-eea147d41bfa', 'fsh_utsh_color', 'T-Shirt Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Washed Vintage Black', 'Pure White', 'Charcoal Grey', 'Beige / Sand', 'Forest Green', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8dafefdd-15b6-4f09-a752-c9bdd481e934', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', 'fc1f3b30-450c-4753-acca-eea147d41bfa', 'fsh_utsh_print', 'Graphic / Print Type', 'select'::attr_type, false, true, true, 6, ARRAY['Screen Printed Graphic', 'Puff Print 3D Detailing', 'Direct-to-Garment (DTG)', 'Plain / Blank Essential']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('332b70d4-f017-46bb-a2ce-419a3f8653ea', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '2e88d29e-a224-4894-a868-af2248cefe62', 'fsh_uhod_size', 'Sizes Available', 'select'::attr_type, true, true, true, 1, ARRAY['Small', 'Medium', 'Large', 'XL', 'XXL', '3XL']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1ca15b55-a8fc-4b89-ae9e-7b3efec552d7', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '2e88d29e-a224-4894-a868-af2248cefe62', 'fsh_uhod_style', 'Sweatshirt Style', 'select'::attr_type, true, true, true, 2, ARRAY['Pullover Kangaroo Hoodie', 'Full-Zip Fleece Hoodie', 'Crewneck Sweatshirt', 'Quarter-Zip Sweater']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('13fe4f92-5148-48c5-a07f-e861e4d3be17', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '2e88d29e-a224-4894-a868-af2248cefe62', 'fsh_uhod_fleece', 'Interior Lining', 'select'::attr_type, true, true, true, 3, ARRAY['Brushed Thermal Fleece (Warm)', 'French Terry (Breathable)', 'Sherpa / Fur Lined']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b8a1aedf-a04a-4ca0-a832-3062f7e20eb3', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '2e88d29e-a224-4894-a868-af2248cefe62', 'fsh_uhod_weight', 'GSM Fabric Weight', 'select'::attr_type, false, true, true, 4, ARRAY['Ultra Heavy (400-500 GSM)', 'Heavyweight (320-380 GSM)', 'Midweight (280-300 GSM)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d9f39d3e-7574-48e2-aae5-e91991cf16ca', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '2e88d29e-a224-4894-a868-af2248cefe62', 'fsh_uhod_color', 'Garment Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Jet Black', 'Heather Grey', 'Cream / Off-White', 'Olive Green', 'Mocha Brown', 'Royal Navy']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ad7a28f0-8361-41b8-a28b-969e3265b5ce', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '2e88d29e-a224-4894-a868-af2248cefe62', 'fsh_uhod_pocket', 'Pocket Design', 'select'::attr_type, false, true, true, 6, ARRAY['Front Kangaroo Pocket', 'Dual Side Zipper Pockets', 'No Front Pocket']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('258bf4fe-6919-43f5-aceb-363b0f69c8c0', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '7eb2256b-b12e-4e58-aa7f-232f672e34db', 'fsh_utrk_size', 'Sizes Available', 'select'::attr_type, true, true, true, 1, ARRAY['Small (28-30)', 'Medium (31-33)', 'Large (34-36)', 'XL (37-39)', 'XXL (40-42)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f30ff041-3f98-4682-a3a4-f4c74b72fff2', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '7eb2256b-b12e-4e58-aa7f-232f672e34db', 'fsh_utrk_type', 'Product Type', 'select'::attr_type, true, true, true, 2, ARRAY['Full Tracksuit (Top + Joggers)', 'Cargo Pocket Joggers', 'Cuffed Fleece Sweatpants', 'Wide-Leg Street Pants']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8034db59-8ea4-4829-ad2b-afe211f8a1b3', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '7eb2256b-b12e-4e58-aa7f-232f672e34db', 'fsh_utrk_waist', 'Waistband Style', 'select'::attr_type, false, true, true, 3, ARRAY['Elastic with Chunky Drawstring', 'Ribbed Elastic Band', 'Adjustable Toggle Cord']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('eae6ab9e-64fa-42e3-a73f-f62d58a13581', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '7eb2256b-b12e-4e58-aa7f-232f672e34db', 'fsh_utrk_ankle', 'Leg Opening / Ankle', 'select'::attr_type, false, true, true, 4, ARRAY['Elastic Cuffed Ankle', 'Open Straight Hem', 'Zipper Adjustable Hem']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('28c1a21b-3117-4d8e-af76-d5b8bb9f75ff', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '7eb2256b-b12e-4e58-aa7f-232f672e34db', 'fsh_utrk_fabric', 'Fabric Construction', 'select'::attr_type, true, true, true, 5, ARRAY['Cotton Fleece Blend', 'Heavyweight French Terry', 'Polyester Track Tricot', 'Spandex Stretch Tech']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d53a1d7b-24cf-436c-a112-8c032ce272ab', 'c2efddb5-b57a-475f-b21d-8cf410d85761', '7c2236a2-60c5-4d5d-a8e0-da8c09745bd6', '7eb2256b-b12e-4e58-aa7f-232f672e34db', 'fsh_utrk_color', 'Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Black', 'Grey Melange', 'Khaki / Stone', 'Navy Blue', 'Forest Green', 'Chocolate Brown']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('13d3fb21-d318-4b24-a9c0-d2b0aa8e8928', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b50ee433-5429-4492-a3ff-efd0413ec65c', 'fsh_agbada_fabric', 'Fabric / Material', 'select'::attr_type, true, true, true, 1, ARRAY['Damask / Brocade', 'Cashmere Wool Blend', 'High-Grade Guinea Brocade', 'Swiss Cotton Jacquard', 'Aso-Oke Woven']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cefc79d7-02d5-4dfe-a4ad-b04d0d96a3b5', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b50ee433-5429-4492-a3ff-efd0413ec65c', 'fsh_agbada_comp', 'Set Composition', 'select'::attr_type, true, true, true, 2, ARRAY['3-Piece: Agbada + Buba + Sokoto', '4-Piece: Agbada + Buba + Sokoto + Fila Cap', 'Agbada Outer Robe Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('04c73dbe-479b-4130-ab97-4de032839c91', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b50ee433-5429-4492-a3ff-efd0413ec65c', 'fsh_agbada_embroidery', 'Embroidery Detailing', 'select'::attr_type, true, true, true, 3, ARRAY['Heavy Computerized Chain Stitch', 'Handmade Ornate Embroidery', 'Geometric Chest & Neckline Stitch', 'Minimalist Tone-on-Tone Stitch']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9e1c0c78-91f7-4936-a5fe-2c1a741fcf0c', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b50ee433-5429-4492-a3ff-efd0413ec65c', 'fsh_agbada_size', 'Available Sizes', 'select'::attr_type, true, true, true, 4, ARRAY['Medium (M)', 'Large (L)', 'Extra Large (XL)', '2XL', '3XL', 'Custom Bespoke Tailored']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('228d8eff-4909-4d53-ac6c-bc6cf0e0c160', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b50ee433-5429-4492-a3ff-efd0413ec65c', 'fsh_agbada_sleeve', 'Inner Buba Sleeve Style', 'select'::attr_type, false, true, true, 5, ARRAY['Long Sleeve with Button Cuff', 'Short Sleeve Standard', 'Three-Quarter Sleeve']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('23fd121a-2a74-42f9-aec7-ef321bee3014', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b50ee433-5429-4492-a3ff-efd0413ec65c', 'fsh_agbada_color', 'Primary Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Classic Pure White', 'Royal Blue', 'Deep Black', 'Wine / Burgundy', 'Emerald Green', 'Gold / Mustard']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a6eb0835-a8d4-44db-af56-eb69fafac8ed', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b8639f79-9e7a-470c-a13a-974e92178f68', 'fsh_senator_fabric', 'Material / Fabric', 'select'::attr_type, true, true, true, 1, ARRAY['100% Italian Cashmere Wool', 'Super 150s Suiting Fabric', 'Egyptian Combed Cotton', 'Dull Face Satin / Poly-Wool']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3e82eaf8-b1df-4eb3-ac3d-2a2a9fd85849', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b8639f79-9e7a-470c-a13a-974e92178f68', 'fsh_senator_size', 'Sizes', 'select'::attr_type, true, true, true, 2, ARRAY['Medium (Chest 38-40)', 'Large (Chest 41-43)', 'XL (Chest 44-46)', 'XXL (Chest 47-49)', 'Custom Tailored']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('311901cb-de31-440d-abf9-284b95aa6c05', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b8639f79-9e7a-470c-a13a-974e92178f68', 'fsh_senator_cut', 'Tunic Cut & Hemline', 'select'::attr_type, false, true, true, 3, ARRAY['Asymmetric Slanted Hem', 'Classic Straight Cut', 'Curved High-Low Hemline', 'Side Slits with Concealed Zipper']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('954ec560-b5a1-41fb-ae3d-ab74855e20f6', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b8639f79-9e7a-470c-a13a-974e92178f68', 'fsh_senator_collar', 'Collar Style', 'select'::attr_type, true, true, true, 4, ARRAY['Mandarin / Nehru Stand Collar', 'Band Collar with Stud Buttons', 'Spread Collar', 'Collarless V-Neck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d2c3095e-d86d-4a5c-a73c-4f5d3678cb63', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b8639f79-9e7a-470c-a13a-974e92178f68', 'fsh_senator_sleeve', 'Sleeve Length', 'select'::attr_type, true, true, true, 5, ARRAY['Long Sleeve', 'Short Sleeve', 'Three-Quarter Sleeve']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('54f9c1c7-07f5-41a4-aa44-a64faf622012', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', 'b8639f79-9e7a-470c-a13a-974e92178f68', 'fsh_senator_color', 'Colour Palette', 'select'::attr_type, true, true, true, 6, ARRAY['Black', 'Navy Blue', 'Wine / Oxblood', 'Olive / Army Green', 'Charcoal Grey', 'Sky Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5c7a8612-d5f4-444c-a14d-0eccd6cf8dc8', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', '6b5f915e-9852-410a-ade7-1a6e157a0762', 'fsh_kaftan_fabric', 'Fabric Grade', 'select'::attr_type, true, true, true, 1, ARRAY['Polished Cotton Guinea Brocade', 'Soft Linen-Cotton Blend', 'Raw Silk Jacquard', 'Breathable Polyester']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4b2c78fc-8648-4bd4-a71a-aa415b08ec62', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', '6b5f915e-9852-410a-ade7-1a6e157a0762', 'fsh_kaftan_size', 'Garment Size', 'select'::attr_type, true, true, true, 2, ARRAY['Medium', 'Large', 'XL', '2XL', '3XL']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d0c10620-ad23-4392-acd4-b0dc3f6ff4ab', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', '6b5f915e-9852-410a-ade7-1a6e157a0762', 'fsh_kaftan_neck', 'Neckline & Placket', 'select'::attr_type, false, true, true, 3, ARRAY['Button Placket with Tassel', 'Zipper Neck Closure', 'Embroidered V-Notch', 'Round Neck Minimalist']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cf6d3b74-d677-443e-a72e-f8015aaeb846', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', '6b5f915e-9852-410a-ade7-1a6e157a0762', 'fsh_kaftan_length', 'Tunic Length', 'select'::attr_type, true, true, true, 4, ARRAY['Knee Length', 'Below Knee / Mid-Calf', 'Ankle Length (Full Jalabiya)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0968b752-2f57-45c1-a7ec-4cc1f7a5bc3f', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', '6b5f915e-9852-410a-ade7-1a6e157a0762', 'fsh_kaftan_color', 'Colour', 'select'::attr_type, true, true, true, 5, ARRAY['White', 'Cream / Off-White', 'Sky Blue', 'Brown / Earthy Gold', 'Dark Navy', 'Teal Green']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('10fe84cc-2b5a-42b6-aeda-c14b72a07944', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'a5bba8cb-7226-422a-8ba6-08f5e0811823', '6b5f915e-9852-410a-ade7-1a6e157a0762', 'fsh_kaftan_trouser', 'Includes Trousers', 'boolean'::attr_type, false, true, true, 6, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b5444bc1-2c0a-4343-a67a-0d1c668c8cd0', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '062c2986-d96c-4e37-a86e-2544ceee5b39', 'fsh_suit_fabric', 'Fabric Composition', 'select'::attr_type, true, true, true, 1, ARRAY['100% Super 120s-160s Wool', 'Wool-Silk-Linen Blend', 'Poly-Viscose Stretch Twill', 'Mohair / Velvet Blend']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c93a00a0-9526-4c56-ae49-852664a5e40a', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '062c2986-d96c-4e37-a86e-2544ceee5b39', 'fsh_suit_fit', 'Suit Fit', 'select'::attr_type, true, true, true, 2, ARRAY['Slim Fit European Cut', 'Modern Tailored Fit', 'Classic Regular Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8591eeb0-f9e5-4d6d-a5ab-151851b415b5', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '062c2986-d96c-4e37-a86e-2544ceee5b39', 'fsh_suit_lapel', 'Lapel Style', 'select'::attr_type, true, true, true, 3, ARRAY['Notch Lapel (Business Standard)', 'Peak Lapel (Formal / Statement)', 'Shawl Lapel (Black Tie Dinner)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a15ebf40-e164-4ad6-a947-bdfac7ef26ee', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '062c2986-d96c-4e37-a86e-2544ceee5b39', 'fsh_suit_buttons', 'Jacket Buttoning', 'select'::attr_type, false, true, true, 4, ARRAY['Single Breasted 2-Button', 'Single Breasted 1-Button', 'Double Breasted 6x2', 'Double Breasted 4x2']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fd00e4be-9cca-4504-a094-45b5de221d27', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '062c2986-d96c-4e37-a86e-2544ceee5b39', 'fsh_suit_size', 'Jacket Size (UK/US)', 'select'::attr_type, true, true, true, 5, ARRAY['38 Regular', '40 Regular', '42 Regular', '44 Regular', '46 Regular', '48 Regular', '40 Long', '42 Long']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4d37ff2f-b3d0-48df-a23c-6806cdab0064', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '062c2986-d96c-4e37-a86e-2544ceee5b39', 'fsh_suit_color', 'Suit Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Midnight Navy Blue', 'Charcoal Grey', 'Classic Jet Black', 'Royal Blue', 'Pinstripe Charcoal', 'Brown / Tan']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('be3eaad5-456c-49e0-af36-1b60683611c4', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '038dcd26-201d-4b3e-a007-5b44d6ac3918', 'fsh_shirt_fabric', 'Cotton Weave', 'select'::attr_type, true, true, true, 1, ARRAY['100% Egyptian Giza Cotton', 'Royal Oxford Cloth', 'Twill Weave Non-Iron', 'Poplin Fine Weave']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2cc71a2b-258e-4d82-a9ad-662ca97aa72f', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '038dcd26-201d-4b3e-a007-5b44d6ac3918', 'fsh_shirt_collar', 'Collar Type', 'select'::attr_type, true, true, true, 2, ARRAY['Spread Collar (Wide)', 'Cutaway French Collar', 'Classic Point Collar', 'Button-Down Collar', 'Pin Collar']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('214a181c-023b-40d5-a169-d0158cca4462', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '038dcd26-201d-4b3e-a007-5b44d6ac3918', 'fsh_shirt_cuff', 'Cuff Style', 'select'::attr_type, true, true, true, 3, ARRAY['French Double Cuff (For Cufflinks)', 'Button Barrel Cuff (Standard)', 'Convertible Dual Cuff']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('926d6f46-95b8-4cda-a222-fe5d4723c741', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '038dcd26-201d-4b3e-a007-5b44d6ac3918', 'fsh_shirt_fit', 'Fit Profile', 'select'::attr_type, true, true, true, 4, ARRAY['Slim Fit / Fitted', 'Contemporary Regular Fit', 'Classic Comfort Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d51ed95e-6a6d-47e4-aa16-535845a082bb', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '038dcd26-201d-4b3e-a007-5b44d6ac3918', 'fsh_shirt_collar_size', 'Collar Size (Inches)', 'select'::attr_type, true, true, true, 5, ARRAY['15.0"', '15.5"', '16.0"', '16.5"', '17.0"', '17.5"', '18.0"']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('994a7b2c-6151-4d74-ae1d-ac935a4e38f3', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '038dcd26-201d-4b3e-a007-5b44d6ac3918', 'fsh_shirt_color', 'Shirt Colour / Pattern', 'select'::attr_type, true, true, true, 6, ARRAY['Crisp Pure White', 'Light Sky Blue', 'Pink Pastel', 'Fine Navy Stripe', 'French Blue Check', 'Lavender']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bbd4ea1e-3db9-4159-a1f9-a3c2c275c2ae', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '85d66187-e419-41ef-a26b-bf7ff9407ae3', 'fsh_wank_style', 'Dress Silhouette', 'select'::attr_type, true, true, true, 1, ARRAY['Corset Fitted Mermaid Gown', 'Flared A-Line Midi Dress', 'Pencil Peplum Work Dress', 'Tiered Maxi Dress', 'Wrap Front Dress']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b574bd48-cd3a-4516-a912-3e28d23b7386', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '85d66187-e419-41ef-a26b-bf7ff9407ae3', 'fsh_wank_length', 'Dress Length', 'select'::attr_type, true, true, true, 2, ARRAY['Mini (Above Knee)', 'Knee Length', 'Midi (Calf Length)', 'Floor Length / Maxi']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a0c7ce2b-b3dd-4622-a6ae-d0fefbac4094', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '85d66187-e419-41ef-a26b-bf7ff9407ae3', 'fsh_wank_sleeve', 'Sleeve Detail', 'select'::attr_type, true, true, true, 3, ARRAY['Dramatic Statement Puff Sleeves', 'Sleeveless / Off-Shoulder', 'Long Fitted Sleeves', 'Cape / Flared Sleeves', 'Spaghetti Straps']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d5ef5fce-12d2-4b60-acde-1e4e0f55b89c', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '85d66187-e419-41ef-a26b-bf7ff9407ae3', 'fsh_wank_size', 'Sizes Available (UK)', 'select'::attr_type, true, true, true, 4, ARRAY['UK 8 (Small)', 'UK 10 (Medium)', 'UK 12 (Large)', 'UK 14 (XL)', 'UK 16 (2XL)', 'UK 18-20 (3XL)', 'Custom Measurement']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('84848bf2-eca2-4231-a306-aef679997da6', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '85d66187-e419-41ef-a26b-bf7ff9407ae3', 'fsh_wank_lining', 'Internal Structure & Lining', 'select'::attr_type, false, true, true, 5, ARRAY['Full Cotton Lining with Boned Corset', 'Full Soft Satin Lining', 'Unlined Lightweight']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dc487179-8647-42c7-a3d6-a9107ba10656', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '85d66187-e419-41ef-a26b-bf7ff9407ae3', 'fsh_wank_print', 'Print Palette', 'select'::attr_type, true, true, true, 6, ARRAY['Vibrant Multi-color Floral', 'Geometric Earth Tones', 'Blue & Gold Royal Motifs', 'Red & Yellow Bold Accents', 'Black & White Contemporary']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('67563af3-4a36-4d4c-a195-a7022f1c6164', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', '0e728e4c-1687-4301-a913-e6d06fad9aba', 'fsh_wgwn_material', 'Luxury Fabric', 'select'::attr_type, true, true, true, 1, ARRAY['Heavy Beaded Sequin Lace', 'Stretch Silk Velvet', 'Duchess Satin', 'Tulle Illusion & Net', 'Mikado Silk']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1a4a6a8c-8209-463b-ab13-ab8560d5c8bf', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', '0e728e4c-1687-4301-a913-e6d06fad9aba', 'fsh_wgwn_neckline', 'Neckline', 'select'::attr_type, true, true, true, 2, ARRAY['Sweetheart Off-Shoulder', 'Deep V-Neck Illusion', 'High Halter Neck', 'One-Shoulder Grecian', 'Square Scoop Neck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1ea61378-6cc5-4b38-a03f-39e1f3ccf792', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', '0e728e4c-1687-4301-a913-e6d06fad9aba', 'fsh_wgwn_train', 'Train Style', 'select'::attr_type, false, true, true, 3, ARRAY['Sweep Train (Floor Length)', 'Court Train (1-2 Feet)', 'Dramatic Cathedral Train', 'No Train / Clean Floor Hem']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cac303f3-4a8e-42ad-a07c-f1b77fe00322', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', '0e728e4c-1687-4301-a913-e6d06fad9aba', 'fsh_wgwn_slit', 'Thigh Slit', 'select'::attr_type, false, true, true, 4, ARRAY['High Side Slit', 'Moderate Front Slit', 'No Slit (Modest Full Skirt)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('656cc066-ccf6-43fe-a895-f8e2ed795682', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', '0e728e4c-1687-4301-a913-e6d06fad9aba', 'fsh_wgwn_size', 'Size (UK)', 'select'::attr_type, true, true, true, 5, ARRAY['UK 6', 'UK 8', 'UK 10', 'UK 12', 'UK 14', 'UK 16', 'UK 18', 'Bespoke Bridal Tailoring']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('51a72ff5-e8d4-4470-a40b-3df85757bb35', '9d5353ae-e158-4d30-b1d7-d03761530165', 'ab327625-0c76-446b-b0fd-c97150267fb2', '0e728e4c-1687-4301-a913-e6d06fad9aba', 'fsh_wgwn_color', 'Gown Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Emerald Green', 'Wine / Burgundy', 'Midnight Black', 'Royal Blue', 'Champagne / Rose Gold', 'Scarlet Red']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c1ce9e74-3da2-46cd-ad4c-da1c2aca83a8', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', 'fsh_waba_fabric', 'Abaya Fabric', 'select'::attr_type, true, true, true, 1, ARRAY['Premium Dubai Nida Silk', 'Crushed Medina Silk', 'Linen Crepe', 'Georgette Chiffon Layers']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2c3c2e63-7148-4e91-ab4a-450d13922c94', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', 'fsh_waba_style', 'Abaya Cut', 'select'::attr_type, true, true, true, 2, ARRAY['Open-Front Kimono Style', 'Closed Front with Hidden Snaps', 'Butterfly / Farasha Cut', 'Tiered Flowing Silhouette']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('18b8bcb2-18c2-4eba-aa30-7ac6e3a548c3', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', 'fsh_waba_embellishment', 'Embellishment', 'select'::attr_type, false, true, true, 3, ARRAY['Crystal Rhinestone Beadwork', 'Lace Border & Sleeve Detailing', 'Subtle Tone-on-Tone Stitching', 'Plain Minimalist Elegant']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dc172846-8092-4327-aa66-1efd1facaf33', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', 'fsh_waba_length', 'Length Size (Inches)', 'select'::attr_type, true, true, true, 4, ARRAY['Size 52 (Height 5''0"-5''2")', 'Size 54 (Height 5''2"-5''4")', 'Size 56 (Height 5''4"-5''6")', 'Size 58 (Height 5''6"-5''8")', 'Size 60 (Height 5''8"+)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('47f9f50e-aa25-415f-a341-af7eed31a8ac', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', 'fsh_waba_color', 'Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Classic Deep Black', 'Earthy Mocha / Taupe', 'Muted Olive Green', 'Navy Blue', 'Dusty Rose / Blush', 'Plum Purple']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5976c065-3665-4db5-a359-88383abe2beb', '9d5353ae-e158-4d30-b1d7-d03761530165', 'b11c74c6-257e-485b-a2f1-971cdd4f64eb', 'b4c80ebc-742b-44e2-a4c4-ba082c78a3c1', 'fsh_waba_scarf', 'Includes Matching Hijab / Sheila', 'boolean'::attr_type, false, true, true, 6, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b8e15430-61c1-43e2-a6cd-436b0eccaa92', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', '66ee05b3-7992-41c7-ae42-bf3079b961ba', 'fsh_fab_grade', 'Wax Fabric Quality / Grade', 'select'::attr_type, true, true, true, 1, ARRAY['Real Dutch Wax / Hollandais', 'Premium Nigerian Wax / Uniwax', 'Hitarget Gold Wax', 'Super English Wax', 'Metallic Foil Ankara Accents']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cdb2f818-22b2-4679-a538-f6026c112ab6', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', '66ee05b3-7992-41c7-ae42-bf3079b961ba', 'fsh_fab_material', 'Base Material Composition', 'select'::attr_type, true, true, true, 2, ARRAY['100% Pure Combed Cotton', 'Cotton-Polyester Blend', 'Polished Glazed Cotton', 'Heavy Cotton Twill']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d3a85af3-561d-4533-a186-db012794cf63', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', '66ee05b3-7992-41c7-ae42-bf3079b961ba', 'fsh_fab_length', 'Cut Length / Packaging', 'select'::attr_type, true, true, true, 3, ARRAY['6 Yards (Full Piece)', '3 Yards (Half Piece)', '12 Yards (2-Piece Bundle)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7ce1aac5-72ea-4b0a-a121-9a5c248e39bb', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', '66ee05b3-7992-41c7-ae42-bf3079b961ba', 'fsh_fab_width', 'Fabric Width', 'select'::attr_type, false, true, true, 4, ARRAY['46 - 48 Inches Standard', '50 - 52 Inches Wide Width']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('261750e5-ca71-439e-add5-e02a8447071e', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', '66ee05b3-7992-41c7-ae42-bf3079b961ba', 'fsh_fab_pattern', 'Motif & Print Category', 'select'::attr_type, true, true, true, 5, ARRAY['Traditional Geometric Motifs', 'Floral & Foliage Prints', 'Abstract Tribal Art', 'Commemorative / Uniform Pattern', 'Vintage Heritage Print']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('708a23b8-eda7-4715-a9e1-c0bdf1974fcc', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'a3af241c-0e44-48bc-92cf-09c899961d61', '66ee05b3-7992-41c7-ae42-bf3079b961ba', 'fsh_fab_color', 'Dominant Colour Scheme', 'select'::attr_type, true, true, true, 6, ARRAY['Multi-color Vibrant', 'Warm Earth Tones & Orange', 'Royal Blue & Yellow', 'Red & Black Contrast', 'Green & Gold Accents']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('be45e7d6-920d-447f-aecc-314e76a0fbf9', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', '0572544c-41f0-4b8f-a1a8-666dd61677ee', 'fsh_lace_type', 'Lace Construction', 'select'::attr_type, true, true, true, 1, ARRAY['Pure Swiss Voile Dry Lace', 'Cord / Guipure Heavy Lace', 'French Sequin Net Lace', 'Organza Embroidered Lace', 'Paper Lace with Cut-outs']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1f76aa39-590a-4321-a5af-927835faf966', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', '0572544c-41f0-4b8f-a1a8-666dd61677ee', 'fsh_lace_length', 'Sold By Length', 'select'::attr_type, true, true, true, 2, ARRAY['5 Yards (Standard Lace Cut)', '2.5 Yards (Wrapper Piece)', '10 Yards (Matching Set)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('38b8b153-daa8-457a-ab38-69fb2dcca997', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', '0572544c-41f0-4b8f-a1a8-666dd61677ee', 'fsh_lace_stone', 'Stonework & Beading', 'select'::attr_type, false, true, true, 3, ARRAY['Heavy Swarovski Stones & Pearls', 'Subtle Rhinestone Accents', 'Sequins & Metallic Thread', 'No Stones (Pure Cotton Embroidery)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5a8efd5f-1cc9-4655-ae61-83b9d2af914f', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', '0572544c-41f0-4b8f-a1a8-666dd61677ee', 'fsh_lace_width', 'Fabric Width (Inches)', 'select'::attr_type, false, true, true, 4, ARRAY['50 - 52 Inches', '54 - 58 Inches Wide Width']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d474bdc7-cb12-40ce-a6c8-403b4ef173cc', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', '0572544c-41f0-4b8f-a1a8-666dd61677ee', 'fsh_lace_color', 'Lace Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Pure Snow White', 'Off-White / Cream', 'Gold / Champagne', 'Emerald Green', 'Royal Blue', 'Wine / Burgundy', 'Teal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d799f2a4-4468-4ea7-a31e-4916656be8e4', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7641f424-211e-41d9-8c6b-fc9482a0506f', '0572544c-41f0-4b8f-a1a8-666dd61677ee', 'fsh_lace_origin', 'Country of Manufacture', 'select'::attr_type, false, true, true, 6, ARRAY['Switzerland (Authentic Swiss)', 'Austria', 'France', 'India / UAE High Grade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a9aa3004-ebab-49c9-ae5b-8ebb2cfdc501', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'a35b72b3-84ba-40f3-ac55-2dad808be64b', 'fsh_mshoe_style', 'Shoe Style', 'select'::attr_type, true, true, true, 1, ARRAY['Cap-Toe Oxford', 'Wholecut Oxford', 'Wingtip Brogue Derby', 'Double Monk Strap', 'Single Monk Strap', 'Penny Loafer']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a44bc333-ffc5-4a07-a63a-40405234c823', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'a35b72b3-84ba-40f3-ac55-2dad808be64b', 'fsh_mshoe_upper', 'Upper Leather Material', 'select'::attr_type, true, true, true, 2, ARRAY['Full-Grain Calfskin Leather', 'Top-Grain Genuine Leather', 'High-Gloss Patent Leather', 'Suede Calf Leather']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3a191dab-5401-4434-a4c4-94d9c0b24cbc', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'a35b72b3-84ba-40f3-ac55-2dad808be64b', 'fsh_mshoe_sole', 'Sole Construction', 'select'::attr_type, true, true, true, 3, ARRAY['Goodyear Welted Leather Sole', 'Blake Stitched Leather Sole', 'Dainite Studded Rubber Sole', 'Leather with Rubber Injection Grip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a3fc4489-4236-40fe-a83c-949821fdaf08', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'a35b72b3-84ba-40f3-ac55-2dad808be64b', 'fsh_mshoe_size', 'Shoe Size (EU)', 'select'::attr_type, true, true, true, 4, ARRAY['EU 40 (UK 6.5)', 'EU 41 (UK 7.5)', 'EU 42 (UK 8)', 'EU 43 (UK 9)', 'EU 44 (UK 9.5)', 'EU 45 (UK 10.5)', 'EU 46 (UK 11)', 'EU 47 (UK 12)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('29827b87-003b-4a73-a881-68b3b0fdb5ac', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'a35b72b3-84ba-40f3-ac55-2dad808be64b', 'fsh_mshoe_color', 'Colour & Finish', 'select'::attr_type, true, true, true, 5, ARRAY['Classic Black Hand-Burnished', 'Cognac Tan / Light Brown', 'Oxblood / Deep Burgundy', 'Dark Chocolate Brown', 'Navy Blue Patina']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f4e08ca0-0157-4c47-a268-8f98deedced2', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'a35b72b3-84ba-40f3-ac55-2dad808be64b', 'fsh_mshoe_closure', 'Fastening / Closure', 'select'::attr_type, false, true, true, 6, ARRAY['Closed Lace-Up (Oxford)', 'Open Lace-Up (Derby)', 'Dual Metal Buckles (Double Monk)', 'Slip-on Loafer']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a031988f-54ca-4422-a4c0-17e502b3b11d', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'e11d0cc3-6363-41fe-af26-364729575c18', 'fsh_snk_size', 'Shoe Size (EU)', 'select'::attr_type, true, true, true, 1, ARRAY['EU 38', 'EU 39', 'EU 40', 'EU 41', 'EU 42', 'EU 43', 'EU 44', 'EU 45', 'EU 46']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d34b7c8c-ef5f-4739-a3f1-e65653cce00c', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'e11d0cc3-6363-41fe-af26-364729575c18', 'fsh_snk_type', 'Sneaker Silhouette', 'select'::attr_type, true, true, true, 2, ARRAY['Low-Top Court Sneaker', 'Mid-Top Streetwear Trainer', 'High-Top Basketball Sneaker', 'Chunky Sole Retro Runner', 'Slip-on Knit Sneaker']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4037981a-c09b-4967-a0e0-016b42d99422', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'e11d0cc3-6363-41fe-af26-364729575c18', 'fsh_snk_upper', 'Upper Material', 'select'::attr_type, true, true, true, 3, ARRAY['Genuine Leather & Suede', 'Breathable Engineered Mesh', 'Canvas Textile', 'Synthetic Leather / Microfiber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('408d242a-415c-4553-a239-0a42a34ea31f', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'e11d0cc3-6363-41fe-af26-364729575c18', 'fsh_snk_cushion', 'Midsole Cushioning', 'select'::attr_type, false, true, true, 4, ARRAY['Air Cushion / Bubble Unit', 'EVA Foam Lightweight Cushion', 'Vulcanized Rubber', 'Memory Foam Insole']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('492ff54d-31fe-4ce4-a134-d0161d86e9a2', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'e11d0cc3-6363-41fe-af26-364729575c18', 'fsh_snk_color', 'Colourway', 'select'::attr_type, true, true, true, 5, ARRAY['Triple White', 'Triple Black', 'Black & White Panda', 'Grey & Cream Neutral', 'Multi-color Statement']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c032bd34-5d72-4802-a2b1-b35da5cee5b8', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'b1d14b65-c538-42fb-b893-cadc0ac59234', 'e11d0cc3-6363-41fe-af26-364729575c18', 'fsh_snk_closure', 'Closure System', 'select'::attr_type, false, true, true, 6, ARRAY['Lace-Up Fastening', 'Elastic Slip-On', 'Velcro Strap with Laces']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8e54dc6e-082b-4428-a324-4fa23db0fd0d', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', '630d4e93-c4b8-4069-a265-bb01d4c6eb10', 'fsh_bag_material', 'Exterior Material', 'select'::attr_type, true, true, true, 1, ARRAY['Full-Grain Italian Leather', 'Pebbled Saffiano Leather', 'Smooth Genuine Leather', 'Vegan Faux Leather / PU', 'Canvas & Leather Trim']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a1aad737-9c65-4517-a227-616cdb3ba688', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', '630d4e93-c4b8-4069-a265-bb01d4c6eb10', 'fsh_bag_closure', 'Main Compartment Closure', 'select'::attr_type, true, true, true, 2, ARRAY['Top Metal Zipper', 'Magnetic Snap Button', 'Turn-Lock Clasp', 'Open Top with Tie Cord']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('434222fe-3771-4a3c-a02a-4946b8938632', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', '630d4e93-c4b8-4069-a265-bb01d4c6eb10', 'fsh_bag_strap', 'Strap Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Dual Top Handles + Detachable Long Strap', 'Adjustable Shoulder Strap', 'Chain & Leather Intertwined Strap', 'Fixed Shoulder Straps']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e66e91cd-85f6-4a27-af18-e533989fe8fb', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', '630d4e93-c4b8-4069-a265-bb01d4c6eb10', 'fsh_bag_capacity', 'Size & Capacity', 'select'::attr_type, true, true, true, 4, ARRAY['Large (Fits 14" Laptop & Documents)', 'Medium (Everyday Essentials)', 'Small (Compact Shoulder Bag)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('538af318-7f17-49e9-ab22-03027dc4a0c1', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', '630d4e93-c4b8-4069-a265-bb01d4c6eb10', 'fsh_bag_color', 'Bag Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Jet Black', 'Cognac Tan / Camel', 'Burgundy / Oxblood', 'Dusty Nude / Beige', 'Emerald Green', 'Snake / Croc Embossed']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d17e4d1b-4703-4286-a33e-d7c1da45bb93', '34537d33-af4e-4193-b340-55836cd3e5ea', '85c1d8f3-cb77-4d19-b3e1-9b996b50cd67', '630d4e93-c4b8-4069-a265-bb01d4c6eb10', 'fsh_bag_hardware', 'Hardware Finish', 'select'::attr_type, false, true, true, 6, ARRAY['Polished Gold Finish', 'Silver / Chrome Finish', 'Gunmetal Matte Black']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('50d0f75d-ccf9-45a0-ac9a-3eb0eab98cf8', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', '7a56558a-ecd8-4de3-aca4-63ce01824fa9', 'fsh_lug_shell', 'Outer Shell Material', 'select'::attr_type, true, true, true, 1, ARRAY['100% Virgin Polycarbonate (Unbreakable)', 'Heavy-Duty ABS Plastic', 'Polypropylene Lightweight', 'Aviation-Grade Aluminum Frame']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('19def6cf-cb6f-4408-adf3-a696a1dcfadc', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', '7a56558a-ecd8-4de3-aca4-63ce01824fa9', 'fsh_lug_size', 'Suitcase Size', 'select'::attr_type, true, true, true, 2, ARRAY['20-Inch Cabin / Carry-On', '24-Inch Medium Check-In', '28-Inch Large Check-In', '3-Piece Complete Set (20"+24"+28")']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('11c658ef-3016-4a79-a54d-2c640fa888a0', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', '7a56558a-ecd8-4de3-aca4-63ce01824fa9', 'fsh_lug_wheels', 'Wheel Mechanism', 'select'::attr_type, true, true, true, 3, ARRAY['Dual 8-Wheel 360° Silent Spinners', '4-Wheel Single Spinners']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1493bea8-5d7e-4aff-ad58-fd5223134ad1', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', '7a56558a-ecd8-4de3-aca4-63ce01824fa9', 'fsh_lug_lock', 'Security Lock System', 'select'::attr_type, true, true, true, 4, ARRAY['TSA-Approved Built-in Combination Lock', 'Standard 3-Digit Combination Lock', 'Padlock Loop with Key']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ea3fb86f-2197-4263-a913-73051e8c5662', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', '7a56558a-ecd8-4de3-aca4-63ce01824fa9', 'fsh_lug_expandable', 'Expandable Zipper (+20% Capacity)', 'boolean'::attr_type, false, true, true, 5, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3af1493c-1204-45e4-aeba-323c074529c9', '34537d33-af4e-4193-b340-55836cd3e5ea', '9247a255-c455-4aee-94ba-def82bfe4246', '7a56558a-ecd8-4de3-aca4-63ce01824fa9', 'fsh_lug_color', 'Luggage Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Matte Black', 'Metallic Silver / Grey', 'Rose Gold', 'Navy Blue', 'Emerald Green', 'Champagne Gold']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cb28fd15-97b8-47ea-a4fe-a36a9459c140', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', '8f224b9e-6ca2-47d5-a338-a64415c55112', 'fsh_wtch_movement', 'Movement Mechanism', 'select'::attr_type, true, true, true, 1, ARRAY['Automatic Self-Winding Mechanical', 'Swiss Quartz Precision', 'Solar-Powered Eco Movement', 'Manual Hand-Wind Mechanical']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e887f351-f5be-4ebe-ac32-7e975a17659a', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', '8f224b9e-6ca2-47d5-a338-a64415c55112', 'fsh_wtch_case_mat', 'Case Material', 'select'::attr_type, true, true, true, 2, ARRAY['316L Solid Stainless Steel', '18K Yellow / Rose Gold Plated', 'Ceramic Scratch-Resistant', 'Aerospace Titanium']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b913215f-9dc1-416f-a1f5-57efb7b53065', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', '8f224b9e-6ca2-47d5-a338-a64415c55112', 'fsh_wtch_case_size', 'Case Diameter (mm)', 'select'::attr_type, true, true, true, 3, ARRAY['38mm (Classic Dress)', '40mm (Standard Modern)', '42mm (Sports Chrono)', '44mm (Bold Statement)', '46mm+ (Oversized)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1815e1e6-0fc2-4036-ad5c-f523b8cf146d', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', '8f224b9e-6ca2-47d5-a338-a64415c55112', 'fsh_wtch_glass', 'Dial Crystal Glass', 'select'::attr_type, true, true, true, 4, ARRAY['Scratch-Proof Sapphire Crystal', 'Hardlex Mineral Crystal', 'Coated Anti-Reflective Glass']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('79cdc433-2690-4b8c-a01b-850eb7f92f7c', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', '8f224b9e-6ca2-47d5-a338-a64415c55112', 'fsh_wtch_strap', 'Band / Strap Type', 'select'::attr_type, true, true, true, 5, ARRAY['Solid Stainless Steel Link Bracelet', 'Genuine Alligator / Calfskin Leather Strap', 'Silicone / Rubber Sports Strap', 'Milanese Mesh Bracelet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e88f6e60-405a-471d-a26e-9ebfafab9fd1', 'd9d749df-6a74-4878-9670-7aeb015d0666', 'ffce2698-3093-4120-8791-164370b55d10', '8f224b9e-6ca2-47d5-a338-a64415c55112', 'fsh_wtch_water', 'Water Resistance Rating', 'select'::attr_type, false, true, true, 6, ARRAY['30 Metres / 3 ATM (Splashproof)', '50 Metres / 5 ATM (Rain / Handwashing)', '100 Metres / 10 ATM (Swimming / Snorkeling)', '200 Metres+ / 20 ATM (Diving Certified)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a97a9df4-d201-4f30-a641-87b93e8e47ec', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', '9b20473a-e539-4392-a8f2-f582830ccf9c', 'fsh_crl_stone', 'Coral Material Grade', 'select'::attr_type, true, true, true, 1, ARRAY['100% Genuine Natural Red Coral', 'Polished Glass Coral Replica', 'Heavy Reconstituted Stone Bead']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2e55a606-43bf-46b8-a2ca-94c8500819ca', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', '9b20473a-e539-4392-a8f2-f582830ccf9c', 'fsh_crl_item', 'Item Type / Piece', 'select'::attr_type, true, true, true, 2, ARRAY['Royal High Coral Crown (Okuku / Ada)', 'Multi-Strand Chest Coral Necklace', 'Single Chunky Neck Coral Beads', 'Wrist Beads & Beaded Cane Set', 'Complete Bride/Groom Royal Coral Regalia']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('17f73071-c083-4154-a744-0f76acd2adcc', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', '9b20473a-e539-4392-a8f2-f582830ccf9c', 'fsh_crl_strand', 'Number of Strands / Rows', 'select'::attr_type, false, true, true, 3, ARRAY['Single Strand', '3-Strand Set', '5-Strand Heavy Royal Set', '7 to 10-Strand Choker & Chest Piece']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c774941a-fbcd-493f-a5b1-2efc551b9747', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', '9b20473a-e539-4392-a8f2-f582830ccf9c', 'fsh_crl_shape', 'Bead Shape & Cut', 'select'::attr_type, false, true, true, 4, ARRAY['Cylindrical Barrel Cut Beads', 'Smooth Round Sphere Beads', 'Raw Irregular Branch Coral', 'Carved Royal Motif Beads']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('76dc3823-90d5-4173-a896-a7c92d50d106', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', '9b20473a-e539-4392-a8f2-f582830ccf9c', 'fsh_crl_clasp', 'Clasp & Accents', 'select'::attr_type, false, true, true, 5, ARRAY['Gold-Filled Decorative Clasp', 'Brass Heritage Clasp', 'Threaded Traditional Tie']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9143f8c2-0603-422d-ac85-b49555c978d7', 'd9d749df-6a74-4878-9670-7aeb015d0666', '51ac9323-ebdd-4827-bcff-80acc08d5340', '9b20473a-e539-4392-a8f2-f582830ccf9c', 'fsh_crl_color', 'Coral Shade', 'select'::attr_type, true, true, true, 6, ARRAY['Deep Blood Red Coral', 'Salmon / Orange-Red Coral', 'White / Cream Cultural Beads']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5abfb700-d590-4ef9-acf8-3de7198fe669', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'fsh_blz_fabric', 'Fabric / Texture', 'select'::attr_type, true, true, true, 1, ARRAY['Italian Wool Tweed', 'Silk Velvet Evening Fabric', 'Linen-Cotton Summer Blend', 'Poly-Viscose Textured Weave']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('91dcc238-6ea4-4ece-a77c-235215d210cd', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'fsh_blz_fit', 'Fit Profile', 'select'::attr_type, true, true, true, 2, ARRAY['Slim Fit European', 'Modern Tailored Fit', 'Classic Regular Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('94edfebe-76ca-4861-adc3-25f5e3e71389', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'fsh_blz_pattern', 'Pattern / Style', 'select'::attr_type, true, true, true, 3, ARRAY['Solid Plain Colour', 'Glen Plaid / Windowpane Check', 'Houndstooth Check', 'Floral Jacquard / Damask']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9a55819f-b4d1-4fbd-aee7-3afd8b43a242', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'fsh_blz_lapel', 'Lapel Style', 'select'::attr_type, false, true, true, 4, ARRAY['Notch Lapel', 'Peak Lapel (Statement)', 'Shawl Lapel (Velvet Tuxedo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d8113189-36d2-4d89-a290-087dcde13ac3', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'fsh_blz_size', 'Jacket Size (UK/US)', 'select'::attr_type, true, true, true, 5, ARRAY['38 Regular', '40 Regular', '42 Regular', '44 Regular', '46 Regular', '48 Regular']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6c781aa7-cc22-4146-a253-5e5f132009bb', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'ba2afe61-b893-40ea-b6ab-0fbd356b7bdd', '9c8f03ba-88a1-4022-ac52-dc0011169d2e', 'fsh_blz_color', 'Primary Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Navy Blue', 'Wine / Burgundy', 'Emerald Green', 'Charcoal Grey', 'Camel Tan', 'Black']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b8989bc5-a350-4798-aa26-118de405f635', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'fsh_csh_fabric', 'Material', 'select'::attr_type, true, true, true, 1, ARRAY['100% Breathable Linen', 'Rayon / Viscose Silk Soft', '100% Combed Cotton', 'Cotton-Poly Blend']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6bd04e1a-1b86-4bb7-a495-3df3cd933f73', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'fsh_csh_collar', 'Collar Style', 'select'::attr_type, true, true, true, 2, ARRAY['Camp / Cuban Open Collar', 'Standard Point Collar', 'Mandarin Band Collar']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('434ba651-4395-4041-ae4d-109f4839f9f2', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'fsh_csh_pattern', 'Print / Design', 'select'::attr_type, true, true, true, 3, ARRAY['Tropical Floral Print', 'Retro Geometric Print', 'Solid Plain Colour', 'Vertical Resort Stripes']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('884d293c-5582-481c-a4c9-3d69a7482887', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'fsh_csh_fit', 'Fit Silhouette', 'select'::attr_type, false, true, true, 4, ARRAY['Relaxed Resort Fit', 'Regular Casual Fit', 'Slim Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dac31c6c-ca64-4e3f-a4fd-cf1b19263b73', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'fsh_csh_size', 'Garment Size', 'select'::attr_type, true, true, true, 5, ARRAY['Small', 'Medium', 'Large', 'XL', '2XL', '3XL']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('94d11f10-4615-4b1c-af96-4d4892624b3a', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '9a1c835d-6086-4dfc-9c72-c697c68e6ebb', '55f33a57-4a08-48aa-abe9-ba57e8ad951e', 'fsh_csh_color', 'Base Colour', 'select'::attr_type, true, true, true, 6, ARRAY['White / Cream Print', 'Black Print', 'Green / Olive Tropical', 'Sky Blue', 'Terracotta Orange']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a2428ff1-8fa8-49d9-afe6-16e95fe98796', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'fsh_chn_material', 'Fabric / Stretch', 'select'::attr_type, true, true, true, 1, ARRAY['98% Cotton + 2% Spandex (Flex Stretch)', '100% Heavy Cotton Twill', 'Cotton-Linen Summer Blend']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ee6aee55-3ef9-469c-a632-8b65d42f5a87', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'fsh_chn_fit', 'Trouser Fit', 'select'::attr_type, true, true, true, 2, ARRAY['Slim Tapered Fit', 'Straight Leg Classic Fit', 'Skinny Fit Stretch', 'Relaxed Wide Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bea39982-21d5-4008-a212-1278d73c36e1', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'fsh_chn_waist', 'Waist Size (Inches)', 'select'::attr_type, true, true, true, 3, ARRAY['30 Inches', '32 Inches', '34 Inches', '36 Inches', '38 Inches', '40 Inches', '42 Inches']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('47b4e7c3-c2df-4b5f-a7cc-fb1af9f9b2a0', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'fsh_chn_length', 'Inseam Length', 'select'::attr_type, false, true, true, 4, ARRAY['30 Regular', '32 Long', '34 Extra Long', 'Ankle Cropped Hem']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ce0ae377-6682-405d-a13c-bee6cac55918', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'fsh_chn_front', 'Front Pleat Style', 'select'::attr_type, false, true, true, 5, ARRAY['Flat Front (Modern Clean)', 'Single Pleated', 'Double Pleated Vintage']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c9f1bb89-4a13-4ff1-a3bb-970173594bc4', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'e306cb2c-9ae5-4331-a822-2c0ce6b28c44', 'fsh_chn_color', 'Chino Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Khaki / Beige', 'Navy Blue', 'Olive Green', 'Jet Black', 'Stone Grey', 'Chocolate Brown']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3178c982-a8ad-48cb-a2ae-daf17fb47d35', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'a232dc1d-b950-4881-ab0e-82e38f04baec', 'fsh_jns_fit', 'Jeans Cut / Fit', 'select'::attr_type, true, true, true, 1, ARRAY['Slim Fit Tapered', 'Straight Leg Original', 'Skinny Stretch Fit', 'Baggy / Loose Fit', 'Bootcut']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('517e3179-9d0d-4425-a814-4b39778ddb9c', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'a232dc1d-b950-4881-ab0e-82e38f04baec', 'fsh_jns_denim_weight', 'Denim Weight (Oz)', 'select'::attr_type, false, true, true, 2, ARRAY['Heavyweight Raw Denim (14-16 oz)', 'Standard Midweight (11-13 oz)', 'Lightweight Summer (9-10 oz)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('03de2783-8b7c-4474-a9cc-b63b7eb1b97f', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'a232dc1d-b950-4881-ab0e-82e38f04baec', 'fsh_jns_wash', 'Denim Wash & Treatment', 'select'::attr_type, true, true, true, 3, ARRAY['Raw Indigo Dark Wash', 'Vintage Mid-Blue Stone Wash', 'Light Blue Bleached Wash', 'Solid Jet Black Wash', 'Distressed / Ripped Treatment']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('23152370-9093-48f0-ade0-20887e6af3ca', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'a232dc1d-b950-4881-ab0e-82e38f04baec', 'fsh_jns_waist', 'Waist Size (Inches)', 'select'::attr_type, true, true, true, 4, ARRAY['30 Inches', '32 Inches', '34 Inches', '36 Inches', '38 Inches', '40 Inches', '42 Inches']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5728634a-de0a-4deb-a6bc-a1308161f144', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'a232dc1d-b950-4881-ab0e-82e38f04baec', 'fsh_jns_stretch', 'Stretch Elasticity', 'select'::attr_type, true, true, true, 5, ARRAY['Comfort Stretch (2% Elastane)', '100% Rigid Non-Stretch Denim', 'High Stretch Flex']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('09472e0d-ab4d-4b6f-a105-155c68e579e6', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'fffdd0d6-75a6-4cbf-a89a-6084cb7bb180', 'a232dc1d-b950-4881-ab0e-82e38f04baec', 'fsh_jns_closure', 'Fly Closure', 'select'::attr_type, false, true, true, 6, ARRAY['Zipper Fly with Top Button', 'Classic Button Fly']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('adb4e3ff-16df-4fe3-a5ed-996831690c89', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', '19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'fsh_mhd_style', 'Outerwear Style', 'select'::attr_type, true, true, true, 1, ARRAY['Pullover Kangaroo Hoodie', 'Full-Zip Fleece Jacket', 'Varsity Letterman Jacket', 'Classic Bomber Jacket']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c46f256d-fc21-42be-a447-98e4a6f8828c', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', '19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'fsh_mhd_material', 'Fabric Composition', 'select'::attr_type, true, true, true, 2, ARRAY['80% Cotton / 20% Polyester Heavy Fleece', '100% French Terry Cotton', 'Thermal Sherpa-Lined Fleece', 'Nylon Shell with Quilted Lining']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8379557f-ca2d-4e33-affb-86c31ebcf1a2', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', '19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'fsh_mhd_size', 'Size', 'select'::attr_type, true, true, true, 3, ARRAY['Small', 'Medium', 'Large', 'XL', '2XL', '3XL']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8ecb3647-9704-40a5-aae7-964fb94dac26', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', '19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'fsh_mhd_fit', 'Fit Silhouette', 'select'::attr_type, false, true, true, 4, ARRAY['Relaxed Drop-Shoulder Fit', 'Standard Athletic Fit', 'Oversized Street Fit']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7da9be8a-0fa3-4fa6-af8e-02f01d6ec082', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', '19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'fsh_mhd_color', 'Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Jet Black', 'Heather Grey', 'Navy Blue', 'Forest Green', 'Burgundy', 'Earth Beige']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a02f993a-d4ca-42b2-ade8-47b2fd92eba5', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', 'c8489b17-896e-4e4d-a189-79368838a7f2', '19afcb07-6119-4fe4-a0f4-1b3d42e2a2c6', 'fsh_mhd_hood', 'Hood & Pocket', 'select'::attr_type, false, true, true, 6, ARRAY['Double-Layer Hood with Thick Drawstring', 'Single Hood Kangaroo Pocket', 'Collarless Bomber (Ribbed Neck)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4c390bc7-c9f8-4fd4-ab93-09801a1e0ca0', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', '3486afde-5215-428c-aa95-2155cffadb3e', 'fsh_cap_style', 'Cap Traditional Style', 'select'::attr_type, true, true, true, 1, ARRAY['Fila Gobi (Round Foldable)', 'Abeti-Aja (Dog-Eared Flap Cap)', 'Hand-Embroidered Hausa / Fulani Kufi', 'Feathered Igbo Chief Cap (Ozo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b8aa3f33-b6f5-4a6c-a822-ed5b8cd041ae', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', '3486afde-5215-428c-aa95-2155cffadb3e', 'fsh_cap_fabric', 'Textile Material', 'select'::attr_type, true, true, true, 2, ARRAY['Authentic Hand-Woven Aso-Oke', 'Damask Brocade with Thread Embroidery', 'Velvet with Metallic Gold Thread', 'Wool Felt (Red Chief Cap)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('87847359-a4b4-4f59-a1c4-7cf2b83f85e4', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', '3486afde-5215-428c-aa95-2155cffadb3e', 'fsh_cap_size', 'Head Circumference / Size', 'select'::attr_type, true, true, true, 3, ARRAY['Size 21.5 Inches (Small)', 'Size 22.0 Inches (Medium)', 'Size 22.5 Inches (Standard Large)', 'Size 23.0 - 23.5 Inches (XL)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8f8e577d-6f55-4d6a-acc0-127b7cfb33f7', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', '3486afde-5215-428c-aa95-2155cffadb3e', 'fsh_cap_embroidery', 'Embroidery Detail', 'select'::attr_type, false, true, true, 4, ARRAY['Full Surface Dense Embroidery', 'Crown & Rim Geometric Embroidery', 'Minimalist Band Accent', 'Plain Solid Texture']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2a239857-5e1a-48fe-a4ca-0d561f243692', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', '3486afde-5215-428c-aa95-2155cffadb3e', 'fsh_cap_color', 'Primary Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Pure White with Silver Thread', 'Royal Blue with Gold', 'Wine / Burgundy', 'Deep Black with Metallic Accents', 'Emerald Green', 'Red (Coral Wedding)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b089dcce-0e54-417c-a4c0-bfa5e299e65a', 'd38fcadd-014f-4e3a-9fc2-65e432d6f325', '2cc925e9-3c13-4204-aadb-b549c1438173', '3486afde-5215-428c-aa95-2155cffadb3e', 'fsh_cap_structure', 'Cap Structure', 'select'::attr_type, false, true, true, 6, ARRAY['Stiff Hand-Shaped Structure', 'Soft Foldable Heritage Fabric']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('026a44ce-70e9-4d28-a785-d51936d60fd3', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '3796cb27-584e-4855-abf6-f9b143d6cf60', 'fsh_ajmp_leg', 'Leg Silhouette', 'select'::attr_type, true, true, true, 1, ARRAY['Palazzo Wide Leg', 'Slim Tapered Cigarette Leg', 'Flared Bell-Bottom', 'Culotte Cropped Wide Leg']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fa6c3daa-10aa-441b-a602-0c459e3abcbb', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '3796cb27-584e-4855-abf6-f9b143d6cf60', 'fsh_ajmp_neckline', 'Neckline & Bodice', 'select'::attr_type, true, true, true, 2, ARRAY['Sweetheart Boned Corset Top', 'Deep V-Neck Wrap Front', 'One-Shoulder Statement Asymmetric', 'High Halter Neck', 'Collared Button-Front']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('05b07326-8706-488e-a679-83d7aa4d031c', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '3796cb27-584e-4855-abf6-f9b143d6cf60', 'fsh_ajmp_sleeve', 'Sleeve Style', 'select'::attr_type, false, true, true, 3, ARRAY['Sleeveless', 'Dramatic Puff Balloon Sleeves', 'Long Fitted Sleeves', 'Cape Overlay Sleeves']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('89c93086-7126-4fe0-ab28-2c5dfeac39eb', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '3796cb27-584e-4855-abf6-f9b143d6cf60', 'fsh_ajmp_size', 'Available Sizes (UK)', 'select'::attr_type, true, true, true, 4, ARRAY['UK 8', 'UK 10', 'UK 12', 'UK 14', 'UK 16', 'UK 18-20', 'Custom Tailored']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e2267f44-934b-47a9-a6e7-d02b4ed04829', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '3796cb27-584e-4855-abf6-f9b143d6cf60', 'fsh_ajmp_belt', 'Waist Detailing', 'select'::attr_type, false, true, true, 5, ARRAY['Detachable Matching Fabric Belt', 'Fixed Contrast Cummerbund Waist', 'Elastic Smocked Waistline']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1d392c50-9cc2-4094-a2ad-9d648e45f1af', '9d5353ae-e158-4d30-b1d7-d03761530165', '51533ab0-ebc6-4121-9060-bfcb19b6efe8', '3796cb27-584e-4855-abf6-f9b143d6cf60', 'fsh_ajmp_print', 'Print Palette', 'select'::attr_type, true, true, true, 6, ARRAY['Vibrant Multi-color Tribal', 'Blue & Gold Royal Motifs', 'Earth Tone Brown & Yellow', 'Red & Black Geometric']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9d3ca6e4-93b4-4808-ab18-2b3fb0666722', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'ec7c2861-b0fd-429f-af6c-87a27fce78f2', 'fsh_wbls_fabric', 'Blouse Fabric', 'select'::attr_type, true, true, true, 1, ARRAY['Crepe Silk / Satin Silk', 'Chiffon with Breathable Cami', '100% Poplin Cotton', 'Textured Jacquard Polyester']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('20a2c2e4-ef0d-4eb1-ad43-4fe4b0105607', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'ec7c2861-b0fd-429f-af6c-87a27fce78f2', 'fsh_wbls_neckline', 'Neckline Detail', 'select'::attr_type, true, true, true, 2, ARRAY['Pussy-Bow Tie Neck', 'V-Neck Collar', 'Mandarin Band Neck', 'Round Pleated Neck', 'Spread Work Collar']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b287771e-c102-41fe-ad92-8fa492d78864', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'ec7c2861-b0fd-429f-af6c-87a27fce78f2', 'fsh_wbls_sleeve', 'Sleeve Length & Cuff', 'select'::attr_type, true, true, true, 3, ARRAY['Long Sleeve with Button Cuff', 'Three-Quarter Bell Sleeve', 'Short Sleeve Flared', 'Sleeveless Shell Top']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('720f7c1b-ed3e-48bf-adb8-6f33caa472c0', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'ec7c2861-b0fd-429f-af6c-87a27fce78f2', 'fsh_wbls_fit', 'Fit Profile', 'select'::attr_type, false, true, true, 4, ARRAY['Fitted Tailored Cut', 'Flowing Relaxed Drape', 'Peplum Structured Waist']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('19774b91-7a55-43c9-a394-562105d2f32b', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'ec7c2861-b0fd-429f-af6c-87a27fce78f2', 'fsh_wbls_size', 'Size (UK)', 'select'::attr_type, true, true, true, 5, ARRAY['UK 8', 'UK 10', 'UK 12', 'UK 14', 'UK 16', 'UK 18', 'UK 20']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f0c00cc8-2035-4de0-abfa-d2e84772d1b0', '9d5353ae-e158-4d30-b1d7-d03761530165', '06763ea4-f336-44af-bdc0-7f7e632867e6', 'ec7c2861-b0fd-429f-af6c-87a27fce78f2', 'fsh_wbls_color', 'Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Crisp Pure White', 'Ivory / Cream', 'Sky Blue', 'Blush Pink', 'Emerald Green', 'Wine / Burgundy', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e985ddcc-7c5d-44f2-ad9e-a4eac497adf8', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'beb367d8-a83d-442c-ac54-e7d611558ffb', 'fsh_trdb_tradition', 'Cultural Style & Origin', 'select'::attr_type, true, true, true, 1, ARRAY['Igbo Traditional Bridal (George Wrapper + Blouse)', 'Yoruba Bridal (Komole / Hand-Woven Aso-Oke)', 'Edo Bridal (Velvet Regalia + Coral Beads)', 'Hausa/Fulani Bridal (Atampa / Brocade Robe)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a4f32a70-0b06-44fa-ac52-46391e167973', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'beb367d8-a83d-442c-ac54-e7d611558ffb', 'fsh_trdb_material', 'Luxury Fabric', 'select'::attr_type, true, true, true, 2, ARRAY['Intorica Beaded George Fabric', 'Handwoven Metallic Lurex Aso-Oke', 'Heavy Beaded Net & French Lace', 'Pure Silk Velvet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6c4e2c63-5ef3-4854-a500-b7e14b818a52', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'beb367d8-a83d-442c-ac54-e7d611558ffb', 'fsh_trdb_stonework', 'Beading & Stonework', 'select'::attr_type, true, true, true, 3, ARRAY['Full Body Swarovski Stones & Pearls', 'Intricate Floral Cut-Glass Beadwork', 'Metallic Gold Zari Thread Embroidery']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b7ab1041-5a2c-4557-a5c9-27b79644430f', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'beb367d8-a83d-442c-ac54-e7d611558ffb', 'fsh_trdb_pieces', 'Items Included in Set', 'select'::attr_type, true, true, true, 4, ARRAY['Complete 3-Piece Set (Blouse + 2 Wrappers + Gele)', 'Full Bride & Groom Matching Couple Set', 'Wrapper & Blouse Duo Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c758139c-581e-401b-ab71-672c1cd7a842', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'beb367d8-a83d-442c-ac54-e7d611558ffb', 'fsh_trdb_size', 'Size / Tailoring', 'select'::attr_type, true, true, true, 5, ARRAY['Custom Bespoke Made-to-Measure', 'Standard UK 10-12', 'Standard UK 14-16', 'Unstitched Fabric Set Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('67b3bfdd-b599-4ef8-acd6-815d776956e2', '9d5353ae-e158-4d30-b1d7-d03761530165', 'e95d2cba-c6f1-4c9e-acaa-913c372599e5', 'beb367d8-a83d-442c-ac54-e7d611558ffb', 'fsh_trdb_color', 'Bridal Colour Theme', 'select'::attr_type, true, true, true, 6, ARRAY['Champagne Gold / Peach', 'Royal Emerald Green', 'Wine / Burgundy & Gold', 'Cobalt Royal Blue', 'Coral Orange & Gold', 'Pure White & Silver']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a1377715-a6ea-46c3-a11d-fed961da599d', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'd0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', 'fsh_cshm_wool_grade', 'Wool & Cashmere Grade', 'select'::attr_type, true, true, true, 1, ARRAY['Super 180s Pure Cashmere Wool', 'Super 150s Wool-Cashmere Blend', 'Super 120s Year-Round Wool', 'Poly-Wool Durable Senator Fabric']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('340d1d9f-9f79-4545-a473-76b8988e2bbf', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'd0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', 'fsh_cshm_length', 'Cut Length', 'select'::attr_type, true, true, true, 2, ARRAY['4 Yards (Full Senator / 2-Piece Suit)', '3.5 Yards (Standard Senator)', '2.5 Yards (Trousers & Waistcoat)', 'Full 30-Yard Roll (Wholesale)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e48fcadc-71b8-45c2-a89f-b04254c8c844', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'd0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', 'fsh_cshm_weave', 'Weave Pattern', 'select'::attr_type, true, true, true, 3, ARRAY['Solid Smooth Matte Weave', 'Subtle Herringbone Weave', 'Fine Sharkskin / Birdseye', 'Pinstripe Pattern']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0dc98ae2-385d-44ab-a958-af0460f997d3', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'd0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', 'fsh_cshm_width', 'Fabric Width (Inches)', 'select'::attr_type, false, true, true, 4, ARRAY['58 - 60 Inches Double Width', '54 Inches Standard']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2644c33f-328a-4cbf-a8d5-593482b263a2', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'd0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', 'fsh_cshm_color', 'Fabric Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Midnight Navy Blue', 'Charcoal Dark Grey', 'Jet Black', 'Wine / Deep Oxblood', 'Coffee / Chocolate Brown', 'Forest Green']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3e54ebd4-6ebb-4cc1-a22d-bdb43a9ca94c', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '5470640e-5eff-4e39-b0b0-2c151c3d6065', 'd0b203bc-a306-4eb1-a57e-bd9ffe4aeffa', 'fsh_cshm_origin', 'Mill Country of Origin', 'select'::attr_type, false, true, true, 6, ARRAY['Italy (Biella Mills)', 'United Kingdom (Huddersfield)', 'Turkey Premium Grade', 'India / China High Blend']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('07724345-9c21-48bc-a509-9460bba7d19a', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'e85ba141-2541-418b-abf5-45096e7cdade', 'fsh_asooke_type', 'Aso-Oke Weave Type', 'select'::attr_type, true, true, true, 1, ARRAY['Metallic Lurex Shiny Aso-Oke', 'Heavy Plain Hand-Loomed Cotton Aso-Oke', 'Net / Perforated Lace Aso-Oke', 'Jawu / Cut-Out Traditional Weave']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2fa5ba02-bd8c-4a8a-a7a4-f534cc1ebb43', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'e85ba141-2541-418b-abf5-45096e7cdade', 'fsh_asooke_pieces', 'Components in Set', 'select'::attr_type, true, true, true, 2, ARRAY['Complete 3-Piece: Gele (Head-Tie) + Ipele (Shoulder Sash) + Fila Cap', 'Gele + Ipele Duo Only', 'Gele Only (Ready-to-Wear Autogele)', 'Fila Cap Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5e80851c-dc77-4611-a87b-4727e11a6139', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'e85ba141-2541-418b-abf5-45096e7cdade', 'fsh_asooke_stoning', 'Stonework & Embellishment', 'select'::attr_type, false, true, true, 3, ARRAY['Embellished with Swarovski Stones & Pearls', 'Subtle Rhinestone Scatter', 'No Stones (Pure Textured Thread)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c815af15-4efa-4eba-a124-1df91e476615', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'e85ba141-2541-418b-abf5-45096e7cdade', 'fsh_asooke_autogele', 'Pre-Tied Autogele Style', 'boolean'::attr_type, false, true, true, 4, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cffe95cd-7388-44d5-a191-178c33f93cff', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'e85ba141-2541-418b-abf5-45096e7cdade', 'fsh_asooke_color', 'Colour Palette', 'select'::attr_type, true, true, true, 5, ARRAY['Royal Emerald Green & Gold', 'Champagne Gold / Rose Gold', 'Deep Wine / Burgundy & Silver', 'Royal Blue & Gold', 'Lilac & Silver', 'White & Gold Royal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8755818c-3c5b-4fc3-a930-2db45c2c414a', '9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', 'bd424986-0cdc-43e9-a8e5-d82ae6a346da', 'e85ba141-2541-418b-abf5-45096e7cdade', 'fsh_asooke_origin', 'Weaving Origin', 'select'::attr_type, false, true, true, 6, ARRAY['Oyo / Iseyin Authentic Handloom', 'Ilorin Traditional Loom', 'Factory Machine-Woven']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('77b133dd-a097-4da2-a8b4-505fbe8371ab', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'd8f98903-0bf0-42c2-af23-22949f1cff87', 'fsh_mlf_style', 'Loafer Style', 'select'::attr_type, true, true, true, 1, ARRAY['Tassel Loafer', 'Classic Penny Loafer', 'Horsebit Metal Buckle Loafer', 'Belgian Suede Loafer', 'Venetian Plain Slip-On']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('88771291-5fe2-4a27-a0e3-052aeafbcb95', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'd8f98903-0bf0-42c2-af23-22949f1cff87', 'fsh_mlf_upper', 'Upper Material', 'select'::attr_type, true, true, true, 2, ARRAY['Full-Grain Calf Leather', 'Supple Suede Calfskin', 'Patent Glossy Leather', 'Exotic Embossed (Crocodile / Snake Print)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ef5c759f-dcc2-422e-a621-7fe4147f3c4a', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'd8f98903-0bf0-42c2-af23-22949f1cff87', 'fsh_mlf_sole', 'Sole Type', 'select'::attr_type, true, true, true, 3, ARRAY['Leather Sole with Rubber Grip Island', 'All-Leather Stacked Heel Sole', 'Flexible Driving Rubber Sole']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1a7a5f4d-1086-4c44-aac7-3b47248825b0', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'd8f98903-0bf0-42c2-af23-22949f1cff87', 'fsh_mlf_size', 'Shoe Size (EU)', 'select'::attr_type, true, true, true, 4, ARRAY['EU 40', 'EU 41', 'EU 42', 'EU 43', 'EU 44', 'EU 45', 'EU 46', 'EU 47']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('55f178f2-c430-4aec-a478-e25fdc6df019', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'd8f98903-0bf0-42c2-af23-22949f1cff87', 'fsh_mlf_color', 'Leather Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Classic Black', 'Cognac Tan Brown', 'Oxblood / Wine Patina', 'Dark Chocolate Brown', 'Midnight Navy Suede']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c70d506c-4ae4-45b1-ae85-64f791d85792', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7b15f429-fd9f-4c75-9b52-2300d2e2bf51', 'd8f98903-0bf0-42c2-af23-22949f1cff87', 'fsh_mlf_lining', 'Insole & Lining', 'select'::attr_type, false, true, true, 6, ARRAY['Soft Breathable Cowhide Leather Lining', 'Padded Arch Support Memory Foam Insole']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('25879231-449e-4cf1-a644-1432b599b00c', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'fsh_whl_style', 'Heel Style', 'select'::attr_type, true, true, true, 1, ARRAY['Pointed-Toe Stiletto Pump', 'Chunky Block Heel Sandal', 'Platform Party Heels', 'Kitten Heel Mule', 'Strappy Ankle-Tie Sandal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fbb6d6e7-9148-433b-a1be-603b2adf6547', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'fsh_whl_height', 'Heel Height (Inches)', 'select'::attr_type, true, true, true, 2, ARRAY['Low Heel (1.5" - 2.0")', 'Mid Heel (2.5" - 3.0")', 'High Heel (3.5" - 4.0")', 'Sky-High Platform (4.5"+)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f570c2c1-b0ef-4056-ac07-74429114448d', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'fsh_whl_upper', 'Upper Finish', 'select'::attr_type, true, true, true, 3, ARRAY['Patent Glossy Leather', 'Satin Fabric with Crystal Brooch', 'Suede Velvet Soft Touch', 'Metallic Mirror Leather (Gold/Silver)', 'Clear Perspex / PVC Strap']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('75aa358e-dee2-435e-afd6-1ddcd001e4db', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'fsh_whl_size', 'Shoe Size (EU)', 'select'::attr_type, true, true, true, 4, ARRAY['EU 36 (UK 3)', 'EU 37 (UK 4)', 'EU 38 (UK 5)', 'EU 39 (UK 6)', 'EU 40 (UK 7)', 'EU 41 (UK 8)', 'EU 42 (UK 9)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5e4c8c09-bc03-4970-a053-838067757f31', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'fsh_whl_color', 'Heel Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Nude / Blush (Leg-Lengthening)', 'Metallic Gold', 'Metallic Silver', 'Jet Black', 'Ruby Red', 'Emerald Green']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('71a7f6ee-3b9b-4220-ac87-ad33147772a9', 'ccd5184a-7681-4808-86fc-4455db85a21e', 'c0d24231-c355-4dc1-ac24-bc81b60bf196', 'c83d3ee2-717d-4fac-a31e-dcace0d1090c', 'fsh_whl_toe', 'Toe Shape', 'select'::attr_type, false, true, true, 6, ARRAY['Sharp Pointed Toe', 'Square Open Toe', 'Round Peep Toe', 'Almond Closed Toe']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c7606324-32b5-4eeb-a2ef-ce458e858bab', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', '6cd1147a-888c-4e80-afbe-9710d46200c4', 'fsh_haf_leather', 'Leather Type', 'select'::attr_type, true, true, true, 1, ARRAY['Genuine Full-Grain Cowhide Leather', 'Ostrich Embossed Leather', 'Crocodile Texture Genuine Leather', 'Soft Suede Velvet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('547a5545-a3b0-431e-ab4f-ac4426ca6971', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', '6cd1147a-888c-4e80-afbe-9710d46200c4', 'fsh_haf_toe', 'Toe Profile', 'select'::attr_type, true, true, true, 2, ARRAY['Sharp Pointed Northern Cut', 'Square Chiseled Toe', 'Soft Curved Round Toe']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('71352ae3-753d-4eb9-a37d-8b65895ceb3c', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', '6cd1147a-888c-4e80-afbe-9710d46200c4', 'fsh_haf_sole', 'Sole Material', 'select'::attr_type, true, true, true, 3, ARRAY['Durable Tyre Rubber Sole (Anti-Slip)', 'Handcrafted Leather Sole', 'Hard Composite Sole']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e851abfb-3b4c-4464-a877-9e17d1413b53', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', '6cd1147a-888c-4e80-afbe-9710d46200c4', 'fsh_haf_size', 'Shoe Size (EU)', 'select'::attr_type, true, true, true, 4, ARRAY['EU 40', 'EU 41', 'EU 42', 'EU 43', 'EU 44', 'EU 45', 'EU 46']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c36066fc-1227-43b2-a8db-0d8a13344d3f', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', '6cd1147a-888c-4e80-afbe-9710d46200c4', 'fsh_haf_embroidery', 'Surface Embroidery & Accents', 'select'::attr_type, false, true, true, 5, ARRAY['Hand-Stitched Thread Detailing', 'Metal Bit / Buckle Accent', 'Plain Clean Minimalist Finish']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('624b8989-318d-4a68-a7af-c1ef183857c6', 'ccd5184a-7681-4808-86fc-4455db85a21e', '7ed0d6b0-43df-42c6-81a9-7a120e638557', '6cd1147a-888c-4e80-afbe-9710d46200c4', 'fsh_haf_color', 'Leather Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Classic Black', 'Rich Tan / Cognac', 'Dark Chocolate Brown', 'Oxblood / Wine', 'Royal Blue / Navy']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('38688186-8ba8-409b-a9ff-818e30c029f2', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'e6c2b1f6-0764-49ee-a92a-392dd5021957', 'fsh_brf_leather', 'Leather Quality', 'select'::attr_type, true, true, true, 1, ARRAY['Full-Grain Cowhide Leather', 'Top-Grain Crazy Horse Vintage Leather', 'Smooth Saffiano Water-Resistant Leather', 'High-Grade PU Synthetic Leather']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('99f67f2f-e076-4bb4-ac16-9529ef5c8d96', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'e6c2b1f6-0764-49ee-a92a-392dd5021957', 'fsh_brf_laptop_size', 'Laptop Compartment Size', 'select'::attr_type, true, true, true, 2, ARRAY['Fits up to 14.0" Laptop', 'Fits up to 15.6" Laptop (Standard)', 'Fits up to 17.3" Large Laptop']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a3169b9c-b63a-4fc4-a2cb-e766cd2dbb88', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'e6c2b1f6-0764-49ee-a92a-392dd5021957', 'fsh_brf_strap', 'Carrying Straps', 'select'::attr_type, true, true, true, 3, ARRAY['Dual Top Handles + Detachable Padded Shoulder Strap', 'Briefcase Top Handle Only', 'Luggage Trolley Sleeve Attached']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e28923cf-d41e-4f63-a1e3-5ea314a5df0f', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'e6c2b1f6-0764-49ee-a92a-392dd5021957', 'fsh_brf_closure', 'Main Closure', 'select'::attr_type, false, true, true, 4, ARRAY['Dual Heavy-Duty Metal Zippers', 'Front Flap with Push-Lock Clasps', 'Combination Lock Flap Closure']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9cedce11-d8ae-4908-a62f-18931cceb8e7', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'e6c2b1f6-0764-49ee-a92a-392dd5021957', 'fsh_brf_color', 'Leather Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Dark Coffee / Chocolate Brown', 'Jet Black', 'Vintage Cognac / Amber Tan', 'Midnight Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1e92dd00-7b39-4079-a63c-9e6f41cc8cf5', '34537d33-af4e-4193-b340-55836cd3e5ea', 'e20e25e4-12b3-41d4-9d0d-e56937c1ae7d', 'e6c2b1f6-0764-49ee-a92a-392dd5021957', 'fsh_brf_pockets', 'Internal Organization', 'select'::attr_type, false, true, true, 6, ARRAY['Multi-Pocket Organizer (Pen Slots + Phone + Tablet Sleeve)', 'Triple Compartment Document Divider']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7ede641f-010f-4b57-aae1-5185a72d31eb', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'ed604227-3e93-47bd-aa8f-fe79b910799a', 'fsh_blt_leather', 'Belt Leather Construction', 'select'::attr_type, true, true, true, 1, ARRAY['100% Solid Full-Grain Cowhide (Single Piece)', 'Top-Grain Genuine Leather', 'Reversible Dual-Layer Leather (Black/Brown)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e86628a2-bf93-4fe9-a1af-a2ad8c050618', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'ed604227-3e93-47bd-aa8f-fe79b910799a', 'fsh_blt_buckle', 'Buckle Mechanism', 'select'::attr_type, true, true, true, 2, ARRAY['Auto-Lock Ratchet Buckle (Holeless)', 'Classic Single-Prong Pin Buckle', 'Reversible Rotating Buckle (Swivel)', 'Plate / Statement H-Buckle']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8355ea47-1cd4-4a52-ab2d-610fb8f62183', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'ed604227-3e93-47bd-aa8f-fe79b910799a', 'fsh_blt_width', 'Belt Width (mm)', 'select'::attr_type, true, true, true, 3, ARRAY['30mm - 32mm (Formal Suit Slacks)', '35mm (Standard Universal)', '38mm - 40mm (Casual Denim / Chinos)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f27fc13b-3f15-4cbd-aa91-a26486ddf167', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'ed604227-3e93-47bd-aa8f-fe79b910799a', 'fsh_blt_waist', 'Waist Size Range (Inches)', 'select'::attr_type, true, true, true, 4, ARRAY['30 - 34 Inches (Small)', '35 - 38 Inches (Medium)', '39 - 42 Inches (Large)', '43 - 48 Inches (XL/XXL)', 'Custom Trim-to-Fit (Up to 48")']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f8be98f4-a5ae-47f6-ad1f-584c08c705d4', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'ed604227-3e93-47bd-aa8f-fe79b910799a', 'fsh_blt_buckle_finish', 'Buckle Hardware Finish', 'select'::attr_type, false, true, true, 5, ARRAY['Brushed Gunmetal', 'Polished Silver / Chrome', 'Glossy Gold Finish', 'Matte Black Ceramic']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4d94ddbc-fa8b-4621-aceb-eb4fd08a91bf', '34537d33-af4e-4193-b340-55836cd3e5ea', 'b7efc64e-53f5-4160-af0a-76d3d728f792', 'ed604227-3e93-47bd-aa8f-fe79b910799a', 'fsh_blt_color', 'Leather Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Classic Black', 'Dark Brown / Mocha', 'Cognac Tan', 'Reversible Black & Brown (2-in-1)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1ae2177f-7b9f-4fc0-acd0-9a5dafcb17fd', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'a3fce77f-521b-4723-a9e1-82257ca0853b', 'fsh_gld_karat', 'Gold Purity / Karat', 'select'::attr_type, true, true, true, 1, ARRAY['18K Yellow Gold (750 Purity)', '24K Solid Pure Gold (999)', '14K Durable Fine Gold', '18K White Gold', '18K Rose Gold']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0084cd70-7432-4cae-acb4-754f5d5edf8f', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'a3fce77f-521b-4723-a9e1-82257ca0853b', 'fsh_gld_chain_style', 'Chain Link Style', 'select'::attr_type, true, true, true, 2, ARRAY['Miami Cuban Link Chain', 'Diamond-Cut Rope Chain', 'Franco / Box Link Chain', 'Figaro Chain', 'Wheat / Palm Link Chain']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8b71ab39-4437-4324-a05d-2dbf0827071f', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'a3fce77f-521b-4723-a9e1-82257ca0853b', 'fsh_gld_length', 'Chain Length (Inches)', 'select'::attr_type, true, true, true, 3, ARRAY['18 Inches (Choker / Collar)', '20 Inches (Mid-Collarbone)', '22 Inches (Standard Mens)', '24 Inches (Chest Level)', '26 - 28 Inches (Long Pendant)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6e0ab72c-3424-4c51-ae5e-2291735c60f6', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'a3fce77f-521b-4723-a9e1-82257ca0853b', 'fsh_gld_width_mm', 'Chain Width (mm)', 'select'::attr_type, true, true, true, 4, ARRAY['2mm - 3mm (Subtle & Elegant)', '4mm - 6mm (Standard Everyday)', '8mm - 10mm (Bold Statement)', '12mm+ (Heavy Luxury Cuban)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('28ca8ac2-4f84-4be4-a131-61bc28723d69', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'a3fce77f-521b-4723-a9e1-82257ca0853b', 'fsh_gld_stones', 'Stone Inlay / Diamonds', 'select'::attr_type, false, true, true, 5, ARRAY['VS1/VVS Clarity Natural Diamonds', 'Moissanite Diamond Tester Passing', 'No Stones (Pure Polished Gold)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7f07ff63-40f3-43b2-aab1-f7debfe4923f', 'd9d749df-6a74-4878-9670-7aeb015d0666', '80b4fdc0-07d4-4459-8afd-92c703e16adf', 'a3fce77f-521b-4723-a9e1-82257ca0853b', 'fsh_gld_certificate', 'Appraisal & Certificate', 'select'::attr_type, false, true, true, 6, ARRAY['Includes Certificate of Authenticity & Assay Mark', 'Store Warranty & Gold Testing Certificate']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b54378b1-faa8-4b64-ab13-f83968f9ef7a', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', '4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'fsh_sng_frame_style', 'Frame Silhouette', 'select'::attr_type, true, true, true, 1, ARRAY['Classic Aviator Teardrop', 'Wayfarer Square Frame', 'Oversized Shield Sunglasses', 'Cat-Eye Dramatic Frame', 'Round Vintage Steampunk']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d44e80a2-0d4e-4edf-a973-c3a6b4e11719', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', '4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'fsh_sng_lens_tech', 'Lens Optical Protection', 'select'::attr_type, true, true, true, 2, ARRAY['UV400 Polarized (Anti-Glare)', 'Non-Polarized 100% UV Protection', 'Gradient Tint UV400', 'Photochromic Auto-Darkening Lenses']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('728cdeaa-4243-4cf7-a5d3-e85e3dc28bb5', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', '4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'fsh_sng_frame_mat', 'Frame Material', 'select'::attr_type, true, true, true, 3, ARRAY['Acetate High-Density Plastic', 'Aviation Titanium Metal', 'Stainless Steel Wire Frame', 'Lightweight Polycarbonate']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8d835067-fbef-45c6-a236-9f7d11c57e79', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', '4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'fsh_sng_lens_color', 'Lens Tint / Colour', 'select'::attr_type, true, true, true, 4, ARRAY['Dark Charcoal Grey', 'Warm Amber Brown / Bronze', 'Green G-15 Classic', 'Silver / Blue Mirror Polarized', 'Gradient Black to Clear']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4cc50085-f972-470c-a3a7-d9c35fd7927d', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', '4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'fsh_sng_frame_color', 'Frame Finish & Colour', 'select'::attr_type, true, true, true, 5, ARRAY['Glossy Black', 'Tortoiseshell / Havana Pattern', 'Polished Gold Metal', 'Matte Black', 'Silver / Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('19d92a7a-0ce0-4725-afb9-c8c6f8052fcd', 'd9d749df-6a74-4878-9670-7aeb015d0666', '275a360f-1c39-4625-aa70-7f0ba7a0ddee', '4134f4c2-9b54-4a5c-a01f-bb9b3ad2c423', 'fsh_sng_case', 'Included Accessories', 'select'::attr_type, false, true, true, 6, ARRAY['Includes Hard Leather Case & Microfiber Cloth', 'Protective Pouch & Testing Card']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, unit = EXCLUDED.unit, is_active = true, updated_at = now();

-- =========================================================================
-- WORKSTREAM A: INSERT ELECTRONICS ATTRIBUTES (EXACTLY 6 PER FAMILY FOR 86 FAMILIES)
-- =========================================================================

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('32aaef40-04c2-42c2-a7e6-6a0f663aab16', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '37dcbb56-5262-4444-91ba-5b75795ad636', 'el_5g_cpe_mobile_broadband_modems_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ea7f8469-9512-4e8d-ab2d-99d4dee6abe1', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '37dcbb56-5262-4444-91ba-5b75795ad636', 'el_5g_cpe_mobile_broadband_modems_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c76fe2cd-b292-461d-a987-cb5a8d92bd59', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '37dcbb56-5262-4444-91ba-5b75795ad636', 'el_5g_cpe_mobile_broadband_modems_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8ae439a4-834f-48d2-a9ce-2dd23bae6c92', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '37dcbb56-5262-4444-91ba-5b75795ad636', 'el_5g_cpe_mobile_broadband_modems_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2943e5a1-a76c-4de7-a494-f53f9add3828', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '37dcbb56-5262-4444-91ba-5b75795ad636', 'el_5g_cpe_mobile_broadband_modems_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('74d87f2c-c940-4876-a764-41975dd63e72', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '37dcbb56-5262-4444-91ba-5b75795ad636', 'el_5g_cpe_mobile_broadband_modems_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('14eb31d0-5866-4a24-a56c-eb7e13ada291', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '2da71351-db36-4917-9428-b0c072490608', 'el_business_home_projectors_lumens', 'Brightness (ANSI Lumens)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 1,000 Lumens', '1,000 - 2,500 Lumens', '3,000 - 4,500 Lumens', '5,000+ High Brightness Lumens']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f8685624-77c9-43b1-a290-f4d5b80efadf', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '2da71351-db36-4917-9428-b0c072490608', 'el_business_home_projectors_resolution', 'Native Resolution', 'select'::attr_type, true, true, true, 2, ARRAY['4K UHD (3840 x 2160)', 'Native 1080p Full HD', 'WXGA / 720p HD', 'Laser 4K HDR']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5b4b46aa-bc48-4609-a0ed-605e899efea8', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '2da71351-db36-4917-9428-b0c072490608', 'el_business_home_projectors_light_source', 'Light Source Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Laser Light Source (20,000+ Hrs)', 'LED Solid State', 'High-Pressure Lamp Bulb']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('11be0fce-ebff-4c2e-a331-e8a76b9dc7c2', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '2da71351-db36-4917-9428-b0c072490608', 'el_business_home_projectors_screen_size', 'Max Projected Screen Size', 'select'::attr_type, false, true, true, 4, ARRAY['Up to 100 Inches', 'Up to 150 Inches', 'Up to 300 Inches Large Screen']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('75af42f9-96d3-4500-a026-754d8c1f8c09', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '2da71351-db36-4917-9428-b0c072490608', 'el_business_home_projectors_connectivity', 'Wireless & Smart OS', 'select'::attr_type, false, true, true, 5, ARRAY['Built-in Android TV / Smart OS', 'Wireless Screen Mirroring + Wi-Fi', 'HDMI & USB Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fee4c360-57b0-4698-aaa8-4c4e4fd70002', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '2da71351-db36-4917-9428-b0c072490608', 'el_business_home_projectors_throw_ratio', 'Throw Distance Type', 'select'::attr_type, true, true, true, 6, ARRAY['Ultra Short Throw (UST Laser TV)', 'Short Throw', 'Standard Long Throw']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4a189300-4dd8-4fa9-aa74-dd57d9395955', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'd336e7ee-79b6-4ca2-8373-d701dbc18266', 'el_computer_keyboards_mice_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cce466a7-76f0-47f9-aea7-0ee853a563e6', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'd336e7ee-79b6-4ca2-8373-d701dbc18266', 'el_computer_keyboards_mice_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1d9043c2-7dca-4e4c-a7e8-21fe6a9d5216', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'd336e7ee-79b6-4ca2-8373-d701dbc18266', 'el_computer_keyboards_mice_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2aa7475a-0262-41af-aed6-ed4b3ff7f257', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'd336e7ee-79b6-4ca2-8373-d701dbc18266', 'el_computer_keyboards_mice_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3d8dfe39-0150-419c-a8fa-6507238854f3', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'd336e7ee-79b6-4ca2-8373-d701dbc18266', 'el_computer_keyboards_mice_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('580dcf6b-21e7-4598-a0d6-0d030d0dc0e0', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'd336e7ee-79b6-4ca2-8373-d701dbc18266', 'el_computer_keyboards_mice_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e515fd4a-777c-473e-a925-19a3293a2521', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', '2573e207-47e3-4fbb-b726-418fc42d1e1f', 'el_ethernet_network_switches_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8806aa9a-1878-4556-a684-6abab950346b', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', '2573e207-47e3-4fbb-b726-418fc42d1e1f', 'el_ethernet_network_switches_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('249ebf2f-e92a-498a-a41c-c3cb3abc2849', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', '2573e207-47e3-4fbb-b726-418fc42d1e1f', 'el_ethernet_network_switches_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2e65584c-9710-4329-ab7b-f81c1277270e', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', '2573e207-47e3-4fbb-b726-418fc42d1e1f', 'el_ethernet_network_switches_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f5202b7f-87fb-407f-a866-1c428f0cc594', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', '2573e207-47e3-4fbb-b726-418fc42d1e1f', 'el_ethernet_network_switches_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5bd0e1c7-86bb-4225-abca-1ed64f6cf668', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', '2573e207-47e3-4fbb-b726-418fc42d1e1f', 'el_ethernet_network_switches_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ad92c276-defa-4dc1-a16f-5845da1cab84', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', 'ac382b4c-ffff-4c68-b408-a80f9cd321e6', 'el_external_hdds_desktop_drives_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('aacd4243-c523-4b45-a8ed-d0ce3da38e48', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', 'ac382b4c-ffff-4c68-b408-a80f9cd321e6', 'el_external_hdds_desktop_drives_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('973aa2cb-ef6a-46f6-a3be-97d2952721e0', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', 'ac382b4c-ffff-4c68-b408-a80f9cd321e6', 'el_external_hdds_desktop_drives_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('132b0ad4-5eb4-4aa4-ac77-201b3e2d0f5f', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', 'ac382b4c-ffff-4c68-b408-a80f9cd321e6', 'el_external_hdds_desktop_drives_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2df183ea-ccbc-4016-ae87-4bd32480c31b', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', 'ac382b4c-ffff-4c68-b408-a80f9cd321e6', 'el_external_hdds_desktop_drives_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('240454c0-0318-400c-aab8-ec551f3ea61b', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', 'ac382b4c-ffff-4c68-b408-a80f9cd321e6', 'el_external_hdds_desktop_drives_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cba43d80-129a-4ad9-a483-40442aa29fd8', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '7eb33e0e-41f4-44ec-a882-fbc6f2747361', 'el_gaming_high_refresh_monitors_size', 'Screen Diagonal (Inches)', 'select'::attr_type, true, true, true, 1, ARRAY['24-inch (FHD)', '27-inch (QHD / 4K)', '32-inch (4K UHD)', '34-inch Ultrawide 21:9', '49-inch Super Ultrawide 32:9']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('de489f02-2b7c-4193-ad92-f4268c251d59', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '7eb33e0e-41f4-44ec-a882-fbc6f2747361', 'el_gaming_high_refresh_monitors_panel', 'Panel Display Technology', 'select'::attr_type, true, true, true, 2, ARRAY['IPS Panel (Wide Viewing Angle)', 'Fast IPS Gaming Panel', 'OLED / QD-OLED', 'VA Curved Panel', 'Mini-LED High Contrast']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d8c1e905-a833-4dc8-af1f-59b0b2a95a36', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '7eb33e0e-41f4-44ec-a882-fbc6f2747361', 'el_gaming_high_refresh_monitors_refresh', 'Refresh Rate (Hz)', 'select'::attr_type, true, true, true, 3, ARRAY['60Hz - 75Hz Standard Office', '100Hz Smooth Office', '144Hz - 180Hz High Refresh', '240Hz Ultra Fast Gaming', '360Hz - 540Hz Esports']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d951ed93-df6b-4808-a9e0-ba53f179cc11', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '7eb33e0e-41f4-44ec-a882-fbc6f2747361', 'el_gaming_high_refresh_monitors_resolution', 'Screen Resolution', 'select'::attr_type, true, true, true, 4, ARRAY['Full HD 1080p (1920x1080)', '2K QHD (2560x1440)', '4K UHD (3840x2160)', 'UWQHD (3440x1440)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ed92f6f9-87f5-4f8c-a95b-e108f78e8f37', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '7eb33e0e-41f4-44ec-a882-fbc6f2747361', 'el_gaming_high_refresh_monitors_ports', 'Port Connectivity', 'select'::attr_type, false, true, true, 5, ARRAY['HDMI 2.1 + DisplayPort 1.4 + USB-C 90W PD', 'Dual HDMI + DisplayPort', 'HDMI + VGA Basic']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8ed52d5c-d319-4ce4-a87c-4dc822b352d2', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '7eb33e0e-41f4-44ec-a882-fbc6f2747361', 'el_gaming_high_refresh_monitors_curve', 'Screen Curvature', 'select'::attr_type, false, true, true, 6, ARRAY['Flat Screen', '1000R Deep Curve', '1500R - 1800R Moderate Curve']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5d668dfe-9d2d-4dfb-ab48-eed3883f8a48', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '07517d57-33a8-431a-8221-2552246dc81c', 'el_inkjet_laser_printers_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('809e4580-6adc-4155-a360-3eea952badd1', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '07517d57-33a8-431a-8221-2552246dc81c', 'el_inkjet_laser_printers_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('38d45de7-e3bd-42e1-a964-d96b91afd99c', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '07517d57-33a8-431a-8221-2552246dc81c', 'el_inkjet_laser_printers_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('be7e6041-ee4e-4491-a99b-14e50830f2d2', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '07517d57-33a8-431a-8221-2552246dc81c', 'el_inkjet_laser_printers_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('82889470-6e48-4902-afec-76f99054ce0c', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '07517d57-33a8-431a-8221-2552246dc81c', 'el_inkjet_laser_printers_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6225e87e-5777-493c-a781-dc22309f972d', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '07517d57-33a8-431a-8221-2552246dc81c', 'el_inkjet_laser_printers_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ecee4584-284f-439c-a26d-c59f30bacf8a', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '1ba9717c-d5a7-48a5-8291-48cea4596a36', 'el_office_productivity_monitors_size', 'Screen Diagonal (Inches)', 'select'::attr_type, true, true, true, 1, ARRAY['24-inch (FHD)', '27-inch (QHD / 4K)', '32-inch (4K UHD)', '34-inch Ultrawide 21:9', '49-inch Super Ultrawide 32:9']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('160e333d-1cb1-4b3b-a32b-d3fc3999aa94', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '1ba9717c-d5a7-48a5-8291-48cea4596a36', 'el_office_productivity_monitors_panel', 'Panel Display Technology', 'select'::attr_type, true, true, true, 2, ARRAY['IPS Panel (Wide Viewing Angle)', 'Fast IPS Gaming Panel', 'OLED / QD-OLED', 'VA Curved Panel', 'Mini-LED High Contrast']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('49f93b8c-07a1-41dc-adc4-3e8b2c257228', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '1ba9717c-d5a7-48a5-8291-48cea4596a36', 'el_office_productivity_monitors_refresh', 'Refresh Rate (Hz)', 'select'::attr_type, true, true, true, 3, ARRAY['60Hz - 75Hz Standard Office', '100Hz Smooth Office', '144Hz - 180Hz High Refresh', '240Hz Ultra Fast Gaming', '360Hz - 540Hz Esports']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cb5fc575-f49e-4d71-a019-d50ad2db382e', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '1ba9717c-d5a7-48a5-8291-48cea4596a36', 'el_office_productivity_monitors_resolution', 'Screen Resolution', 'select'::attr_type, true, true, true, 4, ARRAY['Full HD 1080p (1920x1080)', '2K QHD (2560x1440)', '4K UHD (3840x2160)', 'UWQHD (3440x1440)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9eb388ba-2f34-4e49-afeb-143aa0f3ecdf', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '1ba9717c-d5a7-48a5-8291-48cea4596a36', 'el_office_productivity_monitors_ports', 'Port Connectivity', 'select'::attr_type, false, true, true, 5, ARRAY['HDMI 2.1 + DisplayPort 1.4 + USB-C 90W PD', 'Dual HDMI + DisplayPort', 'HDMI + VGA Basic']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5dfa6cd7-b82b-436c-aebd-07659128625d', 'be76d023-c806-41f8-ba28-babf0a88e371', 'f23b6eb0-eb0f-4149-89e8-abe6640512f7', '1ba9717c-d5a7-48a5-8291-48cea4596a36', 'el_office_productivity_monitors_curve', 'Screen Curvature', 'select'::attr_type, false, true, true, 6, ARRAY['Flat Screen', '1000R Deep Curve', '1500R - 1800R Moderate Curve']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('881d5275-691f-41ac-a301-911b99a67a2e', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', '2b9b1557-22b4-4d53-ad96-edd30280be57', 'el_portable_external_ssds_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a5731770-5779-43f6-ad48-0b5561f66ad9', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', '2b9b1557-22b4-4d53-ad96-edd30280be57', 'el_portable_external_ssds_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('37a0414c-00d0-424c-a8d2-ee81bf887a79', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', '2b9b1557-22b4-4d53-ad96-edd30280be57', 'el_portable_external_ssds_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('54720106-6c93-4a3f-aecc-44bfbf11515d', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', '2b9b1557-22b4-4d53-ad96-edd30280be57', 'el_portable_external_ssds_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('664ea47f-ca1b-4e3b-ae79-180375735fdf', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', '2b9b1557-22b4-4d53-ad96-edd30280be57', 'el_portable_external_ssds_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d6c3cdde-02fd-48a3-a86d-bcd90135c8b3', 'be76d023-c806-41f8-ba28-babf0a88e371', 'b3a515f5-9054-416d-8aac-7ff736f63d95', '2b9b1557-22b4-4d53-ad96-edd30280be57', 'el_portable_external_ssds_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('81b4a2f0-ed7e-4e26-a00a-d8b16470d161', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '53da72cb-efda-4dbc-8ca6-73784d8c581c', 'el_scanners_document_cameras_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e3c05e04-2140-4a4e-af21-b54233974047', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '53da72cb-efda-4dbc-8ca6-73784d8c581c', 'el_scanners_document_cameras_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7d16b52e-d305-45db-a19a-43138af576d9', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '53da72cb-efda-4dbc-8ca6-73784d8c581c', 'el_scanners_document_cameras_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('81c041a2-4769-4edd-a080-d400bc383ab1', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '53da72cb-efda-4dbc-8ca6-73784d8c581c', 'el_scanners_document_cameras_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('45afa3b9-37bb-4d0a-aba0-3d86ca647a14', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '53da72cb-efda-4dbc-8ca6-73784d8c581c', 'el_scanners_document_cameras_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('569be601-aee2-43c8-abe3-9a00946742af', 'be76d023-c806-41f8-ba28-babf0a88e371', 'de156479-caac-41e4-a2a8-4666e9f3db4d', '53da72cb-efda-4dbc-8ca6-73784d8c581c', 'el_scanners_document_cameras_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('30da725f-6863-4a00-aec1-17d28b17b235', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', 'ef379082-bf2d-49f2-944f-d7d67071db10', 'el_structured_cabling_patch_panels_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e78985e9-ba46-4f94-ad66-64e67af56c6f', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', 'ef379082-bf2d-49f2-944f-d7d67071db10', 'el_structured_cabling_patch_panels_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d81b4783-9085-4005-a969-1b53c0354a87', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', 'ef379082-bf2d-49f2-944f-d7d67071db10', 'el_structured_cabling_patch_panels_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3e67012b-c0e6-46f6-a5c2-8a8c4150edbe', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', 'ef379082-bf2d-49f2-944f-d7d67071db10', 'el_structured_cabling_patch_panels_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6e2bb7a2-3a7a-40ca-a371-f9533475aa80', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', 'ef379082-bf2d-49f2-944f-d7d67071db10', 'el_structured_cabling_patch_panels_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7edc44a8-b262-45a3-aa77-e6ce5cd2222f', 'be76d023-c806-41f8-ba28-babf0a88e371', '985c10c4-a742-4db6-bd86-7847b123b47a', 'ef379082-bf2d-49f2-944f-d7d67071db10', 'el_structured_cabling_patch_panels_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6a6a1fd9-69b8-4032-adb8-76fa8966c7a7', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'c6c33b94-74a1-4bd7-aad0-224f7a08d2b8', 'el_webcams_streaming_cameras_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('412b6bf7-7a59-4a64-a847-ffbac0c5725a', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'c6c33b94-74a1-4bd7-aad0-224f7a08d2b8', 'el_webcams_streaming_cameras_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('537e4ddf-817a-4e4d-acc3-747a28a1e488', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'c6c33b94-74a1-4bd7-aad0-224f7a08d2b8', 'el_webcams_streaming_cameras_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ead5ba73-bdae-42fb-a621-030db43f353f', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'c6c33b94-74a1-4bd7-aad0-224f7a08d2b8', 'el_webcams_streaming_cameras_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d59d5af7-a3a3-4110-adfa-e196e2563cf0', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'c6c33b94-74a1-4bd7-aad0-224f7a08d2b8', 'el_webcams_streaming_cameras_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1bd65bd8-6cd5-413b-af34-d901f541e077', 'be76d023-c806-41f8-ba28-babf0a88e371', '6d81745f-0a9c-4e81-b957-afbe05ced1c1', 'c6c33b94-74a1-4bd7-aad0-224f7a08d2b8', 'el_webcams_streaming_cameras_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9adaae57-e9a2-4b6a-a1e0-873bbdba7386', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '22adc4ac-9be4-4ffd-87ec-a99e686cfb6b', 'el_wifi_routers_mesh_systems_device_type', 'Device / Equipment Class', 'select'::attr_type, true, true, true, 1, ARRAY['Wi-Fi 6 / 6E / Wi-Fi 7 Dual-Band Router', '5G / 4G LTE SIM Card Broadband Router (CPE)', 'Gigabit Ethernet Unmanaged / Smart Switch', 'Laser Multifunction All-in-One Printer', 'Mechanical Gaming / Ergonomic Keyboard', 'High-Speed External SSD / Backup HDD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7afbf847-73f4-493c-a50d-ef87061e22e0', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '22adc4ac-9be4-4ffd-87ec-a99e686cfb6b', 'el_wifi_routers_mesh_systems_speed_capacity', 'Max Speed / Bandwidth / Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gigabit Speed (Up to 3,000 Mbps Wi-Fi 6)', '5G Ultra Speed (Up to 3.8 Gbps Download)', '1TB High-Speed NVMe Storage', '2TB - 4TB Heavy Storage Capacity', 'Up to 35 Pages per Minute (PPM) Fast Print', '8,000 DPI Optical Precision Tracking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7606b06a-fc78-425e-aa17-212d2a65ccd4', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '22adc4ac-9be4-4ffd-87ec-a99e686cfb6b', 'el_wifi_routers_mesh_systems_interface_ports', 'Interface & Port Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['Gigabit WAN/LAN Ports (4x RJ45)', 'USB 3.2 Gen 2x2 Type-C (Up to 2,000 MB/s)', 'Wireless Bluetooth 5.1 + 2.4GHz USB Receiver', '24-Port / 48-Port Gigabit PoE+ Switch', 'USB + Wi-Fi Direct + Network Ethernet']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('47a6cacb-b5cd-4d09-a940-d80727a1901c', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '22adc4ac-9be4-4ffd-87ec-a99e686cfb6b', 'el_wifi_routers_mesh_systems_security_sim', 'Security & SIM Slot / Duplex', 'select'::attr_type, false, true, true, 4, ARRAY['Unlocked Micro/Nano-SIM Slot (Works on MTN, Airtel, Glo)', 'WPA3 Enterprise Encryption + Parental Controls', 'Automatic 2-Sided Duplex Printing', 'Hardware 256-Bit AES Hardware Encryption']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fdc26abc-ebcc-41e3-a9d7-30f78acb981a', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '22adc4ac-9be4-4ffd-87ec-a99e686cfb6b', 'el_wifi_routers_mesh_systems_form_power', 'Form Factor / Power Source', 'select'::attr_type, false, true, true, 5, ARRAY['Desktop AC Adapter Powered', 'Portable Pocket-Sized USB Bus Powered', 'Rechargeable Type-C Internal Battery', '19-Inch Rackmount Form Factor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cd9d7dfd-023d-48e0-ac88-9a253b9627b4', 'be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '22adc4ac-9be4-4ffd-87ec-a99e686cfb6b', 'el_wifi_routers_mesh_systems_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine', 'Foreign Refurbished / Clean Tested']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('577f3829-3ce3-4993-afb9-b95622026f11', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'd94c0685-bfd2-4fc5-a3f7-8b9d50fb58ae', 'el_all_in_one_desktop_computers_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('047ec691-0289-418c-a58d-1e2b0d333e48', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'd94c0685-bfd2-4fc5-a3f7-8b9d50fb58ae', 'el_all_in_one_desktop_computers_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('17b7b8af-2540-4b07-a202-01021ef85431', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'd94c0685-bfd2-4fc5-a3f7-8b9d50fb58ae', 'el_all_in_one_desktop_computers_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5f6ab4f0-4af8-485e-a217-dae5a1c8f9b9', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'd94c0685-bfd2-4fc5-a3f7-8b9d50fb58ae', 'el_all_in_one_desktop_computers_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4d232eff-486e-4ee9-a744-1fd6b1c10e4e', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'd94c0685-bfd2-4fc5-a3f7-8b9d50fb58ae', 'el_all_in_one_desktop_computers_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e645225b-2930-495e-ab01-7b6f43f67b9a', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'd94c0685-bfd2-4fc5-a3f7-8b9d50fb58ae', 'el_all_in_one_desktop_computers_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b0f7f828-6dca-4016-a332-697bf56af782', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', 'a36e3557-dddb-4528-b6a6-07ee266dd6d5', 'el_business_class_laptops_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('29420316-7ada-483c-ad6f-0a566cb55c93', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', 'a36e3557-dddb-4528-b6a6-07ee266dd6d5', 'el_business_class_laptops_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a60ea056-9669-4c03-a6e6-b00a9edc91b8', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', 'a36e3557-dddb-4528-b6a6-07ee266dd6d5', 'el_business_class_laptops_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ee9d8314-ab0d-4a9e-a049-6f2e215a3c25', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', 'a36e3557-dddb-4528-b6a6-07ee266dd6d5', 'el_business_class_laptops_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('299d0c14-46e5-4d15-a72c-bc23c78e6b09', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', 'a36e3557-dddb-4528-b6a6-07ee266dd6d5', 'el_business_class_laptops_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0e8ab478-ce19-4698-ac2a-c4caa7456647', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', 'a36e3557-dddb-4528-b6a6-07ee266dd6d5', 'el_business_class_laptops_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1ea8535e-71f4-42ec-a08e-7e10961193a5', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', 'b10728e6-fef1-44c9-96a5-9e7ea2b9152d', 'el_chromebooks_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5e42623c-173b-4219-ab9c-67f2b3be2eb3', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', 'b10728e6-fef1-44c9-96a5-9e7ea2b9152d', 'el_chromebooks_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('88f4f4a4-864b-4bb1-abd1-2c4703b8c401', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', 'b10728e6-fef1-44c9-96a5-9e7ea2b9152d', 'el_chromebooks_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('23b4bc4b-656a-45fc-a425-331f695d05ec', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', 'b10728e6-fef1-44c9-96a5-9e7ea2b9152d', 'el_chromebooks_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1092e2ad-aa3a-4b4e-acb1-266509002053', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', 'b10728e6-fef1-44c9-96a5-9e7ea2b9152d', 'el_chromebooks_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('724d203a-9176-493c-add5-174566a5cf07', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', 'b10728e6-fef1-44c9-96a5-9e7ea2b9152d', 'el_chromebooks_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('58eb2016-b649-4927-a02f-0188f9de71eb', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', 'fd2700c4-944d-4c9c-bf55-e15735991a81', 'el_creator_performance_workstations_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5892e414-1268-4db6-a559-a0bc023cec00', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', 'fd2700c4-944d-4c9c-bf55-e15735991a81', 'el_creator_performance_workstations_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('62aa5c77-3d09-4cbb-a8c7-e0d252d3ea26', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', 'fd2700c4-944d-4c9c-bf55-e15735991a81', 'el_creator_performance_workstations_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('65346052-a6b6-4bbc-a468-2776451e767b', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', 'fd2700c4-944d-4c9c-bf55-e15735991a81', 'el_creator_performance_workstations_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('72fd107a-95cf-4a04-a4c7-9e04561c6f30', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', 'fd2700c4-944d-4c9c-bf55-e15735991a81', 'el_creator_performance_workstations_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('03ac9719-7c86-473e-ac49-23fca3c3984e', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', 'fd2700c4-944d-4c9c-bf55-e15735991a81', 'el_creator_performance_workstations_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('29c113c5-7316-4149-ae7f-a594060fe44e', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '7226234b-c083-4d3c-8e12-0391878e5c57', 'el_desktop_replacement_laptops_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2480fd55-4394-41c5-a999-45fa50ae8292', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '7226234b-c083-4d3c-8e12-0391878e5c57', 'el_desktop_replacement_laptops_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('eb68f0d3-1452-447c-a6c0-bc2e7e49bb83', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '7226234b-c083-4d3c-8e12-0391878e5c57', 'el_desktop_replacement_laptops_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('300bfc8d-3afe-41dc-aada-affbc881d9ab', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '7226234b-c083-4d3c-8e12-0391878e5c57', 'el_desktop_replacement_laptops_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4038b6a1-1e2b-4bdc-a821-7ee19fcf4bc0', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '7226234b-c083-4d3c-8e12-0391878e5c57', 'el_desktop_replacement_laptops_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c4ee4d51-40a1-4480-af08-5dc2d6159ab4', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '7226234b-c083-4d3c-8e12-0391878e5c57', 'el_desktop_replacement_laptops_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9934a1d2-c5bb-4f04-ad35-dd442ffd1e03', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '616c7490-2af3-46ed-9b9c-03625f0f5ef9', 'el_gaming_laptops_family_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f6a59cf4-93dd-4912-a105-adc1cf5563da', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '616c7490-2af3-46ed-9b9c-03625f0f5ef9', 'el_gaming_laptops_family_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('85fb6208-2b6a-45cc-a06b-d544103094d8', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '616c7490-2af3-46ed-9b9c-03625f0f5ef9', 'el_gaming_laptops_family_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8ef0f4e1-0ef4-443b-aab8-bde925f6a1a4', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '616c7490-2af3-46ed-9b9c-03625f0f5ef9', 'el_gaming_laptops_family_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2cbe3059-5ec9-442c-a4b1-3fdf0e35ec28', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '616c7490-2af3-46ed-9b9c-03625f0f5ef9', 'el_gaming_laptops_family_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a07ab447-10ac-4bb0-a682-e9deea104a52', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '8900c979-e40c-49cb-a5cc-f4c945fb9314', '616c7490-2af3-46ed-9b9c-03625f0f5ef9', 'el_gaming_laptops_family_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('604e86c4-21e8-41de-a1f1-79eb81af3b0f', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', '6056b824-12e6-437a-86bf-a4bbcc4c39d4', 'el_graphics_cards_memory_gen', 'Generation / Architecture', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core 14th Gen / Ultra 200', 'AMD Ryzen 7000 / 9000 Series', 'NVIDIA GeForce RTX 40 Series (Ada Lovelace)', 'AMD Radeon RX 7000 Series', 'DDR5 High Speed Memory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7e9a9e2e-451c-4b53-aa06-93bf5272bb51', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', '6056b824-12e6-437a-86bf-a4bbcc4c39d4', 'el_graphics_cards_memory_spec_val', 'Core Spec / VRAM / Wattage', 'select'::attr_type, true, true, true, 2, ARRAY['8GB VRAM GDDR6', '12GB - 16GB VRAM GDDR6X', '24GB VRAM GDDR6X (Flagship)', '650W - 750W 80+ Gold', '850W - 1000W 80+ Gold/Platinum', '32GB DDR5 (2x16GB) 6000MHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9b521734-66ac-4819-a0ec-189d3d54f45d', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', '6056b824-12e6-437a-86bf-a4bbcc4c39d4', 'el_graphics_cards_memory_socket_form', 'Socket / Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['LGA1700 (Intel 12th-14th Gen)', 'LGA1851 (Intel Core Ultra)', 'AM5 (AMD Ryzen 7000/9000)', 'ATX Mid-Tower', 'Micro-ATX Compact']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('47f164d1-69d9-4787-a91d-cbec31b61321', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', '6056b824-12e6-437a-86bf-a4bbcc4c39d4', 'el_graphics_cards_memory_cooling', 'Cooling / Thermal Design', 'select'::attr_type, false, true, true, 4, ARRAY['Triple-Fan Axial Cooling System', 'Dual-Fan Compact Cooler', 'Liquid AIO Cooler Compatible', 'Modular Cable Management']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0e9dfdbd-5501-400b-afe3-b42857c7b095', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', '6056b824-12e6-437a-86bf-a4bbcc4c39d4', 'el_graphics_cards_memory_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box / Tested 100%', 'Foreign Used (Grade A)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9543b917-7fdd-42dc-ae77-b074cd16acab', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', '6056b824-12e6-437a-86bf-a4bbcc4c39d4', 'el_graphics_cards_memory_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['3 Years Manufacturer Warranty', '2 Years Warranty', '1 Year Warranty', '6 Months Store Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d417c49b-e6c3-4615-aa3b-a823169ece9c', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'a2948fc7-58df-4cf2-bb7c-f3b466745a10', 'el_mini_desktop_pcs_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('43aba677-955f-44cc-a460-91cec89fd211', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'a2948fc7-58df-4cf2-bb7c-f3b466745a10', 'el_mini_desktop_pcs_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2dd6a61c-a3e1-4a7e-a473-7a8b10001929', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'a2948fc7-58df-4cf2-bb7c-f3b466745a10', 'el_mini_desktop_pcs_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a4633c9c-94a9-4094-ab18-63c6761d2e29', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'a2948fc7-58df-4cf2-bb7c-f3b466745a10', 'el_mini_desktop_pcs_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f150c91a-4b09-4909-aba3-485dab50ac3d', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'a2948fc7-58df-4cf2-bb7c-f3b466745a10', 'el_mini_desktop_pcs_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b4295dbb-b32a-4508-abc0-f922cb09a3ea', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', 'a2948fc7-58df-4cf2-bb7c-f3b466745a10', 'el_mini_desktop_pcs_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('db75d97f-6948-42f1-a712-1767f173d1d5', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', 'a109bfa3-f986-4123-bdf9-82d7c81fb3c9', 'el_mini_pcs_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('73f87053-8def-4bda-a286-4ed657b6bf9f', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', 'a109bfa3-f986-4123-bdf9-82d7c81fb3c9', 'el_mini_pcs_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('032aebd0-fd97-4e29-a982-df6ec370d5c9', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', 'a109bfa3-f986-4123-bdf9-82d7c81fb3c9', 'el_mini_pcs_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ca4f2e1b-f1ed-4a59-aff5-281aeb15eb90', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', 'a109bfa3-f986-4123-bdf9-82d7c81fb3c9', 'el_mini_pcs_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e15a6209-e44a-4d64-a9fe-aceafc71d5d0', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', 'a109bfa3-f986-4123-bdf9-82d7c81fb3c9', 'el_mini_pcs_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a64cf624-4590-4650-ade8-2efc19fd2f32', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', 'a109bfa3-f986-4123-bdf9-82d7c81fb3c9', 'el_mini_pcs_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6602db89-8e45-4107-ad58-2478a0dbcca3', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '07e6d595-a18a-4aca-8e9f-f51b6a848765', 'el_mobile_workstations_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d965eb82-a975-404c-ac0a-59df2fdb845a', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '07e6d595-a18a-4aca-8e9f-f51b6a848765', 'el_mobile_workstations_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('946d8dc9-8c84-46ea-a1ed-388980b58a4f', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '07e6d595-a18a-4aca-8e9f-f51b6a848765', 'el_mobile_workstations_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a0e2c512-3d30-47a2-a2d8-65df08f105b7', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '07e6d595-a18a-4aca-8e9f-f51b6a848765', 'el_mobile_workstations_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d2bcf4f9-c94f-4c72-a1b3-86392dc5ccfb', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '07e6d595-a18a-4aca-8e9f-f51b6a848765', 'el_mobile_workstations_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('81a3988a-d8f2-425e-ae41-71ddd76f2397', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '07e6d595-a18a-4aca-8e9f-f51b6a848765', 'el_mobile_workstations_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('67bf83c9-83c5-476c-a731-a3fa35cf7cbb', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'f265075c-5f16-4363-a557-b9b4658cd14d', 'el_pc_cases_power_supplies_gen', 'Generation / Architecture', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core 14th Gen / Ultra 200', 'AMD Ryzen 7000 / 9000 Series', 'NVIDIA GeForce RTX 40 Series (Ada Lovelace)', 'AMD Radeon RX 7000 Series', 'DDR5 High Speed Memory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d0a32fa8-4de8-406d-a4ec-fa3c384fdb2f', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'f265075c-5f16-4363-a557-b9b4658cd14d', 'el_pc_cases_power_supplies_spec_val', 'Core Spec / VRAM / Wattage', 'select'::attr_type, true, true, true, 2, ARRAY['8GB VRAM GDDR6', '12GB - 16GB VRAM GDDR6X', '24GB VRAM GDDR6X (Flagship)', '650W - 750W 80+ Gold', '850W - 1000W 80+ Gold/Platinum', '32GB DDR5 (2x16GB) 6000MHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a81e0d5b-9a09-4dee-a244-598dda780618', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'f265075c-5f16-4363-a557-b9b4658cd14d', 'el_pc_cases_power_supplies_socket_form', 'Socket / Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['LGA1700 (Intel 12th-14th Gen)', 'LGA1851 (Intel Core Ultra)', 'AM5 (AMD Ryzen 7000/9000)', 'ATX Mid-Tower', 'Micro-ATX Compact']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5aebd9fb-4ca5-4ddd-a041-f66659fbe35e', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'f265075c-5f16-4363-a557-b9b4658cd14d', 'el_pc_cases_power_supplies_cooling', 'Cooling / Thermal Design', 'select'::attr_type, false, true, true, 4, ARRAY['Triple-Fan Axial Cooling System', 'Dual-Fan Compact Cooler', 'Liquid AIO Cooler Compatible', 'Modular Cable Management']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3e286ff9-751d-4be9-a005-ebb46d6be0e0', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'f265075c-5f16-4363-a557-b9b4658cd14d', 'el_pc_cases_power_supplies_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box / Tested 100%', 'Foreign Used (Grade A)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('95e6b691-213e-4bba-ac40-3c14cb842636', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'f265075c-5f16-4363-a557-b9b4658cd14d', 'el_pc_cases_power_supplies_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['3 Years Manufacturer Warranty', '2 Years Warranty', '1 Year Warranty', '6 Months Store Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('10ff2086-5448-447c-ac7a-7a8b8da8be09', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'c0385968-f759-478e-8936-94fe976ce373', 'el_processors_motherboards_gen', 'Generation / Architecture', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core 14th Gen / Ultra 200', 'AMD Ryzen 7000 / 9000 Series', 'NVIDIA GeForce RTX 40 Series (Ada Lovelace)', 'AMD Radeon RX 7000 Series', 'DDR5 High Speed Memory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('102cd5de-e14b-4c3a-a40d-fdf9c4594643', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'c0385968-f759-478e-8936-94fe976ce373', 'el_processors_motherboards_spec_val', 'Core Spec / VRAM / Wattage', 'select'::attr_type, true, true, true, 2, ARRAY['8GB VRAM GDDR6', '12GB - 16GB VRAM GDDR6X', '24GB VRAM GDDR6X (Flagship)', '650W - 750W 80+ Gold', '850W - 1000W 80+ Gold/Platinum', '32GB DDR5 (2x16GB) 6000MHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d16b90dc-87dc-4029-af37-07275f0d2482', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'c0385968-f759-478e-8936-94fe976ce373', 'el_processors_motherboards_socket_form', 'Socket / Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['LGA1700 (Intel 12th-14th Gen)', 'LGA1851 (Intel Core Ultra)', 'AM5 (AMD Ryzen 7000/9000)', 'ATX Mid-Tower', 'Micro-ATX Compact']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2e3b8ae6-a28d-4fcb-a3ec-cc25a35e0e7e', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'c0385968-f759-478e-8936-94fe976ce373', 'el_processors_motherboards_cooling', 'Cooling / Thermal Design', 'select'::attr_type, false, true, true, 4, ARRAY['Triple-Fan Axial Cooling System', 'Dual-Fan Compact Cooler', 'Liquid AIO Cooler Compatible', 'Modular Cable Management']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dceb8a5d-f2ba-44fc-a341-54ecf88bf652', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'c0385968-f759-478e-8936-94fe976ce373', 'el_processors_motherboards_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box / Tested 100%', 'Foreign Used (Grade A)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('04b3fd70-1488-4e4f-a208-1289b94aa1b6', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', 'd94cd45f-9bf8-41ea-a3a0-96da9824f607', 'c0385968-f759-478e-8936-94fe976ce373', 'el_processors_motherboards_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['3 Years Manufacturer Warranty', '2 Years Warranty', '1 Year Warranty', '6 Months Store Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b474aa12-cd18-4f48-ad6f-d64ac434a6f7', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', '0cc9c799-d0e9-4b7e-a919-d9b77900371b', 'el_student_education_laptops_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8ea22f6e-0777-484f-aa70-710ea5de8564', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', '0cc9c799-d0e9-4b7e-a919-d9b77900371b', 'el_student_education_laptops_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7d10ecda-fb04-4b14-a8ce-a278b48c1a82', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', '0cc9c799-d0e9-4b7e-a919-d9b77900371b', 'el_student_education_laptops_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6c818f6c-35ad-4d4b-aff8-04a943cb798b', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', '0cc9c799-d0e9-4b7e-a919-d9b77900371b', 'el_student_education_laptops_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fcefe5c0-37f9-458b-a0ff-755af15ee0be', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', '0cc9c799-d0e9-4b7e-a919-d9b77900371b', 'el_student_education_laptops_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f0056dc3-bdfb-4e4b-a4a3-32b8ed43aee2', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '64fa510b-3ca6-4abe-b75e-c7270b5b6467', '0cc9c799-d0e9-4b7e-a919-d9b77900371b', 'el_student_education_laptops_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6ecda614-7727-4a97-a22c-6cfc0132637b', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '64031bf6-c125-432f-992b-709af4137559', 'el_thin_light_ultrabooks_brand_model', 'Brand & Model Identification', 'text'::attr_type, true, false, true, 1, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3ec69e1b-252e-4ce9-a2c2-ea588526432e', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '64031bf6-c125-432f-992b-709af4137559', 'el_thin_light_ultrabooks_spec_cap', 'Capacity / Primary Specification', 'select'::attr_type, true, true, true, 2, ARRAY['Standard Capacity', 'High Performance Capacity', 'Heavy Duty Commercial Grade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('76902105-fcfb-4c7d-ac92-9ede55792256', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '64031bf6-c125-432f-992b-709af4137559', 'el_thin_light_ultrabooks_connectivity', 'Connectivity & Interface', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Wi-Fi & Bluetooth', 'USB-C Direct Connection', 'AC Mains Wired Power']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dfd7df13-9ac1-476b-a78f-e106a226e966', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '64031bf6-c125-432f-992b-709af4137559', 'el_thin_light_ultrabooks_power', 'Power Consumption / Voltage', 'select'::attr_type, false, true, true, 4, ARRAY['220V - 240V Standard Mains', 'Energy Star A+++ Certified', 'Low Voltage Operable']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('01b7001e-6816-4bda-a66b-dd857b412e14', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '64031bf6-c125-432f-992b-709af4137559', 'el_thin_light_ultrabooks_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box Tested', 'Foreign Used Grade A']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9da6a721-7580-4908-a60a-392aead79885', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '01d84d4a-8839-417f-8be2-774420654bb6', '64031bf6-c125-432f-992b-709af4137559', 'el_thin_light_ultrabooks_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['2 Years Official Warranty', '1 Year Official Warranty', '6 Months Store Warranty', 'No Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1b1b2731-6157-4598-a34e-34052e0f7d76', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', '77dff87a-2e0f-421a-aa2f-a740f3b7a597', 'el_thin_clients_brand_model', 'Brand & Model Identification', 'text'::attr_type, true, false, true, 1, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e16fbeec-5ccb-4eee-a067-cd9572829c49', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', '77dff87a-2e0f-421a-aa2f-a740f3b7a597', 'el_thin_clients_spec_cap', 'Capacity / Primary Specification', 'select'::attr_type, true, true, true, 2, ARRAY['Standard Capacity', 'High Performance Capacity', 'Heavy Duty Commercial Grade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d2c34094-0f4f-4ce7-a5f1-b3e88bbf59d3', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', '77dff87a-2e0f-421a-aa2f-a740f3b7a597', 'el_thin_clients_connectivity', 'Connectivity & Interface', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Wi-Fi & Bluetooth', 'USB-C Direct Connection', 'AC Mains Wired Power']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('53aeb3bf-f054-4eec-ab07-e58259d2a2c0', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', '77dff87a-2e0f-421a-aa2f-a740f3b7a597', 'el_thin_clients_power', 'Power Consumption / Voltage', 'select'::attr_type, false, true, true, 4, ARRAY['220V - 240V Standard Mains', 'Energy Star A+++ Certified', 'Low Voltage Operable']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('80e177d8-383e-4a44-abda-20cc30540d25', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', '77dff87a-2e0f-421a-aa2f-a740f3b7a597', 'el_thin_clients_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box Tested', 'Foreign Used Grade A']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b1deafce-9c7d-4568-adbb-92d6a7d2225d', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '3592a56f-a055-48ec-913e-fb18759bd0e0', '77dff87a-2e0f-421a-aa2f-a740f3b7a597', 'el_thin_clients_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['2 Years Official Warranty', '1 Year Official Warranty', '6 Months Store Warranty', 'No Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c6fb7f58-652f-420c-a151-b7e3798361a9', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', '0b6b2243-5b7f-4844-8325-9449af0d53c3', 'el_tower_desktop_computers_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e26a1d89-9ead-4091-ae21-0284f2661c56', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', '0b6b2243-5b7f-4844-8325-9449af0d53c3', 'el_tower_desktop_computers_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e582a7c2-7147-474d-adaf-688b9ae3a5c0', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', '0b6b2243-5b7f-4844-8325-9449af0d53c3', 'el_tower_desktop_computers_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a7bd2d61-1cfd-439f-acbe-635aacc14659', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', '0b6b2243-5b7f-4844-8325-9449af0d53c3', 'el_tower_desktop_computers_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('912e31a2-e099-4b75-acf6-37112d2c7136', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', '0b6b2243-5b7f-4844-8325-9449af0d53c3', 'el_tower_desktop_computers_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0fb7964f-bf0c-415a-a82f-df45ae3fbf37', 'ce17ad39-a80a-46d7-8c35-59a9da85a379', '37bb9dde-4b1c-4f5c-8f89-c42f396e39d5', '0b6b2243-5b7f-4844-8325-9449af0d53c3', 'el_tower_desktop_computers_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('13d239a7-90fe-4037-a326-bd4ea4f32df9', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '844fba31-8d3a-4cae-b900-0fae15e20357', 'el_air_conditioner_units_accessories_capacity_hp', 'Cooling Capacity (Horsepower / BTU)', 'select'::attr_type, true, true, true, 1, ARRAY['1.0 HP (9,000 BTU) - Small Bedroom', '1.5 HP (12,000 BTU) - Master Bedroom', '2.0 HP (18,000 BTU) - Living Room', '2.5 HP (24,000 BTU) - Large Living Area', '3.0 HP (28,000+ BTU) - Commercial Hall']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a37a02ad-e0ff-418b-aa63-e35a5257f2e4', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '844fba31-8d3a-4cae-b900-0fae15e20357', 'el_air_conditioner_units_accessories_inverter_tech', 'Inverter Technology', 'select'::attr_type, true, true, true, 2, ARRAY['Dual Inverter / T3 Tropical Inverter (60% Energy Save)', 'GenCool (Operates on Small 1kVA+ Generator)', 'Non-Inverter Standard High-Speed Cooling']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('84b55538-eb6c-44aa-aabf-e03f37536739', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '844fba31-8d3a-4cae-b900-0fae15e20357', 'el_air_conditioner_units_accessories_form_factor', 'AC Unit Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['Wall-Mounted Split Unit', 'Floor-Standing / Tower Air Conditioner', 'Ceiling Cassette Air Conditioner', 'Portable Rolling Mobile AC', 'Window Air Conditioner']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e4bc58c6-d486-4740-a0ed-ac44db50f9c4', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '844fba31-8d3a-4cae-b900-0fae15e20357', 'el_air_conditioner_units_accessories_condenser', 'Condenser Pipe & Fin Material', 'select'::attr_type, true, true, true, 4, ARRAY['100% Pure Copper Gold Fin (Anti-Corrosion)', 'Copper Blue Fin (Coastal Weather Resistance)', 'Aluminum Fin Coil']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('031e9190-1c55-4230-ab15-a06c941cc257', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '844fba31-8d3a-4cae-b900-0fae15e20357', 'el_air_conditioner_units_accessories_gas_type', 'Refrigerant Eco Gas', 'select'::attr_type, false, true, true, 5, ARRAY['R32 High-Efficiency Eco Friendly Gas', 'R410A Eco Refrigerant Gas']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('39d9c251-a92a-4b02-aebf-b53600fb98fc', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '844fba31-8d3a-4cae-b900-0fae15e20357', 'el_air_conditioner_units_accessories_smart_features', 'Smart & Air Purification Features', 'select'::attr_type, false, true, true, 6, ARRAY['Wi-Fi App Control + Smart Diagnosis', 'Ionizer Air Purifier & Anti-Bacterial Filter', 'Fast Turbo Jet Cool Only', 'Digital Hidden LED Temperature Display']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9153da7e-5487-48b4-a5c3-41527062c8e6', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc', 'el_air_conditioners_cooling_capacity_hp', 'Cooling Capacity (Horsepower / BTU)', 'select'::attr_type, true, true, true, 1, ARRAY['1.0 HP (9,000 BTU) - Small Bedroom', '1.5 HP (12,000 BTU) - Master Bedroom', '2.0 HP (18,000 BTU) - Living Room', '2.5 HP (24,000 BTU) - Large Living Area', '3.0 HP (28,000+ BTU) - Commercial Hall']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c8c2aaa3-3312-4e44-aa9f-c16889976529', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc', 'el_air_conditioners_cooling_inverter_tech', 'Inverter Technology', 'select'::attr_type, true, true, true, 2, ARRAY['Dual Inverter / T3 Tropical Inverter (60% Energy Save)', 'GenCool (Operates on Small 1kVA+ Generator)', 'Non-Inverter Standard High-Speed Cooling']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('95bf74af-66b7-4253-acd4-2ab40ac9423e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc', 'el_air_conditioners_cooling_form_factor', 'AC Unit Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['Wall-Mounted Split Unit', 'Floor-Standing / Tower Air Conditioner', 'Ceiling Cassette Air Conditioner', 'Portable Rolling Mobile AC', 'Window Air Conditioner']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2cd60d5a-a041-4fc3-a061-9212c4cb8bc8', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc', 'el_air_conditioners_cooling_condenser', 'Condenser Pipe & Fin Material', 'select'::attr_type, true, true, true, 4, ARRAY['100% Pure Copper Gold Fin (Anti-Corrosion)', 'Copper Blue Fin (Coastal Weather Resistance)', 'Aluminum Fin Coil']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d62f0212-49f2-4d64-ae5b-a7b91e91cf6e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc', 'el_air_conditioners_cooling_gas_type', 'Refrigerant Eco Gas', 'select'::attr_type, false, true, true, 5, ARRAY['R32 High-Efficiency Eco Friendly Gas', 'R410A Eco Refrigerant Gas']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d98d411c-ef10-4d53-acf3-ca4fbf0aa82e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc', 'el_air_conditioners_cooling_smart_features', 'Smart & Air Purification Features', 'select'::attr_type, false, true, true, 6, ARRAY['Wi-Fi App Control + Smart Diagnosis', 'Ionizer Air Purifier & Anti-Bacterial Filter', 'Fast Turbo Jet Cool Only', 'Digital Hidden LED Temperature Display']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('26b61419-6283-4b20-abbf-dec8276a5e68', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', 'b85d3850-430a-46b5-8234-f0cbb3f35180', 'el_blenders_smoothie_makers_power_w', 'Motor Power Rating (Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['300W - 500W Standard Motor', '600W - 1,000W Heavy Duty Motor', '1,500W - 2,200W Commercial High Speed Motor', '50W - 75W Fan Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('398f3c5d-4e71-47bc-ab3d-e3371feaedb8', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', 'b85d3850-430a-46b5-8234-f0cbb3f35180', 'el_blenders_smoothie_makers_capacity_l', 'Jar / Tank Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['1.5 Litres Standard Jug', '2.0 Litres Commercial Unbreakable Jar', '3.0L Food Processor Bowl', 'Cold 3.5L / Hot 1.5L Dispenser Tanks', '18-Inch / 20-Inch Fan Blade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e4efcd5c-b03d-4a92-ab02-f3f5a15919da', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', 'b85d3850-430a-46b5-8234-f0cbb3f35180', 'el_blenders_smoothie_makers_jar_mat', 'Container / Blade Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tritan Unbreakable BPA-Free Plastic', 'Thermal Shock Glass Jug', 'Stainless Steel Dual Blades & Cups', 'ABS Plastic Housing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c241476f-1bea-4882-ae71-6264f30c67f9', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', 'b85d3850-430a-46b5-8234-f0cbb3f35180', 'el_blenders_smoothie_makers_speed_setting', 'Speed Control / Modes', 'select'::attr_type, false, true, true, 4, ARRAY['Stepless Variable Speed Dial + Pulse', '3-Speed Mechanical Push Buttons', 'Pre-Programmed Smart Touch Functions (Ice Crush / Smoothie)', 'Hot & Cold Faucets + Refrigerator Base']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('aa6c7a03-7daf-4ce0-a9f8-09ad7e078419', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', 'b85d3850-430a-46b5-8234-f0cbb3f35180', 'el_blenders_smoothie_makers_accessories', 'Included Attachments', 'select'::attr_type, false, true, true, 5, ARRAY['Includes Dry Spice Grinder Mill', 'Multi-Blade Food Processor Kit', 'Grinding Cup + Meat Mincer Attachment', 'Remote Control Unit Included']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('93c27603-e595-452b-a3ba-980fa22dfc17', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', 'b85d3850-430a-46b5-8234-f0cbb3f35180', 'el_blenders_smoothie_makers_color', 'Colour / Style', 'select'::attr_type, false, true, true, 6, ARRAY['Silver Stainless / Black', 'Glossy Pure White', 'Red Accent Finish', 'Charcoal Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f2695de1-ab8c-4c09-aaa8-4106860e71ca', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'bf8c0777-7dad-4daf-9448-5b57ea7b05b0', 'el_built_in_ovens_hobs_burners', 'Burner / Hotplate Setup', 'select'::attr_type, true, true, true, 1, ARRAY['4 Gas Burners (50x50cm / 60x60cm)', '5 Gas Burners with Center Wok (90x60cm)', '3 Gas + 1 Electric Hotplate', 'Built-in 4-Zone Induction Hob', 'Countertop Microwave 20L-30L']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('82805fe4-cf30-4b12-add1-cdc93e1b6bd7', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'bf8c0777-7dad-4daf-9448-5b57ea7b05b0', 'el_built_in_ovens_hobs_oven_type', 'Oven System & Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gas Oven with Rotisserie Grill', 'Dual Gas/Electric Oven with Convection Fan', 'Built-In 70L Electric Convection Oven', 'Microwave + Quartz Grill Combo', 'Solo Microwave (Heating Only)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('078e6e98-fc09-4956-a46f-6e4f4a6eb908', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'bf8c0777-7dad-4daf-9448-5b57ea7b05b0', 'el_built_in_ovens_hobs_ignition', 'Ignition & Safety', 'select'::attr_type, false, true, true, 3, ARRAY['One-Touch Auto Electric Ignition + FFD Flame Failure Safety', 'Standard Auto Ignition Button', 'Manual Match Ignition']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7279ee6b-3f2e-4170-a606-8736f5353341', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'bf8c0777-7dad-4daf-9448-5b57ea7b05b0', 'el_built_in_ovens_hobs_finish', 'Hob / Body Material', 'select'::attr_type, true, true, true, 4, ARRAY['Stainless Steel Heavy Gauge', 'Black Toughened Ceramic Glass', 'Black Matte Powder Coated', 'White Enamel Top']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6a8f1f7d-6fe2-47f2-ab0b-4e022e4d786a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'bf8c0777-7dad-4daf-9448-5b57ea7b05b0', 'el_built_in_ovens_hobs_grate', 'Pan Support Grates', 'select'::attr_type, false, true, true, 5, ARRAY['Cast Iron Heavy-Duty Trivets', 'Enamelled Steel Wire Grates']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d74b31e7-b357-425e-ab49-3285e934f55e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'bf8c0777-7dad-4daf-9448-5b57ea7b05b0', 'el_built_in_ovens_hobs_power_watts', 'Electrical Power / Microwave Output', 'select'::attr_type, false, true, true, 6, ARRAY['700W - 800W Microwave', '900W - 1,100W Microwave & Grill', '2,500W - 3,500W Heavy Oven', 'Gas Operated (Low Electric Load)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1e866a5e-d848-40be-acf8-8db0701a32ea', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'fa8c4b98-ec94-4408-9381-88c2b1126103', 'el_ceiling_standing_fans_power_w', 'Motor Power Rating (Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['300W - 500W Standard Motor', '600W - 1,000W Heavy Duty Motor', '1,500W - 2,200W Commercial High Speed Motor', '50W - 75W Fan Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('264c44a6-9247-48c4-a21d-a85f55df1d33', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'fa8c4b98-ec94-4408-9381-88c2b1126103', 'el_ceiling_standing_fans_capacity_l', 'Jar / Tank Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['1.5 Litres Standard Jug', '2.0 Litres Commercial Unbreakable Jar', '3.0L Food Processor Bowl', 'Cold 3.5L / Hot 1.5L Dispenser Tanks', '18-Inch / 20-Inch Fan Blade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7da18e48-5d9a-4fe2-abee-b0b3656023c2', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'fa8c4b98-ec94-4408-9381-88c2b1126103', 'el_ceiling_standing_fans_jar_mat', 'Container / Blade Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tritan Unbreakable BPA-Free Plastic', 'Thermal Shock Glass Jug', 'Stainless Steel Dual Blades & Cups', 'ABS Plastic Housing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ca59c9c5-3f4e-43bb-abc1-212767e57403', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'fa8c4b98-ec94-4408-9381-88c2b1126103', 'el_ceiling_standing_fans_speed_setting', 'Speed Control / Modes', 'select'::attr_type, false, true, true, 4, ARRAY['Stepless Variable Speed Dial + Pulse', '3-Speed Mechanical Push Buttons', 'Pre-Programmed Smart Touch Functions (Ice Crush / Smoothie)', 'Hot & Cold Faucets + Refrigerator Base']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('af3932e1-167e-45be-ad9d-51224960edc1', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'fa8c4b98-ec94-4408-9381-88c2b1126103', 'el_ceiling_standing_fans_accessories', 'Included Attachments', 'select'::attr_type, false, true, true, 5, ARRAY['Includes Dry Spice Grinder Mill', 'Multi-Blade Food Processor Kit', 'Grinding Cup + Meat Mincer Attachment', 'Remote Control Unit Included']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('42a73087-0d0d-4d0e-af03-12598728c251', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'fa8c4b98-ec94-4408-9381-88c2b1126103', 'el_ceiling_standing_fans_color', 'Colour / Style', 'select'::attr_type, false, true, true, 6, ARRAY['Silver Stainless / Black', 'Glossy Pure White', 'Red Accent Finish', 'Charcoal Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6b99fbcd-5f76-4a01-ac9e-014b76add451', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bf66b159-4edd-4c05-9e78-05896e545fce', 'el_chest_deep_freezers_capacity', 'Total Net Capacity (Litres)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 150 Litres (Compact / Bar)', '180L - 250L (Medium Double Door)', '300L - 450L (Family Sized)', '500L - 650L (American Side-by-Side)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b78ce552-1f21-464a-a28c-d9b2f9006cc1', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bf66b159-4edd-4c05-9e78-05896e545fce', 'el_chest_deep_freezers_door_type', 'Door Configuration / Type', 'select'::attr_type, true, true, true, 2, ARRAY['Side-by-Side Dual Doors', 'French Door 4-Door Luxury', 'Double Door Top Mount Freezer', 'Double Door Bottom Mount Freezer', 'Single Door Refrigerator', 'Chest Deep Freezer (Top Opening)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bd98df20-0497-478d-ab97-d787f4160dca', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bf66b159-4edd-4c05-9e78-05896e545fce', 'el_chest_deep_freezers_inverter', 'Compressor Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Smart Inverter Digital Compressor (Energy Saving)', 'Linear Inverter Fast Cooling', 'Standard Reciprocating Compressor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5ad93b14-ebcf-47c5-a543-4ed2d2b63c1f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bf66b159-4edd-4c05-9e78-05896e545fce', 'el_chest_deep_freezers_defrost', 'Cooling & Defrost System', 'select'::attr_type, true, true, true, 4, ARRAY['Total No Frost (Multi Airflow Frost-Free)', 'Direct Cool / Semi-Auto Defrost', 'Fast Deep Freeze Technology']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('17792782-b7b1-4931-a27b-0e66a3127588', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bf66b159-4edd-4c05-9e78-05896e545fce', 'el_chest_deep_freezers_dispenser', 'Water Dispenser & Ice Maker', 'select'::attr_type, false, true, true, 5, ARRAY['Non-Plumbed External Water Dispenser', 'Auto Ice Maker & Water Dispenser', 'Manual Twist Ice Tray Inside', 'No Dispenser']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e12da395-230d-4611-a33f-29585900d18b', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bf66b159-4edd-4c05-9e78-05896e545fce', 'el_chest_deep_freezers_finish', 'Exterior Finish & Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Stainless Steel Silver', 'Matte Black Stainless', 'Mirror Glass Finish Door', 'Classic White Enamel']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('447a5ce5-2809-4444-a4c0-391be858e0f5', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '136a8566-658a-46df-94e4-7fbeb7777041', 'el_convection_combination_microwaves_burners', 'Burner / Hotplate Setup', 'select'::attr_type, true, true, true, 1, ARRAY['4 Gas Burners (50x50cm / 60x60cm)', '5 Gas Burners with Center Wok (90x60cm)', '3 Gas + 1 Electric Hotplate', 'Built-in 4-Zone Induction Hob', 'Countertop Microwave 20L-30L']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8e511447-6e3f-4f6a-a449-288533cbb88a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '136a8566-658a-46df-94e4-7fbeb7777041', 'el_convection_combination_microwaves_oven_type', 'Oven System & Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gas Oven with Rotisserie Grill', 'Dual Gas/Electric Oven with Convection Fan', 'Built-In 70L Electric Convection Oven', 'Microwave + Quartz Grill Combo', 'Solo Microwave (Heating Only)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('249edb58-3295-41ac-a3f9-f722f7c7c3b8', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '136a8566-658a-46df-94e4-7fbeb7777041', 'el_convection_combination_microwaves_ignition', 'Ignition & Safety', 'select'::attr_type, false, true, true, 3, ARRAY['One-Touch Auto Electric Ignition + FFD Flame Failure Safety', 'Standard Auto Ignition Button', 'Manual Match Ignition']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('853a99d5-1b98-4f1e-a36b-3f0674b89e3b', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '136a8566-658a-46df-94e4-7fbeb7777041', 'el_convection_combination_microwaves_finish', 'Hob / Body Material', 'select'::attr_type, true, true, true, 4, ARRAY['Stainless Steel Heavy Gauge', 'Black Toughened Ceramic Glass', 'Black Matte Powder Coated', 'White Enamel Top']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e1e90337-660f-4c47-a57e-f4f431d4d34f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '136a8566-658a-46df-94e4-7fbeb7777041', 'el_convection_combination_microwaves_grate', 'Pan Support Grates', 'select'::attr_type, false, true, true, 5, ARRAY['Cast Iron Heavy-Duty Trivets', 'Enamelled Steel Wire Grates']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8916b165-e7b8-46c0-a046-ae06e2ee0ca0', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '136a8566-658a-46df-94e4-7fbeb7777041', 'el_convection_combination_microwaves_power_watts', 'Electrical Power / Microwave Output', 'select'::attr_type, false, true, true, 6, ARRAY['700W - 800W Microwave', '900W - 1,100W Microwave & Grill', '2,500W - 3,500W Heavy Oven', 'Gas Operated (Low Electric Load)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('27163c3a-bb5a-4baa-a942-0e508a2e314d', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'de893fcd-ecbb-47db-a442-4dd5921da71b', 'el_cooker_hoods_extractors_burners', 'Burner / Hotplate Setup', 'select'::attr_type, true, true, true, 1, ARRAY['4 Gas Burners (50x50cm / 60x60cm)', '5 Gas Burners with Center Wok (90x60cm)', '3 Gas + 1 Electric Hotplate', 'Built-in 4-Zone Induction Hob', 'Countertop Microwave 20L-30L']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('77aa4519-302b-4acb-a0f9-c43e4075b100', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'de893fcd-ecbb-47db-a442-4dd5921da71b', 'el_cooker_hoods_extractors_oven_type', 'Oven System & Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gas Oven with Rotisserie Grill', 'Dual Gas/Electric Oven with Convection Fan', 'Built-In 70L Electric Convection Oven', 'Microwave + Quartz Grill Combo', 'Solo Microwave (Heating Only)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4cd92f7a-860b-4e31-acb2-585d9018d8cc', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'de893fcd-ecbb-47db-a442-4dd5921da71b', 'el_cooker_hoods_extractors_ignition', 'Ignition & Safety', 'select'::attr_type, false, true, true, 3, ARRAY['One-Touch Auto Electric Ignition + FFD Flame Failure Safety', 'Standard Auto Ignition Button', 'Manual Match Ignition']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('166e66eb-c1ad-4fd0-afde-999d85389d13', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'de893fcd-ecbb-47db-a442-4dd5921da71b', 'el_cooker_hoods_extractors_finish', 'Hob / Body Material', 'select'::attr_type, true, true, true, 4, ARRAY['Stainless Steel Heavy Gauge', 'Black Toughened Ceramic Glass', 'Black Matte Powder Coated', 'White Enamel Top']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('45309a41-c7c2-41f6-ac98-4c119cbbfdc3', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'de893fcd-ecbb-47db-a442-4dd5921da71b', 'el_cooker_hoods_extractors_grate', 'Pan Support Grates', 'select'::attr_type, false, true, true, 5, ARRAY['Cast Iron Heavy-Duty Trivets', 'Enamelled Steel Wire Grates']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7a33ba5c-730e-4b98-a8c3-23b314a9036e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', 'de893fcd-ecbb-47db-a442-4dd5921da71b', 'el_cooker_hoods_extractors_power_watts', 'Electrical Power / Microwave Output', 'select'::attr_type, false, true, true, 6, ARRAY['700W - 800W Microwave', '900W - 1,100W Microwave & Grill', '2,500W - 3,500W Heavy Oven', 'Gas Operated (Low Electric Load)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('93089013-3eac-4e80-a49c-2b984572c32a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '5651f0be-0ce5-4291-893a-b4e34b169950', 'el_display_commercial_refrigerators_capacity', 'Total Net Capacity (Litres)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 150 Litres (Compact / Bar)', '180L - 250L (Medium Double Door)', '300L - 450L (Family Sized)', '500L - 650L (American Side-by-Side)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('087410b6-b2fc-417b-a4f7-5e97a9cfba8e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '5651f0be-0ce5-4291-893a-b4e34b169950', 'el_display_commercial_refrigerators_door_type', 'Door Configuration / Type', 'select'::attr_type, true, true, true, 2, ARRAY['Side-by-Side Dual Doors', 'French Door 4-Door Luxury', 'Double Door Top Mount Freezer', 'Double Door Bottom Mount Freezer', 'Single Door Refrigerator', 'Chest Deep Freezer (Top Opening)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5b28dc65-7640-43a2-a8c7-5cfa5a1e488b', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '5651f0be-0ce5-4291-893a-b4e34b169950', 'el_display_commercial_refrigerators_inverter', 'Compressor Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Smart Inverter Digital Compressor (Energy Saving)', 'Linear Inverter Fast Cooling', 'Standard Reciprocating Compressor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('53153e71-002c-4fe8-aa18-317389ea8762', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '5651f0be-0ce5-4291-893a-b4e34b169950', 'el_display_commercial_refrigerators_defrost', 'Cooling & Defrost System', 'select'::attr_type, true, true, true, 4, ARRAY['Total No Frost (Multi Airflow Frost-Free)', 'Direct Cool / Semi-Auto Defrost', 'Fast Deep Freeze Technology']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('14542dda-627f-4f21-ac6e-7f9a2b58719f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '5651f0be-0ce5-4291-893a-b4e34b169950', 'el_display_commercial_refrigerators_dispenser', 'Water Dispenser & Ice Maker', 'select'::attr_type, false, true, true, 5, ARRAY['Non-Plumbed External Water Dispenser', 'Auto Ice Maker & Water Dispenser', 'Manual Twist Ice Tray Inside', 'No Dispenser']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3a99fd61-485d-4d66-a8d7-de6478912435', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '5651f0be-0ce5-4291-893a-b4e34b169950', 'el_display_commercial_refrigerators_finish', 'Exterior Finish & Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Stainless Steel Silver', 'Matte Black Stainless', 'Mirror Glass Finish Door', 'Classic White Enamel']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d9ee278e-42ab-40b8-ac92-08dcc23135d2', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bc8c0a83-7a52-4d6c-b633-4eeb504fbdf6', 'el_double_door_side_by_side_refrigerators_capacity', 'Total Net Capacity (Litres)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 150 Litres (Compact / Bar)', '180L - 250L (Medium Double Door)', '300L - 450L (Family Sized)', '500L - 650L (American Side-by-Side)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('863bccfb-d3c7-4c8a-ad11-80499a0263ac', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bc8c0a83-7a52-4d6c-b633-4eeb504fbdf6', 'el_double_door_side_by_side_refrigerators_door_type', 'Door Configuration / Type', 'select'::attr_type, true, true, true, 2, ARRAY['Side-by-Side Dual Doors', 'French Door 4-Door Luxury', 'Double Door Top Mount Freezer', 'Double Door Bottom Mount Freezer', 'Single Door Refrigerator', 'Chest Deep Freezer (Top Opening)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b493842b-6e3a-4c0e-aedb-72e9c7fbfbe1', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bc8c0a83-7a52-4d6c-b633-4eeb504fbdf6', 'el_double_door_side_by_side_refrigerators_inverter', 'Compressor Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Smart Inverter Digital Compressor (Energy Saving)', 'Linear Inverter Fast Cooling', 'Standard Reciprocating Compressor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c72797d0-5016-4d3e-aa29-687343dcbcfe', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bc8c0a83-7a52-4d6c-b633-4eeb504fbdf6', 'el_double_door_side_by_side_refrigerators_defrost', 'Cooling & Defrost System', 'select'::attr_type, true, true, true, 4, ARRAY['Total No Frost (Multi Airflow Frost-Free)', 'Direct Cool / Semi-Auto Defrost', 'Fast Deep Freeze Technology']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('57f34138-6c83-4b6e-a2a4-cbb5bdd6dcdb', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bc8c0a83-7a52-4d6c-b633-4eeb504fbdf6', 'el_double_door_side_by_side_refrigerators_dispenser', 'Water Dispenser & Ice Maker', 'select'::attr_type, false, true, true, 5, ARRAY['Non-Plumbed External Water Dispenser', 'Auto Ice Maker & Water Dispenser', 'Manual Twist Ice Tray Inside', 'No Dispenser']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('376be8f4-0a16-4913-a018-a2faa4a451ea', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', 'bc8c0a83-7a52-4d6c-b633-4eeb504fbdf6', 'el_double_door_side_by_side_refrigerators_finish', 'Exterior Finish & Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Stainless Steel Silver', 'Matte Black Stainless', 'Mirror Glass Finish Door', 'Classic White Enamel']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('55548c03-49bc-4648-a258-94fbef6051c5', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', '06042488-f7e4-47cd-8957-f0c5cc01907b', 'el_exhaust_industrial_ventilation_fans_power_w', 'Motor Power Rating (Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['300W - 500W Standard Motor', '600W - 1,000W Heavy Duty Motor', '1,500W - 2,200W Commercial High Speed Motor', '50W - 75W Fan Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('73e4f837-dd9e-40d2-ad3c-2193870b2472', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', '06042488-f7e4-47cd-8957-f0c5cc01907b', 'el_exhaust_industrial_ventilation_fans_capacity_l', 'Jar / Tank Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['1.5 Litres Standard Jug', '2.0 Litres Commercial Unbreakable Jar', '3.0L Food Processor Bowl', 'Cold 3.5L / Hot 1.5L Dispenser Tanks', '18-Inch / 20-Inch Fan Blade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6b59ccff-89c2-42ee-a799-e9f2c4f7b120', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', '06042488-f7e4-47cd-8957-f0c5cc01907b', 'el_exhaust_industrial_ventilation_fans_jar_mat', 'Container / Blade Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tritan Unbreakable BPA-Free Plastic', 'Thermal Shock Glass Jug', 'Stainless Steel Dual Blades & Cups', 'ABS Plastic Housing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e7364c98-156c-40c8-a5e9-3ee90d18053e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', '06042488-f7e4-47cd-8957-f0c5cc01907b', 'el_exhaust_industrial_ventilation_fans_speed_setting', 'Speed Control / Modes', 'select'::attr_type, false, true, true, 4, ARRAY['Stepless Variable Speed Dial + Pulse', '3-Speed Mechanical Push Buttons', 'Pre-Programmed Smart Touch Functions (Ice Crush / Smoothie)', 'Hot & Cold Faucets + Refrigerator Base']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6125a93b-d66d-41e1-a409-5a9ed4c55d3f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', '06042488-f7e4-47cd-8957-f0c5cc01907b', 'el_exhaust_industrial_ventilation_fans_accessories', 'Included Attachments', 'select'::attr_type, false, true, true, 5, ARRAY['Includes Dry Spice Grinder Mill', 'Multi-Blade Food Processor Kit', 'Grinding Cup + Meat Mincer Attachment', 'Remote Control Unit Included']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f61a0fbc-20d8-4a60-ab18-45f699e69266', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', '06042488-f7e4-47cd-8957-f0c5cc01907b', 'el_exhaust_industrial_ventilation_fans_color', 'Colour / Style', 'select'::attr_type, false, true, true, 6, ARRAY['Silver Stainless / Black', 'Glossy Pure White', 'Red Accent Finish', 'Charcoal Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1ecdf8cd-75a9-41be-af56-8a70e0b1b6b5', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '920cbca7-2261-4c14-8e73-6b402cbeb263', 'el_food_processors_grinders_gen', 'Generation / Architecture', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core 14th Gen / Ultra 200', 'AMD Ryzen 7000 / 9000 Series', 'NVIDIA GeForce RTX 40 Series (Ada Lovelace)', 'AMD Radeon RX 7000 Series', 'DDR5 High Speed Memory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4833469d-38c0-4545-a649-8945042780d4', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '920cbca7-2261-4c14-8e73-6b402cbeb263', 'el_food_processors_grinders_spec_val', 'Core Spec / VRAM / Wattage', 'select'::attr_type, true, true, true, 2, ARRAY['8GB VRAM GDDR6', '12GB - 16GB VRAM GDDR6X', '24GB VRAM GDDR6X (Flagship)', '650W - 750W 80+ Gold', '850W - 1000W 80+ Gold/Platinum', '32GB DDR5 (2x16GB) 6000MHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('38b2bfd2-60dc-4fc8-ad99-9a19212e3a1e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '920cbca7-2261-4c14-8e73-6b402cbeb263', 'el_food_processors_grinders_socket_form', 'Socket / Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['LGA1700 (Intel 12th-14th Gen)', 'LGA1851 (Intel Core Ultra)', 'AM5 (AMD Ryzen 7000/9000)', 'ATX Mid-Tower', 'Micro-ATX Compact']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('817b58ce-d924-479c-a206-62cea2517530', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '920cbca7-2261-4c14-8e73-6b402cbeb263', 'el_food_processors_grinders_cooling', 'Cooling / Thermal Design', 'select'::attr_type, false, true, true, 4, ARRAY['Triple-Fan Axial Cooling System', 'Dual-Fan Compact Cooler', 'Liquid AIO Cooler Compatible', 'Modular Cable Management']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2891445a-64ea-45e9-a3d2-1d913ab25780', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '920cbca7-2261-4c14-8e73-6b402cbeb263', 'el_food_processors_grinders_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box / Tested 100%', 'Foreign Used (Grade A)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e6974d9d-36cb-49a8-af53-d2f7c3f2433c', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '920cbca7-2261-4c14-8e73-6b402cbeb263', 'el_food_processors_grinders_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['3 Years Manufacturer Warranty', '2 Years Warranty', '1 Year Warranty', '6 Months Store Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ad3cf3c4-d66e-4344-ada8-c1da366a7983', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', '3678dd6e-be84-4b60-b8a0-169cc7b672f0', 'el_freestanding_gas_cookers_burners', 'Burner / Hotplate Setup', 'select'::attr_type, true, true, true, 1, ARRAY['4 Gas Burners (50x50cm / 60x60cm)', '5 Gas Burners with Center Wok (90x60cm)', '3 Gas + 1 Electric Hotplate', 'Built-in 4-Zone Induction Hob', 'Countertop Microwave 20L-30L']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a2b7d325-9c59-480d-ac5c-02b9ecb0732b', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', '3678dd6e-be84-4b60-b8a0-169cc7b672f0', 'el_freestanding_gas_cookers_oven_type', 'Oven System & Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gas Oven with Rotisserie Grill', 'Dual Gas/Electric Oven with Convection Fan', 'Built-In 70L Electric Convection Oven', 'Microwave + Quartz Grill Combo', 'Solo Microwave (Heating Only)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('26db72a1-48fc-4132-a671-c092c4f5ae0a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', '3678dd6e-be84-4b60-b8a0-169cc7b672f0', 'el_freestanding_gas_cookers_ignition', 'Ignition & Safety', 'select'::attr_type, false, true, true, 3, ARRAY['One-Touch Auto Electric Ignition + FFD Flame Failure Safety', 'Standard Auto Ignition Button', 'Manual Match Ignition']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5f2db80b-c6f0-41fe-acda-1b952a831c67', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', '3678dd6e-be84-4b60-b8a0-169cc7b672f0', 'el_freestanding_gas_cookers_finish', 'Hob / Body Material', 'select'::attr_type, true, true, true, 4, ARRAY['Stainless Steel Heavy Gauge', 'Black Toughened Ceramic Glass', 'Black Matte Powder Coated', 'White Enamel Top']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5d485254-c384-4066-a08c-8566d733dac1', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', '3678dd6e-be84-4b60-b8a0-169cc7b672f0', 'el_freestanding_gas_cookers_grate', 'Pan Support Grates', 'select'::attr_type, false, true, true, 5, ARRAY['Cast Iron Heavy-Duty Trivets', 'Enamelled Steel Wire Grates']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('64f58680-ccf7-4b36-a3bf-ebd0d7479412', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '5f720de3-c23b-4f0d-b670-b48866a622ee', '3678dd6e-be84-4b60-b8a0-169cc7b672f0', 'el_freestanding_gas_cookers_power_watts', 'Electrical Power / Microwave Output', 'select'::attr_type, false, true, true, 6, ARRAY['700W - 800W Microwave', '900W - 1,100W Microwave & Grill', '2,500W - 3,500W Heavy Oven', 'Gas Operated (Low Electric Load)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6e3a956f-c5dc-4c33-aad4-ac63b48970d0', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', 'cb7334cf-11a2-47c9-bbf7-d74fd19547c6', 'el_front_load_washing_machines_capacity_kg', 'Washing Capacity (KG)', 'select'::attr_type, true, true, true, 1, ARRAY['6.0 KG - 7.0 KG (Compact Family)', '8.0 KG - 9.0 KG (Standard Household)', '10.0 KG - 12.0 KG (Large Duvets / Blankets)', '15.0 KG+ Heavy Commercial / Multi-Load']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d0a04b7b-46e3-4c8f-ae6b-a36662abffcd', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', 'cb7334cf-11a2-47c9-bbf7-d74fd19547c6', 'el_front_load_washing_machines_load_type', 'Machine Type / Loading', 'select'::attr_type, true, true, true, 2, ARRAY['Front-Load Automatic (Water & Energy Efficient)', 'Top-Load Fully Automatic', 'Twin-Tub Semi-Automatic (Washer + Spinner)', 'Washer-Dryer 2-in-1 Combo', 'Vented / Condenser Tumble Dryer']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c52cd70f-a33a-4c81-ad02-8bda2ca922de', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', 'cb7334cf-11a2-47c9-bbf7-d74fd19547c6', 'el_front_load_washing_machines_motor', 'Motor Drive Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Direct Drive Inverter Motor (Silent & Durable)', 'Belt Drive Inverter', 'Standard Universal Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6ff2ab19-0e3e-46e7-a769-36333a3f5214', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', 'cb7334cf-11a2-47c9-bbf7-d74fd19547c6', 'el_front_load_washing_machines_spin_speed', 'Max Spin Speed (RPM)', 'select'::attr_type, false, true, true, 4, ARRAY['1,400 RPM (Ultra Dry)', '1,200 RPM Fast Spin', '1,000 RPM Standard', '800 RPM Gentle']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9d51804b-1957-4825-a991-2a6b6e4bad57', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', 'cb7334cf-11a2-47c9-bbf7-d74fd19547c6', 'el_front_load_washing_machines_steam', 'Steam Wash & Allergy Care', 'boolean'::attr_type, false, true, true, 5, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('32e0f921-8dd5-4581-aaeb-e1774a1848ca', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', 'cb7334cf-11a2-47c9-bbf7-d74fd19547c6', 'el_front_load_washing_machines_color', 'Body Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Titanium Grey / Dark Metallic', 'Classic Pure White', 'Matte Black', 'Silver']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('304795a2-a3a5-4426-a245-f0a4355d5288', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '0386dc94-bd85-4053-b334-e004efaf4c0a', 'el_inverter_air_conditioners_capacity_hp', 'Cooling Capacity (Horsepower / BTU)', 'select'::attr_type, true, true, true, 1, ARRAY['1.0 HP (9,000 BTU) - Small Bedroom', '1.5 HP (12,000 BTU) - Master Bedroom', '2.0 HP (18,000 BTU) - Living Room', '2.5 HP (24,000 BTU) - Large Living Area', '3.0 HP (28,000+ BTU) - Commercial Hall']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('986d5f92-901b-4bc9-aa32-09a7319e41f2', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '0386dc94-bd85-4053-b334-e004efaf4c0a', 'el_inverter_air_conditioners_inverter_tech', 'Inverter Technology', 'select'::attr_type, true, true, true, 2, ARRAY['Dual Inverter / T3 Tropical Inverter (60% Energy Save)', 'GenCool (Operates on Small 1kVA+ Generator)', 'Non-Inverter Standard High-Speed Cooling']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7ce7c76e-656c-4e3e-ad7f-c315a7836a73', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '0386dc94-bd85-4053-b334-e004efaf4c0a', 'el_inverter_air_conditioners_form_factor', 'AC Unit Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['Wall-Mounted Split Unit', 'Floor-Standing / Tower Air Conditioner', 'Ceiling Cassette Air Conditioner', 'Portable Rolling Mobile AC', 'Window Air Conditioner']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8bd2f286-90fd-4e62-aaf9-10e17d074580', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '0386dc94-bd85-4053-b334-e004efaf4c0a', 'el_inverter_air_conditioners_condenser', 'Condenser Pipe & Fin Material', 'select'::attr_type, true, true, true, 4, ARRAY['100% Pure Copper Gold Fin (Anti-Corrosion)', 'Copper Blue Fin (Coastal Weather Resistance)', 'Aluminum Fin Coil']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('107994c6-cec5-4b75-aa12-7c2769868447', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '0386dc94-bd85-4053-b334-e004efaf4c0a', 'el_inverter_air_conditioners_gas_type', 'Refrigerant Eco Gas', 'select'::attr_type, false, true, true, 5, ARRAY['R32 High-Efficiency Eco Friendly Gas', 'R410A Eco Refrigerant Gas']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c7e7cf83-e4eb-4b58-a891-bef59e825620', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '0386dc94-bd85-4053-b334-e004efaf4c0a', 'el_inverter_air_conditioners_smart_features', 'Smart & Air Purification Features', 'select'::attr_type, false, true, true, 6, ARRAY['Wi-Fi App Control + Smart Diagnosis', 'Ionizer Air Purifier & Anti-Bacterial Filter', 'Fast Turbo Jet Cool Only', 'Digital Hidden LED Temperature Display']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('920feaf8-135e-46c4-a8f4-a07990915920', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, '5097ebc8-c134-4f01-a560-61c487e25def', 'el_refrigerators_freezers_washers_capacity', 'Total Net Capacity (Litres)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 150 Litres (Compact / Bar)', '180L - 250L (Medium Double Door)', '300L - 450L (Family Sized)', '500L - 650L (American Side-by-Side)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fe4076e6-5981-4d2b-a2d1-dc1ee524ccd6', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, '5097ebc8-c134-4f01-a560-61c487e25def', 'el_refrigerators_freezers_washers_door_type', 'Door Configuration / Type', 'select'::attr_type, true, true, true, 2, ARRAY['Side-by-Side Dual Doors', 'French Door 4-Door Luxury', 'Double Door Top Mount Freezer', 'Double Door Bottom Mount Freezer', 'Single Door Refrigerator', 'Chest Deep Freezer (Top Opening)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e7120921-a4e7-4d3d-a57b-2d1782930355', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, '5097ebc8-c134-4f01-a560-61c487e25def', 'el_refrigerators_freezers_washers_inverter', 'Compressor Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Smart Inverter Digital Compressor (Energy Saving)', 'Linear Inverter Fast Cooling', 'Standard Reciprocating Compressor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('83327325-0da9-41dd-a12f-4a52b3ec6555', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, '5097ebc8-c134-4f01-a560-61c487e25def', 'el_refrigerators_freezers_washers_defrost', 'Cooling & Defrost System', 'select'::attr_type, true, true, true, 4, ARRAY['Total No Frost (Multi Airflow Frost-Free)', 'Direct Cool / Semi-Auto Defrost', 'Fast Deep Freeze Technology']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bac4b68d-9d46-445b-a0f1-c0fea7ff89b0', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, '5097ebc8-c134-4f01-a560-61c487e25def', 'el_refrigerators_freezers_washers_dispenser', 'Water Dispenser & Ice Maker', 'select'::attr_type, false, true, true, 5, ARRAY['Non-Plumbed External Water Dispenser', 'Auto Ice Maker & Water Dispenser', 'Manual Twist Ice Tray Inside', 'No Dispenser']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0f9b3c09-3aea-4416-ad91-111f8c97ec03', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, '5097ebc8-c134-4f01-a560-61c487e25def', 'el_refrigerators_freezers_washers_finish', 'Exterior Finish & Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Stainless Steel Silver', 'Matte Black Stainless', 'Mirror Glass Finish Door', 'Classic White Enamel']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('110f4199-3871-453c-a2f6-4dddf8828dd0', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '29ca546d-f99d-46af-8501-45a1d8e9953f', 'el_single_door_refrigerators_capacity', 'Total Net Capacity (Litres)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 150 Litres (Compact / Bar)', '180L - 250L (Medium Double Door)', '300L - 450L (Family Sized)', '500L - 650L (American Side-by-Side)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5814b25a-cb26-4f22-ae1e-8cd5706804e0', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '29ca546d-f99d-46af-8501-45a1d8e9953f', 'el_single_door_refrigerators_door_type', 'Door Configuration / Type', 'select'::attr_type, true, true, true, 2, ARRAY['Side-by-Side Dual Doors', 'French Door 4-Door Luxury', 'Double Door Top Mount Freezer', 'Double Door Bottom Mount Freezer', 'Single Door Refrigerator', 'Chest Deep Freezer (Top Opening)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('62c60c17-ea85-4037-ae0e-4c503bd1ada7', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '29ca546d-f99d-46af-8501-45a1d8e9953f', 'el_single_door_refrigerators_inverter', 'Compressor Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Smart Inverter Digital Compressor (Energy Saving)', 'Linear Inverter Fast Cooling', 'Standard Reciprocating Compressor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('95d21450-6eb6-4473-a46e-f26f37485a0f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '29ca546d-f99d-46af-8501-45a1d8e9953f', 'el_single_door_refrigerators_defrost', 'Cooling & Defrost System', 'select'::attr_type, true, true, true, 4, ARRAY['Total No Frost (Multi Airflow Frost-Free)', 'Direct Cool / Semi-Auto Defrost', 'Fast Deep Freeze Technology']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c65a00ab-fb7b-4c21-af42-94150dd44d60', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '29ca546d-f99d-46af-8501-45a1d8e9953f', 'el_single_door_refrigerators_dispenser', 'Water Dispenser & Ice Maker', 'select'::attr_type, false, true, true, 5, ARRAY['Non-Plumbed External Water Dispenser', 'Auto Ice Maker & Water Dispenser', 'Manual Twist Ice Tray Inside', 'No Dispenser']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9414c41a-4dba-4073-a1ee-9a579f4395fe', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '65398f28-6ca4-4f24-a3d5-0e9b97d0473e', '29ca546d-f99d-46af-8501-45a1d8e9953f', 'el_single_door_refrigerators_finish', 'Exterior Finish & Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Stainless Steel Silver', 'Matte Black Stainless', 'Mirror Glass Finish Door', 'Classic White Enamel']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('eef668ee-9bab-4a2d-af33-39c5a531c4b5', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0', 'el_smart_tvs_audio_power_screen_size', 'Screen Size Class', 'select'::attr_type, true, true, true, 1, ARRAY['43-inch', '50-inch', '55-inch', '65-inch', '75-inch', '85-inch', '98-inch Large Format']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('28f87f66-b6a6-44c1-aee2-7b33beb3a688', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0', 'el_smart_tvs_audio_power_display_tech', 'Panel & Backlight Technology', 'select'::attr_type, true, true, true, 2, ARRAY['OLED (Self-Lit Pixels)', 'QLED Quantum Dot', 'Mini-LED High Peak Brightness', '4K UHD Direct-LED Backlight', 'Nanocell / Crystal UHD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('91c1dab4-2c6f-45d8-a57a-2dc2207abb95', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0', 'el_smart_tvs_audio_power_resolution', 'Display Resolution', 'select'::attr_type, true, true, true, 3, ARRAY['4K Ultra HD (3840 x 2160)', '8K UHD (7680 x 4320)', 'Full HD 1080p']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1b8ee06a-daf3-4156-a1b1-703bb6df59fb', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0', 'el_smart_tvs_audio_power_smart_os', 'Smart TV Operating System', 'select'::attr_type, true, true, true, 4, ARRAY['Google TV / Android TV', 'LG webOS Smart Platform', 'Samsung Tizen OS', 'Vidaa OS / Roku TV']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e6b5e217-f5c8-451e-a53f-71fe7d81b2db', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0', 'el_smart_tvs_audio_power_refresh_rate', 'Native Refresh Rate', 'select'::attr_type, false, true, true, 5, ARRAY['120Hz Native (VRR / ALLM Gaming)', '144Hz Native Gaming', '60Hz Smooth Motion']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4c897f86-957a-4a3a-a9f5-434ee92f0f18', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0', 'el_smart_tvs_audio_power_audio_hdmi', 'Audio & HDMI Specification', 'select'::attr_type, false, true, true, 6, ARRAY['Dolby Atmos + 4x HDMI 2.1 eARC', 'Dolby Audio + 3x HDMI 2.0', 'DTS Virtual:X + Optical Output']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('598437d7-ce24-46f9-aa8e-8dbfe7beb656', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '2733cf98-1977-4c9e-9d7c-35ecfc918ea2', 'el_solo_grill_microwaves_burners', 'Burner / Hotplate Setup', 'select'::attr_type, true, true, true, 1, ARRAY['4 Gas Burners (50x50cm / 60x60cm)', '5 Gas Burners with Center Wok (90x60cm)', '3 Gas + 1 Electric Hotplate', 'Built-in 4-Zone Induction Hob', 'Countertop Microwave 20L-30L']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('204a02a5-228f-4fd7-a140-3e49b4fc72b7', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '2733cf98-1977-4c9e-9d7c-35ecfc918ea2', 'el_solo_grill_microwaves_oven_type', 'Oven System & Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['Gas Oven with Rotisserie Grill', 'Dual Gas/Electric Oven with Convection Fan', 'Built-In 70L Electric Convection Oven', 'Microwave + Quartz Grill Combo', 'Solo Microwave (Heating Only)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b3762e21-a9eb-42a9-ad8c-1bf0a0f08a6a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '2733cf98-1977-4c9e-9d7c-35ecfc918ea2', 'el_solo_grill_microwaves_ignition', 'Ignition & Safety', 'select'::attr_type, false, true, true, 3, ARRAY['One-Touch Auto Electric Ignition + FFD Flame Failure Safety', 'Standard Auto Ignition Button', 'Manual Match Ignition']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7a2ddac4-20d0-4fa4-a220-e5db0c769273', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '2733cf98-1977-4c9e-9d7c-35ecfc918ea2', 'el_solo_grill_microwaves_finish', 'Hob / Body Material', 'select'::attr_type, true, true, true, 4, ARRAY['Stainless Steel Heavy Gauge', 'Black Toughened Ceramic Glass', 'Black Matte Powder Coated', 'White Enamel Top']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b4cdec50-d985-42ae-ab8b-ef02dd424c43', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '2733cf98-1977-4c9e-9d7c-35ecfc918ea2', 'el_solo_grill_microwaves_grate', 'Pan Support Grates', 'select'::attr_type, false, true, true, 5, ARRAY['Cast Iron Heavy-Duty Trivets', 'Enamelled Steel Wire Grates']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5de6f1a5-4f18-438f-a6d4-cf27465ec46e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '180ce9e2-5499-429d-a39e-00ed40bfad2b', '2733cf98-1977-4c9e-9d7c-35ecfc918ea2', 'el_solo_grill_microwaves_power_watts', 'Electrical Power / Microwave Output', 'select'::attr_type, false, true, true, 6, ARRAY['700W - 800W Microwave', '900W - 1,100W Microwave & Grill', '2,500W - 3,500W Heavy Oven', 'Gas Operated (Low Electric Load)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('118d17bb-bdde-4a9b-a24f-1f31e15e5960', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3c04c7ba-5343-4bbb-8079-761550e61f41', 'el_split_air_conditioners_capacity_hp', 'Cooling Capacity (Horsepower / BTU)', 'select'::attr_type, true, true, true, 1, ARRAY['1.0 HP (9,000 BTU) - Small Bedroom', '1.5 HP (12,000 BTU) - Master Bedroom', '2.0 HP (18,000 BTU) - Living Room', '2.5 HP (24,000 BTU) - Large Living Area', '3.0 HP (28,000+ BTU) - Commercial Hall']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1e7a07c1-ab1d-4e2c-ab60-ba14020c3bf3', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3c04c7ba-5343-4bbb-8079-761550e61f41', 'el_split_air_conditioners_inverter_tech', 'Inverter Technology', 'select'::attr_type, true, true, true, 2, ARRAY['Dual Inverter / T3 Tropical Inverter (60% Energy Save)', 'GenCool (Operates on Small 1kVA+ Generator)', 'Non-Inverter Standard High-Speed Cooling']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7aa252c4-f043-49cd-a27c-996d4abaead6', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3c04c7ba-5343-4bbb-8079-761550e61f41', 'el_split_air_conditioners_form_factor', 'AC Unit Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['Wall-Mounted Split Unit', 'Floor-Standing / Tower Air Conditioner', 'Ceiling Cassette Air Conditioner', 'Portable Rolling Mobile AC', 'Window Air Conditioner']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('81a04b1e-fb15-4bdb-a66a-6112e1b43b90', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3c04c7ba-5343-4bbb-8079-761550e61f41', 'el_split_air_conditioners_condenser', 'Condenser Pipe & Fin Material', 'select'::attr_type, true, true, true, 4, ARRAY['100% Pure Copper Gold Fin (Anti-Corrosion)', 'Copper Blue Fin (Coastal Weather Resistance)', 'Aluminum Fin Coil']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c5bbc3f2-d108-4a05-abe4-02d1b1693f9f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3c04c7ba-5343-4bbb-8079-761550e61f41', 'el_split_air_conditioners_gas_type', 'Refrigerant Eco Gas', 'select'::attr_type, false, true, true, 5, ARRAY['R32 High-Efficiency Eco Friendly Gas', 'R410A Eco Refrigerant Gas']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('39ca1415-314b-40b8-afeb-b66e5dfda754', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3c04c7ba-5343-4bbb-8079-761550e61f41', 'el_split_air_conditioners_smart_features', 'Smart & Air Purification Features', 'select'::attr_type, false, true, true, 6, ARRAY['Wi-Fi App Control + Smart Diagnosis', 'Ionizer Air Purifier & Anti-Bacterial Filter', 'Fast Turbo Jet Cool Only', 'Digital Hidden LED Temperature Display']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3ff9fabb-8b1c-4f9e-a910-cfc7f9fdef69', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '5b2d0360-c13b-45cc-a484-6f57f4a776be', 'el_stand_hand_mixers_power_w', 'Motor Power Rating (Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['300W - 500W Standard Motor', '600W - 1,000W Heavy Duty Motor', '1,500W - 2,200W Commercial High Speed Motor', '50W - 75W Fan Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6859cb57-33a1-4207-afb8-3eede8e92f33', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '5b2d0360-c13b-45cc-a484-6f57f4a776be', 'el_stand_hand_mixers_capacity_l', 'Jar / Tank Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['1.5 Litres Standard Jug', '2.0 Litres Commercial Unbreakable Jar', '3.0L Food Processor Bowl', 'Cold 3.5L / Hot 1.5L Dispenser Tanks', '18-Inch / 20-Inch Fan Blade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fbbcf07b-e648-4c65-a310-e77996c9e967', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '5b2d0360-c13b-45cc-a484-6f57f4a776be', 'el_stand_hand_mixers_jar_mat', 'Container / Blade Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tritan Unbreakable BPA-Free Plastic', 'Thermal Shock Glass Jug', 'Stainless Steel Dual Blades & Cups', 'ABS Plastic Housing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e1614f9b-8a4c-4e27-a900-b4d3a638b981', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '5b2d0360-c13b-45cc-a484-6f57f4a776be', 'el_stand_hand_mixers_speed_setting', 'Speed Control / Modes', 'select'::attr_type, false, true, true, 4, ARRAY['Stepless Variable Speed Dial + Pulse', '3-Speed Mechanical Push Buttons', 'Pre-Programmed Smart Touch Functions (Ice Crush / Smoothie)', 'Hot & Cold Faucets + Refrigerator Base']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('86b8c172-2518-4564-a514-e06c674e217a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '5b2d0360-c13b-45cc-a484-6f57f4a776be', 'el_stand_hand_mixers_accessories', 'Included Attachments', 'select'::attr_type, false, true, true, 5, ARRAY['Includes Dry Spice Grinder Mill', 'Multi-Blade Food Processor Kit', 'Grinding Cup + Meat Mincer Attachment', 'Remote Control Unit Included']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e54ff442-8821-427f-a20a-9d9ac3d4ca5f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', '9ec8978e-1374-4405-a9a0-e681b65b45ec', '5b2d0360-c13b-45cc-a484-6f57f4a776be', 'el_stand_hand_mixers_color', 'Colour / Style', 'select'::attr_type, false, true, true, 6, ARRAY['Silver Stainless / Black', 'Glossy Pure White', 'Red Accent Finish', 'Charcoal Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a74dcfd0-7e01-48e7-ad5f-0599cfd05008', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '614537e5-b0a3-41df-97d1-940654853e93', 'el_top_load_washing_machines_capacity_kg', 'Washing Capacity (KG)', 'select'::attr_type, true, true, true, 1, ARRAY['6.0 KG - 7.0 KG (Compact Family)', '8.0 KG - 9.0 KG (Standard Household)', '10.0 KG - 12.0 KG (Large Duvets / Blankets)', '15.0 KG+ Heavy Commercial / Multi-Load']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a1d35b05-cc79-4b5f-aaf7-5d1e3c015fee', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '614537e5-b0a3-41df-97d1-940654853e93', 'el_top_load_washing_machines_load_type', 'Machine Type / Loading', 'select'::attr_type, true, true, true, 2, ARRAY['Front-Load Automatic (Water & Energy Efficient)', 'Top-Load Fully Automatic', 'Twin-Tub Semi-Automatic (Washer + Spinner)', 'Washer-Dryer 2-in-1 Combo', 'Vented / Condenser Tumble Dryer']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1328619e-8ae5-4706-af9d-c7ec203ebb12', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '614537e5-b0a3-41df-97d1-940654853e93', 'el_top_load_washing_machines_motor', 'Motor Drive Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Direct Drive Inverter Motor (Silent & Durable)', 'Belt Drive Inverter', 'Standard Universal Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a06e8454-d707-44ad-a961-5016a397ea65', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '614537e5-b0a3-41df-97d1-940654853e93', 'el_top_load_washing_machines_spin_speed', 'Max Spin Speed (RPM)', 'select'::attr_type, false, true, true, 4, ARRAY['1,400 RPM (Ultra Dry)', '1,200 RPM Fast Spin', '1,000 RPM Standard', '800 RPM Gentle']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fbef1ce8-54da-4391-a738-cea4800b2d8b', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '614537e5-b0a3-41df-97d1-940654853e93', 'el_top_load_washing_machines_steam', 'Steam Wash & Allergy Care', 'boolean'::attr_type, false, true, true, 5, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a1245e54-70cb-480e-ac40-099ac2fb5756', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '614537e5-b0a3-41df-97d1-940654853e93', 'el_top_load_washing_machines_color', 'Body Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Titanium Grey / Dark Metallic', 'Classic Pure White', 'Matte Black', 'Silver']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('57daf4b3-b680-466f-a9c2-87098f8916b7', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '04c2ee75-1ec7-4c87-9faf-6eecb26855d6', 'el_tumble_dryers_capacity_kg', 'Washing Capacity (KG)', 'select'::attr_type, true, true, true, 1, ARRAY['6.0 KG - 7.0 KG (Compact Family)', '8.0 KG - 9.0 KG (Standard Household)', '10.0 KG - 12.0 KG (Large Duvets / Blankets)', '15.0 KG+ Heavy Commercial / Multi-Load']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5842f316-d213-4219-a9f1-9759173a31ab', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '04c2ee75-1ec7-4c87-9faf-6eecb26855d6', 'el_tumble_dryers_load_type', 'Machine Type / Loading', 'select'::attr_type, true, true, true, 2, ARRAY['Front-Load Automatic (Water & Energy Efficient)', 'Top-Load Fully Automatic', 'Twin-Tub Semi-Automatic (Washer + Spinner)', 'Washer-Dryer 2-in-1 Combo', 'Vented / Condenser Tumble Dryer']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5cad7444-4469-4aae-a772-84a82e9920ef', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '04c2ee75-1ec7-4c87-9faf-6eecb26855d6', 'el_tumble_dryers_motor', 'Motor Drive Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Direct Drive Inverter Motor (Silent & Durable)', 'Belt Drive Inverter', 'Standard Universal Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5e66e6a9-a084-49fa-a53d-8c51b7690a96', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '04c2ee75-1ec7-4c87-9faf-6eecb26855d6', 'el_tumble_dryers_spin_speed', 'Max Spin Speed (RPM)', 'select'::attr_type, false, true, true, 4, ARRAY['1,400 RPM (Ultra Dry)', '1,200 RPM Fast Spin', '1,000 RPM Standard', '800 RPM Gentle']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0a08dd11-70cc-4d10-a9ff-ea383448fc10', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '04c2ee75-1ec7-4c87-9faf-6eecb26855d6', 'el_tumble_dryers_steam', 'Steam Wash & Allergy Care', 'boolean'::attr_type, false, true, true, 5, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6f5d60e5-8130-4772-a0e6-b28e55bac613', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '04c2ee75-1ec7-4c87-9faf-6eecb26855d6', 'el_tumble_dryers_color', 'Body Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Titanium Grey / Dark Metallic', 'Classic Pure White', 'Matte Black', 'Silver']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('891e89d5-ae2c-42d3-a240-89fdbfc31692', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '891a71f0-4a8a-4fd3-9be5-99af9f5471ba', 'el_washer_dryer_combos_capacity_kg', 'Washing Capacity (KG)', 'select'::attr_type, true, true, true, 1, ARRAY['6.0 KG - 7.0 KG (Compact Family)', '8.0 KG - 9.0 KG (Standard Household)', '10.0 KG - 12.0 KG (Large Duvets / Blankets)', '15.0 KG+ Heavy Commercial / Multi-Load']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e8480791-d9d8-47e0-afdc-0645e8748737', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '891a71f0-4a8a-4fd3-9be5-99af9f5471ba', 'el_washer_dryer_combos_load_type', 'Machine Type / Loading', 'select'::attr_type, true, true, true, 2, ARRAY['Front-Load Automatic (Water & Energy Efficient)', 'Top-Load Fully Automatic', 'Twin-Tub Semi-Automatic (Washer + Spinner)', 'Washer-Dryer 2-in-1 Combo', 'Vented / Condenser Tumble Dryer']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0ea94ef9-b708-4374-a716-edc580645675', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '891a71f0-4a8a-4fd3-9be5-99af9f5471ba', 'el_washer_dryer_combos_motor', 'Motor Drive Technology', 'select'::attr_type, true, true, true, 3, ARRAY['Direct Drive Inverter Motor (Silent & Durable)', 'Belt Drive Inverter', 'Standard Universal Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6803cd48-39dd-4016-a128-3866c9b1688f', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '891a71f0-4a8a-4fd3-9be5-99af9f5471ba', 'el_washer_dryer_combos_spin_speed', 'Max Spin Speed (RPM)', 'select'::attr_type, false, true, true, 4, ARRAY['1,400 RPM (Ultra Dry)', '1,200 RPM Fast Spin', '1,000 RPM Standard', '800 RPM Gentle']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d36f439c-fcdc-4ef1-af7c-98784ced1681', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '891a71f0-4a8a-4fd3-9be5-99af9f5471ba', 'el_washer_dryer_combos_steam', 'Steam Wash & Allergy Care', 'boolean'::attr_type, false, true, true, 5, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('42fc9b21-0aba-4d0b-aa1b-cf6071f05e13', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'beda547e-d959-45bd-9ddf-670002a3de85', '891a71f0-4a8a-4fd3-9be5-99af9f5471ba', 'el_washer_dryer_combos_color', 'Body Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Titanium Grey / Dark Metallic', 'Classic Pure White', 'Matte Black', 'Silver']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('244699ce-a6f2-4159-a195-3eaa8a99d5ea', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '859e8b3a-a543-4ad5-8c39-7d1c08714247', 'el_water_dispensers_power_w', 'Motor Power Rating (Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['300W - 500W Standard Motor', '600W - 1,000W Heavy Duty Motor', '1,500W - 2,200W Commercial High Speed Motor', '50W - 75W Fan Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1dda0d1c-f576-4baa-a273-3f6a635db213', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '859e8b3a-a543-4ad5-8c39-7d1c08714247', 'el_water_dispensers_capacity_l', 'Jar / Tank Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['1.5 Litres Standard Jug', '2.0 Litres Commercial Unbreakable Jar', '3.0L Food Processor Bowl', 'Cold 3.5L / Hot 1.5L Dispenser Tanks', '18-Inch / 20-Inch Fan Blade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a7b96355-f109-4d7d-a58c-6b4f49f95cca', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '859e8b3a-a543-4ad5-8c39-7d1c08714247', 'el_water_dispensers_jar_mat', 'Container / Blade Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tritan Unbreakable BPA-Free Plastic', 'Thermal Shock Glass Jug', 'Stainless Steel Dual Blades & Cups', 'ABS Plastic Housing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('55c61cc0-6b96-428b-af5a-83d1e506c0bd', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '859e8b3a-a543-4ad5-8c39-7d1c08714247', 'el_water_dispensers_speed_setting', 'Speed Control / Modes', 'select'::attr_type, false, true, true, 4, ARRAY['Stepless Variable Speed Dial + Pulse', '3-Speed Mechanical Push Buttons', 'Pre-Programmed Smart Touch Functions (Ice Crush / Smoothie)', 'Hot & Cold Faucets + Refrigerator Base']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('241070e4-04d4-42c3-a58f-e1a5e311a5ee', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '859e8b3a-a543-4ad5-8c39-7d1c08714247', 'el_water_dispensers_accessories', 'Included Attachments', 'select'::attr_type, false, true, true, 5, ARRAY['Includes Dry Spice Grinder Mill', 'Multi-Blade Food Processor Kit', 'Grinding Cup + Meat Mincer Attachment', 'Remote Control Unit Included']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6e541737-01ce-46ee-a832-aa756bb51e56', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '859e8b3a-a543-4ad5-8c39-7d1c08714247', 'el_water_dispensers_color', 'Colour / Style', 'select'::attr_type, false, true, true, 6, ARRAY['Silver Stainless / Black', 'Glossy Pure White', 'Red Accent Finish', 'Charcoal Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('32d13d9b-4a34-4704-a4d7-827152f57dce', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '4fe85a21-df1e-4046-933c-c6e75dbba0d3', 'el_water_purifiers_filtration_power_w', 'Motor Power Rating (Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['300W - 500W Standard Motor', '600W - 1,000W Heavy Duty Motor', '1,500W - 2,200W Commercial High Speed Motor', '50W - 75W Fan Motor']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a527c106-b27c-4626-a8f7-64db5dfa37fa', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '4fe85a21-df1e-4046-933c-c6e75dbba0d3', 'el_water_purifiers_filtration_capacity_l', 'Jar / Tank Capacity', 'select'::attr_type, true, true, true, 2, ARRAY['1.5 Litres Standard Jug', '2.0 Litres Commercial Unbreakable Jar', '3.0L Food Processor Bowl', 'Cold 3.5L / Hot 1.5L Dispenser Tanks', '18-Inch / 20-Inch Fan Blade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('58941351-c356-436d-af2d-5c3d8136f46a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '4fe85a21-df1e-4046-933c-c6e75dbba0d3', 'el_water_purifiers_filtration_jar_mat', 'Container / Blade Material', 'select'::attr_type, true, true, true, 3, ARRAY['Tritan Unbreakable BPA-Free Plastic', 'Thermal Shock Glass Jug', 'Stainless Steel Dual Blades & Cups', 'ABS Plastic Housing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4d3aa1ca-2518-4589-a6c6-1cd19ba7c10d', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '4fe85a21-df1e-4046-933c-c6e75dbba0d3', 'el_water_purifiers_filtration_speed_setting', 'Speed Control / Modes', 'select'::attr_type, false, true, true, 4, ARRAY['Stepless Variable Speed Dial + Pulse', '3-Speed Mechanical Push Buttons', 'Pre-Programmed Smart Touch Functions (Ice Crush / Smoothie)', 'Hot & Cold Faucets + Refrigerator Base']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('353d082c-48b2-412a-aa5b-a39403accc9a', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '4fe85a21-df1e-4046-933c-c6e75dbba0d3', 'el_water_purifiers_filtration_accessories', 'Included Attachments', 'select'::attr_type, false, true, true, 5, ARRAY['Includes Dry Spice Grinder Mill', 'Multi-Blade Food Processor Kit', 'Grinding Cup + Meat Mincer Attachment', 'Remote Control Unit Included']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e715c377-37c9-4bf5-a67b-3778180b3826', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'ed77b886-13c5-494a-9778-c0bd5711c2f7', '4fe85a21-df1e-4046-933c-c6e75dbba0d3', 'el_water_purifiers_filtration_color', 'Colour / Style', 'select'::attr_type, false, true, true, 6, ARRAY['Silver Stainless / Black', 'Glossy Pure White', 'Red Accent Finish', 'Charcoal Gunmetal']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('107b909d-0dcc-4b12-aa9a-c152d3de0355', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3ba601cc-bc87-4960-8a0e-0f2b0e8477fe', 'el_window_portable_air_conditioners_capacity_hp', 'Cooling Capacity (Horsepower / BTU)', 'select'::attr_type, true, true, true, 1, ARRAY['1.0 HP (9,000 BTU) - Small Bedroom', '1.5 HP (12,000 BTU) - Master Bedroom', '2.0 HP (18,000 BTU) - Living Room', '2.5 HP (24,000 BTU) - Large Living Area', '3.0 HP (28,000+ BTU) - Commercial Hall']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ca0e2f96-8815-40a2-a010-9a8068d08401', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3ba601cc-bc87-4960-8a0e-0f2b0e8477fe', 'el_window_portable_air_conditioners_inverter_tech', 'Inverter Technology', 'select'::attr_type, true, true, true, 2, ARRAY['Dual Inverter / T3 Tropical Inverter (60% Energy Save)', 'GenCool (Operates on Small 1kVA+ Generator)', 'Non-Inverter Standard High-Speed Cooling']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7ccff875-4ec0-47fc-ab5d-1636d6218b5e', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3ba601cc-bc87-4960-8a0e-0f2b0e8477fe', 'el_window_portable_air_conditioners_form_factor', 'AC Unit Form Factor', 'select'::attr_type, true, true, true, 3, ARRAY['Wall-Mounted Split Unit', 'Floor-Standing / Tower Air Conditioner', 'Ceiling Cassette Air Conditioner', 'Portable Rolling Mobile AC', 'Window Air Conditioner']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c4ea4e46-e979-4c7c-a7b1-5d1f8a4f5868', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3ba601cc-bc87-4960-8a0e-0f2b0e8477fe', 'el_window_portable_air_conditioners_condenser', 'Condenser Pipe & Fin Material', 'select'::attr_type, true, true, true, 4, ARRAY['100% Pure Copper Gold Fin (Anti-Corrosion)', 'Copper Blue Fin (Coastal Weather Resistance)', 'Aluminum Fin Coil']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8e8cb4b1-83b9-4ca7-a70f-bc5971b1eee1', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3ba601cc-bc87-4960-8a0e-0f2b0e8477fe', 'el_window_portable_air_conditioners_gas_type', 'Refrigerant Eco Gas', 'select'::attr_type, false, true, true, 5, ARRAY['R32 High-Efficiency Eco Friendly Gas', 'R410A Eco Refrigerant Gas']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dfd12b98-5f2b-423f-abf1-af607642686d', 'e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'fe699780-3a24-42eb-b7d4-611135ed72ce', '3ba601cc-bc87-4960-8a0e-0f2b0e8477fe', 'el_window_portable_air_conditioners_smart_features', 'Smart & Air Purification Features', 'select'::attr_type, false, true, true, 6, ARRAY['Wi-Fi App Control + Smart Diagnosis', 'Ionizer Air Purifier & Anti-Bacterial Filter', 'Fast Turbo Jet Cool Only', 'Digital Hidden LED Temperature Display']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ca3fa933-6fc6-418a-aad1-c5d671d88fdf', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', '166a5b2d-7d13-433f-91f6-b55a58c1d5a0', 'el_20000_30000mah_power_banks_capacity_mah', 'Battery Capacity (mAh)', 'select'::attr_type, true, true, true, 1, ARRAY['10,000 mAh (Slim Pocket Size)', '20,000 mAh (Multi-Charge Standard)', '30,000 mAh (Heavy Traveler)', '40,000 mAh - 60,000 mAh (Station Power Bank with Torch)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e85bf316-da35-4d3b-a09c-8091c3a5aff4', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', '166a5b2d-7d13-433f-91f6-b55a58c1d5a0', 'el_20000_30000mah_power_banks_output_watts', 'Max Output Fast Charging (Watts)', 'select'::attr_type, true, true, true, 2, ARRAY['22.5W Huawei SuperCharge / QC 3.0', '30W - 45W USB-C Power Delivery', '65W USB-C PD (Charges Laptops & MacBooks)', '100W - 140W Ultra Fast Laptop PD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('37cea9fa-ffbd-4d18-ae99-eefc14a380f8', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', '166a5b2d-7d13-433f-91f6-b55a58c1d5a0', 'el_20000_30000mah_power_banks_ports', 'Port Output Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['2x USB-C PD + 2x USB-A QC 3.0', '1x USB-C Bidirectional + 2x USB-A', 'Built-in Charging Cables (Lightning + Type-C + Micro-USB)', '3x USB-A + 1x Type-C']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a698f089-86dc-4418-aa2c-be6a766ab050', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', '166a5b2d-7d13-433f-91f6-b55a58c1d5a0', 'el_20000_30000mah_power_banks_wireless', 'Wireless & MagSafe Compatibility', 'select'::attr_type, false, true, true, 4, ARRAY['MagSafe Magnetic Snapping Wireless (15W)', 'Standard Qi Wireless Charging (10W)', 'Cable Output Only (Non-Wireless)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bdaa5730-0f22-435e-a1d6-0cbd3d46e3fa', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', '166a5b2d-7d13-433f-91f6-b55a58c1d5a0', 'el_20000_30000mah_power_banks_display', 'Battery Percentage Display', 'select'::attr_type, false, true, true, 5, ARRAY['Smart Digital LED Screen (0-100% Exact Readout)', '4-Stage LED Light Indicators', 'Real-Time Power & Wattage OLED Meter']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('539f2464-c6f1-4f12-abf3-bb29d6971cef', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', '166a5b2d-7d13-433f-91f6-b55a58c1d5a0', 'el_20000_30000mah_power_banks_battery_cell', 'Battery Cell Technology', 'select'::attr_type, false, true, true, 6, ARRAY['High-Density Lithium-Polymer (Safe & Slim)', 'Tesla 21700 Cylindrical Cells', 'Lithium Iron Phosphate (LiFePO4 Long Life)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('612027b0-4502-4a6b-a403-3fac2a1981b2', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', '13db1f60-eefe-4910-b875-45045eea808e', 'el_adapters_docks_usb_hubs_wattage', 'Total Output Wattage (W)', 'select'::attr_type, true, true, true, 1, ARRAY['20W - 25W Fast Charge (Phone Only)', '35W - 45W Dual USB-C Port', '65W - 100W GaN Multi-Port Fast Charger', '140W+ Ultra High-Power GaN Charger', 'N/A (Cable / Hub)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c0bb3413-19df-43e8-a405-3fdaa72be423', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', '13db1f60-eefe-4910-b875-45045eea808e', 'el_adapters_docks_usb_hubs_interface', 'Connector Interface / Cable Length', 'select'::attr_type, true, true, true, 2, ARRAY['USB-C to USB-C (1 Metre / 3 Feet)', 'USB-C to USB-C (2 Metres / 6 Feet)', 'USB-C to Lightning (Apple iPhone)', 'Multi-Port USB-C Hub (HDMI 4K + USB 3.0 + SD)', 'Magnetic MagSafe Charger Puck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1bae4046-78eb-4d12-a5a6-13ea9817a5fa', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', '13db1f60-eefe-4910-b875-45045eea808e', 'el_adapters_docks_usb_hubs_tech', 'Charging Protocol / Chipset', 'select'::attr_type, false, true, true, 3, ARRAY['GaN III Technology (Gallium Nitride Cool Operation)', 'Power Delivery 3.0 (PD) & PPS Support', 'Qualcomm Quick Charge 4.0+', 'Apple MFi Certified Chip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1d83fe86-56d6-453a-ab66-63cb6d690613', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', '13db1f60-eefe-4910-b875-45045eea808e', 'el_adapters_docks_usb_hubs_cable_material', 'Cable Exterior & Braiding', 'select'::attr_type, false, true, true, 4, ARRAY['High-Density Nylon Braided (Anti-Fraying)', 'Liquid Silicone Soft-Touch Tangle-Free', 'Reinforced TPE Flexible Rubber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('41370fb0-f235-4e54-ada1-58ed71ba4a2a', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', '13db1f60-eefe-4910-b875-45045eea808e', 'el_adapters_docks_usb_hubs_ports_count', 'Number of Charging Ports', 'select'::attr_type, false, true, true, 5, ARRAY['Single Port (1x USB-C)', 'Dual Ports (2x USB-C)', '3-Ports (2x USB-C + 1x USB-A)', '4-Ports (3x USB-C + 1x USB-A Multi-Charger)', 'N/A (Cable)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('851de787-1376-49d3-a95b-acc0ccadd761', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', '13db1f60-eefe-4910-b875-45045eea808e', 'el_adapters_docks_usb_hubs_color', 'Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Clean White', 'Matte Black', 'Space Grey Braided', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('79b7d80f-b5d0-4311-a0b2-59b406c9f0a8', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', 'd55307e0-6a64-4135-85fa-ac7198e5fb3f', 'el_40000mah_plus_power_banks_capacity_mah', 'Battery Capacity (mAh)', 'select'::attr_type, true, true, true, 1, ARRAY['10,000 mAh (Slim Pocket Size)', '20,000 mAh (Multi-Charge Standard)', '30,000 mAh (Heavy Traveler)', '40,000 mAh - 60,000 mAh (Station Power Bank with Torch)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d18f54ef-46c9-4f09-a953-0dcad13d9edc', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', 'd55307e0-6a64-4135-85fa-ac7198e5fb3f', 'el_40000mah_plus_power_banks_output_watts', 'Max Output Fast Charging (Watts)', 'select'::attr_type, true, true, true, 2, ARRAY['22.5W Huawei SuperCharge / QC 3.0', '30W - 45W USB-C Power Delivery', '65W USB-C PD (Charges Laptops & MacBooks)', '100W - 140W Ultra Fast Laptop PD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('24a24f1d-c3e5-46e0-af0d-d8d1b8e8dad3', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', 'd55307e0-6a64-4135-85fa-ac7198e5fb3f', 'el_40000mah_plus_power_banks_ports', 'Port Output Configuration', 'select'::attr_type, true, true, true, 3, ARRAY['2x USB-C PD + 2x USB-A QC 3.0', '1x USB-C Bidirectional + 2x USB-A', 'Built-in Charging Cables (Lightning + Type-C + Micro-USB)', '3x USB-A + 1x Type-C']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b8cce4cb-f0cc-41a1-a309-386b9d26294f', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', 'd55307e0-6a64-4135-85fa-ac7198e5fb3f', 'el_40000mah_plus_power_banks_wireless', 'Wireless & MagSafe Compatibility', 'select'::attr_type, false, true, true, 4, ARRAY['MagSafe Magnetic Snapping Wireless (15W)', 'Standard Qi Wireless Charging (10W)', 'Cable Output Only (Non-Wireless)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('db87743a-54bc-4190-a71f-00b0c5b070bc', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', 'd55307e0-6a64-4135-85fa-ac7198e5fb3f', 'el_40000mah_plus_power_banks_display', 'Battery Percentage Display', 'select'::attr_type, false, true, true, 5, ARRAY['Smart Digital LED Screen (0-100% Exact Readout)', '4-Stage LED Light Indicators', 'Real-Time Power & Wattage OLED Meter']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6492a22d-b7f4-40d8-a365-8a3543c0b272', '6688eccd-3237-43c6-8ef4-21bcf5045058', '12c8189b-1948-4605-90af-b33263aa71ea', 'd55307e0-6a64-4135-85fa-ac7198e5fb3f', 'el_40000mah_plus_power_banks_battery_cell', 'Battery Cell Technology', 'select'::attr_type, false, true, true, 6, ARRAY['High-Density Lithium-Polymer (Safe & Slim)', 'Tesla 21700 Cylindrical Cells', 'Lithium Iron Phosphate (LiFePO4 Long Life)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f8b1d1c1-eb40-4e33-a317-444e8a97e6c4', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', 'f4897fb2-2e71-4eb0-9ba0-7e23e2434f7b', 'el_magsafe_compatible_chargers_wattage', 'Total Output Wattage (W)', 'select'::attr_type, true, true, true, 1, ARRAY['20W - 25W Fast Charge (Phone Only)', '35W - 45W Dual USB-C Port', '65W - 100W GaN Multi-Port Fast Charger', '140W+ Ultra High-Power GaN Charger', 'N/A (Cable / Hub)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('34ba7f8d-af9e-4fc7-a6f0-b9f45af533bb', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', 'f4897fb2-2e71-4eb0-9ba0-7e23e2434f7b', 'el_magsafe_compatible_chargers_interface', 'Connector Interface / Cable Length', 'select'::attr_type, true, true, true, 2, ARRAY['USB-C to USB-C (1 Metre / 3 Feet)', 'USB-C to USB-C (2 Metres / 6 Feet)', 'USB-C to Lightning (Apple iPhone)', 'Multi-Port USB-C Hub (HDMI 4K + USB 3.0 + SD)', 'Magnetic MagSafe Charger Puck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0d20cad9-b9d3-44c9-a8ca-c7ec4a362a4a', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', 'f4897fb2-2e71-4eb0-9ba0-7e23e2434f7b', 'el_magsafe_compatible_chargers_tech', 'Charging Protocol / Chipset', 'select'::attr_type, false, true, true, 3, ARRAY['GaN III Technology (Gallium Nitride Cool Operation)', 'Power Delivery 3.0 (PD) & PPS Support', 'Qualcomm Quick Charge 4.0+', 'Apple MFi Certified Chip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e4c3e23b-dc24-4f7a-a252-31bfc262c493', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', 'f4897fb2-2e71-4eb0-9ba0-7e23e2434f7b', 'el_magsafe_compatible_chargers_cable_material', 'Cable Exterior & Braiding', 'select'::attr_type, false, true, true, 4, ARRAY['High-Density Nylon Braided (Anti-Fraying)', 'Liquid Silicone Soft-Touch Tangle-Free', 'Reinforced TPE Flexible Rubber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f26b2cb2-ed38-4c1c-a02d-9b963cf9ac1c', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', 'f4897fb2-2e71-4eb0-9ba0-7e23e2434f7b', 'el_magsafe_compatible_chargers_ports_count', 'Number of Charging Ports', 'select'::attr_type, false, true, true, 5, ARRAY['Single Port (1x USB-C)', 'Dual Ports (2x USB-C)', '3-Ports (2x USB-C + 1x USB-A)', '4-Ports (3x USB-C + 1x USB-A Multi-Charger)', 'N/A (Cable)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1df0ff90-aac2-45c5-ac02-f9574573e2f7', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', 'f4897fb2-2e71-4eb0-9ba0-7e23e2434f7b', 'el_magsafe_compatible_chargers_color', 'Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Clean White', 'Matte Black', 'Space Grey Braided', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1fd45fcc-4c5c-4cc0-aea6-e81f36eb7f95', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', 'f867f48d-ea41-4a19-99c4-947eec9c5903', 'el_multi_port_gan_chargers_wattage', 'Total Output Wattage (W)', 'select'::attr_type, true, true, true, 1, ARRAY['20W - 25W Fast Charge (Phone Only)', '35W - 45W Dual USB-C Port', '65W - 100W GaN Multi-Port Fast Charger', '140W+ Ultra High-Power GaN Charger', 'N/A (Cable / Hub)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5fb79653-f11f-436a-a7ad-766bd0a31583', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', 'f867f48d-ea41-4a19-99c4-947eec9c5903', 'el_multi_port_gan_chargers_interface', 'Connector Interface / Cable Length', 'select'::attr_type, true, true, true, 2, ARRAY['USB-C to USB-C (1 Metre / 3 Feet)', 'USB-C to USB-C (2 Metres / 6 Feet)', 'USB-C to Lightning (Apple iPhone)', 'Multi-Port USB-C Hub (HDMI 4K + USB 3.0 + SD)', 'Magnetic MagSafe Charger Puck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9a525f8e-6207-4ee1-a0a8-ac6878b7f648', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', 'f867f48d-ea41-4a19-99c4-947eec9c5903', 'el_multi_port_gan_chargers_tech', 'Charging Protocol / Chipset', 'select'::attr_type, false, true, true, 3, ARRAY['GaN III Technology (Gallium Nitride Cool Operation)', 'Power Delivery 3.0 (PD) & PPS Support', 'Qualcomm Quick Charge 4.0+', 'Apple MFi Certified Chip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('61266c49-d10b-430b-a79f-22e4d22ed893', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', 'f867f48d-ea41-4a19-99c4-947eec9c5903', 'el_multi_port_gan_chargers_cable_material', 'Cable Exterior & Braiding', 'select'::attr_type, false, true, true, 4, ARRAY['High-Density Nylon Braided (Anti-Fraying)', 'Liquid Silicone Soft-Touch Tangle-Free', 'Reinforced TPE Flexible Rubber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('285d8c0e-ef73-411e-a20a-5d16caf5e9f0', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', 'f867f48d-ea41-4a19-99c4-947eec9c5903', 'el_multi_port_gan_chargers_ports_count', 'Number of Charging Ports', 'select'::attr_type, false, true, true, 5, ARRAY['Single Port (1x USB-C)', 'Dual Ports (2x USB-C)', '3-Ports (2x USB-C + 1x USB-A)', '4-Ports (3x USB-C + 1x USB-A Multi-Charger)', 'N/A (Cable)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3f7cf5c5-bc7a-47d4-adb7-a497b438ef99', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', 'f867f48d-ea41-4a19-99c4-947eec9c5903', 'el_multi_port_gan_chargers_color', 'Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Clean White', 'Matte Black', 'Space Grey Braided', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('dc03a2f1-a564-4b96-a36f-8620f9c5592c', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', '1da76f64-3df9-4911-850d-559e2d615c2a', 'el_over_ear_on_ear_headphones_type', 'Headphone Form Factor', 'select'::attr_type, true, true, true, 1, ARRAY['True Wireless Stereo (TWS) In-Ear', 'Over-Ear Circumaural (Around Ear)', 'On-Ear Supra-aural', 'Neckband Wireless Earphones']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('364f3f81-a724-4c1b-ab9d-77e960a8518c', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', '1da76f64-3df9-4911-850d-559e2d615c2a', 'el_over_ear_on_ear_headphones_anc', 'Active Noise Cancellation (ANC)', 'select'::attr_type, true, true, true, 2, ARRAY['Hybrid Adaptive ANC with Transparency', 'Standard Active Noise Cancellation', 'Passive Noise Isolation Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ff8286a8-de4e-4874-a23d-09a3cc72c5ff', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', '1da76f64-3df9-4911-850d-559e2d615c2a', 'el_over_ear_on_ear_headphones_battery', 'Battery Playtime (Total Hours)', 'select'::attr_type, true, true, true, 3, ARRAY['Up to 24 Hours Total', '25 - 40 Hours Long Playtime', '50 - 80 Hours Ultra Battery (Over-Ear)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6fde0a5d-5fd7-4558-ae12-39d23550027a', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', '1da76f64-3df9-4911-850d-559e2d615c2a', 'el_over_ear_on_ear_headphones_bluetooth', 'Bluetooth Version & Codecs', 'select'::attr_type, false, true, true, 4, ARRAY['Bluetooth 5.3 / 5.4 (LDAC / aptX HD)', 'Bluetooth 5.3 (AAC / SBC)', 'Bluetooth 5.2 Multi-Point Pairing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d064da23-9c5a-452b-a9da-b3ce1c3a9b9b', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', '1da76f64-3df9-4911-850d-559e2d615c2a', 'el_over_ear_on_ear_headphones_charging', 'Charging Method', 'select'::attr_type, false, true, true, 5, ARRAY['USB-C Fast Charge + Qi Wireless Case', 'USB-C Cable Only', 'Magnetic Docking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c588cb6a-ba92-4eb2-ac72-aa5f4f4e8384', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', '1da76f64-3df9-4911-850d-559e2d615c2a', 'el_over_ear_on_ear_headphones_water', 'Water / Sweat Resistance', 'select'::attr_type, false, true, true, 6, ARRAY['IPX4 Splash & Sweatproof', 'IPX5 / IPX7 Waterproof (Sports)', 'Non-Waterproof Studio']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('398fd5e0-3be1-4252-a596-f77699eb251c', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', '9d2a4d49-b47c-41bf-a0ab-58ca8a727b1a', 'el_protective_phone_cases_phone_compat', 'Compatible Phone Model Series', 'select'::attr_type, true, true, true, 1, ARRAY['iPhone 16 / 16 Pro / 16 Pro Max', 'iPhone 15 / 15 Pro / 15 Pro Max', 'iPhone 14 / 13 / 12 Series', 'Samsung Galaxy S24 / S24 Ultra', 'Samsung Galaxy S23 / S22 Series', 'Universal / Other Models']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d56f2184-d067-44ab-a0fb-ec29bd61b13a', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', '9d2a4d49-b47c-41bf-a0ab-58ca8a727b1a', 'el_protective_phone_cases_material', 'Protective Case Material', 'select'::attr_type, true, true, true, 2, ARRAY['Liquid Silicone with Microfiber Lining', '9H Tempered Glass with Oleophobic Coating', 'Clear Non-Yellowing Acrylic & TPU', 'Heavy-Duty Shockproof Rugged Armor', 'Genuine Leather / Carbon Fiber Pattern']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2497732c-bbf8-4a87-ad5d-02ee5538a922', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', '9d2a4d49-b47c-41bf-a0ab-58ca8a727b1a', 'el_protective_phone_cases_magsafe', 'Built-in MagSafe Magnet Ring', 'boolean'::attr_type, false, true, true, 3, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('669fc8dc-0937-4726-a79b-976ba5d73bab', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', '9d2a4d49-b47c-41bf-a0ab-58ca8a727b1a', 'el_protective_phone_cases_drop_rating', 'Drop Protection Certification', 'select'::attr_type, false, true, true, 4, ARRAY['Military-Grade Drop Tested (10 Feet / 3 Metres)', 'Everyday Scratch & Drop Resistant', 'Edge-to-Edge Full Coverage Protection']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c7257a40-ef3b-43c1-ad64-86ec02d5a96e', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', '9d2a4d49-b47c-41bf-a0ab-58ca8a727b1a', 'el_protective_phone_cases_camera_guard', 'Camera Lens Lip / Protection', 'select'::attr_type, false, true, true, 5, ARRAY['Raised Camera Bezel (1.5mm Lip)', 'Built-in Slide Camera Shield', 'Independent Tempered Glass Lens Protector']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('753bf99f-781a-4f3e-a28d-fa186b34ced6', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', '9d2a4d49-b47c-41bf-a0ab-58ca8a727b1a', 'el_protective_phone_cases_finish_color', 'Finish / Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Crystal Clear Transparent', 'Matte Midnight Black', 'Titanium Natural / Desert Titanium', 'Deep Navy Blue', 'Smoky Translucent']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e6e2b8ac-d216-4b57-a74b-92c294046848', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', '3f49b143-0d64-4ce9-b600-18bd3f97b63d', 'el_qi_wireless_chargers_wattage', 'Total Output Wattage (W)', 'select'::attr_type, true, true, true, 1, ARRAY['20W - 25W Fast Charge (Phone Only)', '35W - 45W Dual USB-C Port', '65W - 100W GaN Multi-Port Fast Charger', '140W+ Ultra High-Power GaN Charger', 'N/A (Cable / Hub)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f70821cc-8495-46a3-a166-b3d95f9ccb31', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', '3f49b143-0d64-4ce9-b600-18bd3f97b63d', 'el_qi_wireless_chargers_interface', 'Connector Interface / Cable Length', 'select'::attr_type, true, true, true, 2, ARRAY['USB-C to USB-C (1 Metre / 3 Feet)', 'USB-C to USB-C (2 Metres / 6 Feet)', 'USB-C to Lightning (Apple iPhone)', 'Multi-Port USB-C Hub (HDMI 4K + USB 3.0 + SD)', 'Magnetic MagSafe Charger Puck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0a89eab5-8cbd-4b78-ac73-46d828b52d59', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', '3f49b143-0d64-4ce9-b600-18bd3f97b63d', 'el_qi_wireless_chargers_tech', 'Charging Protocol / Chipset', 'select'::attr_type, false, true, true, 3, ARRAY['GaN III Technology (Gallium Nitride Cool Operation)', 'Power Delivery 3.0 (PD) & PPS Support', 'Qualcomm Quick Charge 4.0+', 'Apple MFi Certified Chip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4eae103f-4548-48b0-a06f-210ef75f1fb1', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', '3f49b143-0d64-4ce9-b600-18bd3f97b63d', 'el_qi_wireless_chargers_cable_material', 'Cable Exterior & Braiding', 'select'::attr_type, false, true, true, 4, ARRAY['High-Density Nylon Braided (Anti-Fraying)', 'Liquid Silicone Soft-Touch Tangle-Free', 'Reinforced TPE Flexible Rubber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1cce38a9-495e-4656-aee9-65c7632efb9f', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', '3f49b143-0d64-4ce9-b600-18bd3f97b63d', 'el_qi_wireless_chargers_ports_count', 'Number of Charging Ports', 'select'::attr_type, false, true, true, 5, ARRAY['Single Port (1x USB-C)', 'Dual Ports (2x USB-C)', '3-Ports (2x USB-C + 1x USB-A)', '4-Ports (3x USB-C + 1x USB-A Multi-Charger)', 'N/A (Cable)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2cbb791b-983b-4b87-adfc-3c5a7ac07889', '6688eccd-3237-43c6-8ef4-21bcf5045058', '9c8d5c01-658b-4322-b9e9-88a13add89b6', '3f49b143-0d64-4ce9-b600-18bd3f97b63d', 'el_qi_wireless_chargers_color', 'Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Clean White', 'Matte Black', 'Space Grey Braided', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('59ca7b69-7e3d-4971-a5ab-383bee91de68', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', 'cff85f17-1350-4eb0-bc76-226f25e8fb70', 'el_screen_protectors_camera_guards_phone_compat', 'Compatible Phone Model Series', 'select'::attr_type, true, true, true, 1, ARRAY['iPhone 16 / 16 Pro / 16 Pro Max', 'iPhone 15 / 15 Pro / 15 Pro Max', 'iPhone 14 / 13 / 12 Series', 'Samsung Galaxy S24 / S24 Ultra', 'Samsung Galaxy S23 / S22 Series', 'Universal / Other Models']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6227873c-6990-479f-a22c-131dd62505d8', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', 'cff85f17-1350-4eb0-bc76-226f25e8fb70', 'el_screen_protectors_camera_guards_material', 'Protective Case Material', 'select'::attr_type, true, true, true, 2, ARRAY['Liquid Silicone with Microfiber Lining', '9H Tempered Glass with Oleophobic Coating', 'Clear Non-Yellowing Acrylic & TPU', 'Heavy-Duty Shockproof Rugged Armor', 'Genuine Leather / Carbon Fiber Pattern']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('849835e6-bb45-4178-a82a-4d763ec55fde', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', 'cff85f17-1350-4eb0-bc76-226f25e8fb70', 'el_screen_protectors_camera_guards_magsafe', 'Built-in MagSafe Magnet Ring', 'boolean'::attr_type, false, true, true, 3, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c8210e25-824d-4d53-aa83-a54d2c000cc9', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', 'cff85f17-1350-4eb0-bc76-226f25e8fb70', 'el_screen_protectors_camera_guards_drop_rating', 'Drop Protection Certification', 'select'::attr_type, false, true, true, 4, ARRAY['Military-Grade Drop Tested (10 Feet / 3 Metres)', 'Everyday Scratch & Drop Resistant', 'Edge-to-Edge Full Coverage Protection']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('844c6d0b-a537-4d2e-a2e0-deb942ce8264', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', 'cff85f17-1350-4eb0-bc76-226f25e8fb70', 'el_screen_protectors_camera_guards_camera_guard', 'Camera Lens Lip / Protection', 'select'::attr_type, false, true, true, 5, ARRAY['Raised Camera Bezel (1.5mm Lip)', 'Built-in Slide Camera Shield', 'Independent Tempered Glass Lens Protector']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('16358dc2-3462-4282-adeb-4bb9ef2226c9', '6688eccd-3237-43c6-8ef4-21bcf5045058', '484415c6-cd49-4863-ba28-f2539bbb0965', 'cff85f17-1350-4eb0-bc76-226f25e8fb70', 'el_screen_protectors_camera_guards_finish_color', 'Finish / Colour', 'select'::attr_type, true, true, true, 6, ARRAY['Crystal Clear Transparent', 'Matte Midnight Black', 'Titanium Natural / Desert Titanium', 'Deep Navy Blue', 'Smoky Translucent']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ab8e4639-0ad8-4a59-aa4f-16f1fd3058a0', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', 'c84b7085-c6e1-462c-9028-d349a05702ff', 'el_true_wireless_stereo_earbuds_type', 'Headphone Form Factor', 'select'::attr_type, true, true, true, 1, ARRAY['True Wireless Stereo (TWS) In-Ear', 'Over-Ear Circumaural (Around Ear)', 'On-Ear Supra-aural', 'Neckband Wireless Earphones']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fe1d827f-a86d-4919-ae09-dcec558254ec', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', 'c84b7085-c6e1-462c-9028-d349a05702ff', 'el_true_wireless_stereo_earbuds_anc', 'Active Noise Cancellation (ANC)', 'select'::attr_type, true, true, true, 2, ARRAY['Hybrid Adaptive ANC with Transparency', 'Standard Active Noise Cancellation', 'Passive Noise Isolation Only']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d9e645f5-91a0-4519-a6f4-bfa12ea88cd3', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', 'c84b7085-c6e1-462c-9028-d349a05702ff', 'el_true_wireless_stereo_earbuds_battery', 'Battery Playtime (Total Hours)', 'select'::attr_type, true, true, true, 3, ARRAY['Up to 24 Hours Total', '25 - 40 Hours Long Playtime', '50 - 80 Hours Ultra Battery (Over-Ear)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('20f96779-a5b5-4e88-ad58-e14a3b387e2c', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', 'c84b7085-c6e1-462c-9028-d349a05702ff', 'el_true_wireless_stereo_earbuds_bluetooth', 'Bluetooth Version & Codecs', 'select'::attr_type, false, true, true, 4, ARRAY['Bluetooth 5.3 / 5.4 (LDAC / aptX HD)', 'Bluetooth 5.3 (AAC / SBC)', 'Bluetooth 5.2 Multi-Point Pairing']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e6c16f2a-a93b-4973-a0ba-8604a2070692', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', 'c84b7085-c6e1-462c-9028-d349a05702ff', 'el_true_wireless_stereo_earbuds_charging', 'Charging Method', 'select'::attr_type, false, true, true, 5, ARRAY['USB-C Fast Charge + Qi Wireless Case', 'USB-C Cable Only', 'Magnetic Docking']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('53ef9d4e-5bb3-4b67-a47e-8d260a2b7e7d', '6688eccd-3237-43c6-8ef4-21bcf5045058', '145dbbd7-65e6-4d91-9de2-01c61dc4bcdc', 'c84b7085-c6e1-462c-9028-d349a05702ff', 'el_true_wireless_stereo_earbuds_water', 'Water / Sweat Resistance', 'select'::attr_type, false, true, true, 6, ARRAY['IPX4 Splash & Sweatproof', 'IPX5 / IPX7 Waterproof (Sports)', 'Non-Waterproof Studio']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6390b378-24ca-4a46-aa9d-0619ad1cedea', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', 'a5fcd1b5-cc52-4464-a182-8dc5eeee46d6', 'el_usb_c_thunderbolt_cables_wattage', 'Total Output Wattage (W)', 'select'::attr_type, true, true, true, 1, ARRAY['20W - 25W Fast Charge (Phone Only)', '35W - 45W Dual USB-C Port', '65W - 100W GaN Multi-Port Fast Charger', '140W+ Ultra High-Power GaN Charger', 'N/A (Cable / Hub)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5b53923d-ed2d-4059-a348-83b69a89e430', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', 'a5fcd1b5-cc52-4464-a182-8dc5eeee46d6', 'el_usb_c_thunderbolt_cables_interface', 'Connector Interface / Cable Length', 'select'::attr_type, true, true, true, 2, ARRAY['USB-C to USB-C (1 Metre / 3 Feet)', 'USB-C to USB-C (2 Metres / 6 Feet)', 'USB-C to Lightning (Apple iPhone)', 'Multi-Port USB-C Hub (HDMI 4K + USB 3.0 + SD)', 'Magnetic MagSafe Charger Puck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f650cc98-6e44-48f1-afbd-b02ffd554ba0', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', 'a5fcd1b5-cc52-4464-a182-8dc5eeee46d6', 'el_usb_c_thunderbolt_cables_tech', 'Charging Protocol / Chipset', 'select'::attr_type, false, true, true, 3, ARRAY['GaN III Technology (Gallium Nitride Cool Operation)', 'Power Delivery 3.0 (PD) & PPS Support', 'Qualcomm Quick Charge 4.0+', 'Apple MFi Certified Chip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('074281e9-bbd5-4c5d-a7fa-1551071517fd', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', 'a5fcd1b5-cc52-4464-a182-8dc5eeee46d6', 'el_usb_c_thunderbolt_cables_cable_material', 'Cable Exterior & Braiding', 'select'::attr_type, false, true, true, 4, ARRAY['High-Density Nylon Braided (Anti-Fraying)', 'Liquid Silicone Soft-Touch Tangle-Free', 'Reinforced TPE Flexible Rubber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ebd7da10-73d3-4088-ab0d-388abc2b1aa4', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', 'a5fcd1b5-cc52-4464-a182-8dc5eeee46d6', 'el_usb_c_thunderbolt_cables_ports_count', 'Number of Charging Ports', 'select'::attr_type, false, true, true, 5, ARRAY['Single Port (1x USB-C)', 'Dual Ports (2x USB-C)', '3-Ports (2x USB-C + 1x USB-A)', '4-Ports (3x USB-C + 1x USB-A Multi-Charger)', 'N/A (Cable)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('29ea3535-14b0-48b4-ad0c-2cf875d81384', '6688eccd-3237-43c6-8ef4-21bcf5045058', '51871e39-4ee2-4012-8ab0-e96956f4ec81', 'a5fcd1b5-cc52-4464-a182-8dc5eeee46d6', 'el_usb_c_thunderbolt_cables_color', 'Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Clean White', 'Matte Black', 'Space Grey Braided', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3b9dc3ab-2bb5-4696-a21e-195c72364735', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', '384dd93e-3459-4960-b9a8-e866404378b1', 'el_usb_c_power_delivery_chargers_wattage', 'Total Output Wattage (W)', 'select'::attr_type, true, true, true, 1, ARRAY['20W - 25W Fast Charge (Phone Only)', '35W - 45W Dual USB-C Port', '65W - 100W GaN Multi-Port Fast Charger', '140W+ Ultra High-Power GaN Charger', 'N/A (Cable / Hub)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8024ca9d-b7bd-414a-af9a-e25fdfaf3943', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', '384dd93e-3459-4960-b9a8-e866404378b1', 'el_usb_c_power_delivery_chargers_interface', 'Connector Interface / Cable Length', 'select'::attr_type, true, true, true, 2, ARRAY['USB-C to USB-C (1 Metre / 3 Feet)', 'USB-C to USB-C (2 Metres / 6 Feet)', 'USB-C to Lightning (Apple iPhone)', 'Multi-Port USB-C Hub (HDMI 4K + USB 3.0 + SD)', 'Magnetic MagSafe Charger Puck']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('40736164-390d-4887-add6-74a6e5942835', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', '384dd93e-3459-4960-b9a8-e866404378b1', 'el_usb_c_power_delivery_chargers_tech', 'Charging Protocol / Chipset', 'select'::attr_type, false, true, true, 3, ARRAY['GaN III Technology (Gallium Nitride Cool Operation)', 'Power Delivery 3.0 (PD) & PPS Support', 'Qualcomm Quick Charge 4.0+', 'Apple MFi Certified Chip']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5235aa39-3c1d-459b-a104-6f183b39d8c7', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', '384dd93e-3459-4960-b9a8-e866404378b1', 'el_usb_c_power_delivery_chargers_cable_material', 'Cable Exterior & Braiding', 'select'::attr_type, false, true, true, 4, ARRAY['High-Density Nylon Braided (Anti-Fraying)', 'Liquid Silicone Soft-Touch Tangle-Free', 'Reinforced TPE Flexible Rubber']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a6d342c6-449b-4efc-a712-c0396c7764b0', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', '384dd93e-3459-4960-b9a8-e866404378b1', 'el_usb_c_power_delivery_chargers_ports_count', 'Number of Charging Ports', 'select'::attr_type, false, true, true, 5, ARRAY['Single Port (1x USB-C)', 'Dual Ports (2x USB-C)', '3-Ports (2x USB-C + 1x USB-A)', '4-Ports (3x USB-C + 1x USB-A Multi-Charger)', 'N/A (Cable)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('67509fa7-3c8b-44b7-ab53-608e976153ea', '6688eccd-3237-43c6-8ef4-21bcf5045058', '488b4f83-a409-4a38-84bf-f99105da0af6', '384dd93e-3459-4960-b9a8-e866404378b1', 'el_usb_c_power_delivery_chargers_color', 'Colour', 'select'::attr_type, false, true, true, 6, ARRAY['Clean White', 'Matte Black', 'Space Grey Braided', 'Navy Blue']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1a481041-db72-4402-afcd-291b01b2417a', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '3d2ea619-25cb-4268-aa87-9dff17d25e7c', 'el_4k_uhd_led_smart_tvs_screen_size', 'Screen Size Class', 'select'::attr_type, true, true, true, 1, ARRAY['43-inch', '50-inch', '55-inch', '65-inch', '75-inch', '85-inch', '98-inch Large Format']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8de10048-98fc-49ce-a7c1-af77e8efcae8', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '3d2ea619-25cb-4268-aa87-9dff17d25e7c', 'el_4k_uhd_led_smart_tvs_display_tech', 'Panel & Backlight Technology', 'select'::attr_type, true, true, true, 2, ARRAY['OLED (Self-Lit Pixels)', 'QLED Quantum Dot', 'Mini-LED High Peak Brightness', '4K UHD Direct-LED Backlight', 'Nanocell / Crystal UHD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('55761d61-aa24-4c80-aaaf-76439f9a5886', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '3d2ea619-25cb-4268-aa87-9dff17d25e7c', 'el_4k_uhd_led_smart_tvs_resolution', 'Display Resolution', 'select'::attr_type, true, true, true, 3, ARRAY['4K Ultra HD (3840 x 2160)', '8K UHD (7680 x 4320)', 'Full HD 1080p']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('181a70bc-93dd-4e16-aae3-e66398fec902', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '3d2ea619-25cb-4268-aa87-9dff17d25e7c', 'el_4k_uhd_led_smart_tvs_smart_os', 'Smart TV Operating System', 'select'::attr_type, true, true, true, 4, ARRAY['Google TV / Android TV', 'LG webOS Smart Platform', 'Samsung Tizen OS', 'Vidaa OS / Roku TV']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fb3e5b46-b838-40a7-a68a-338f02bac1f0', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '3d2ea619-25cb-4268-aa87-9dff17d25e7c', 'el_4k_uhd_led_smart_tvs_refresh_rate', 'Native Refresh Rate', 'select'::attr_type, false, true, true, 5, ARRAY['120Hz Native (VRR / ALLM Gaming)', '144Hz Native Gaming', '60Hz Smooth Motion']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0696151b-b912-4809-a950-9643559f4f13', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '3d2ea619-25cb-4268-aa87-9dff17d25e7c', 'el_4k_uhd_led_smart_tvs_audio_hdmi', 'Audio & HDMI Specification', 'select'::attr_type, false, true, true, 6, ARRAY['Dolby Atmos + 4x HDMI 2.1 eARC', 'Dolby Audio + 3x HDMI 2.0', 'DTS Virtual:X + Optical Output']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1607c8c0-9e21-4038-a9f5-1c604a7513b0', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', '76ed5878-a379-4be3-99bb-ac3dd7148b8a', 'el_av_receivers_power_watts', 'Total Audio Output (RMS Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 100W RMS', '150W - 300W RMS', '400W - 800W RMS (Heavy Bass)', '1,000W+ High Power Home Cinema']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('70785b73-ed7d-454d-a38b-b7dc9da55422', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', '76ed5878-a379-4be3-99bb-ac3dd7148b8a', 'el_av_receivers_channels', 'Audio Channel Configuration', 'select'::attr_type, true, true, true, 2, ARRAY['2.0 Channel Stereo', '2.1 Channel (with Subwoofer)', '3.1 Channel with Center Dialog', '5.1 Channel Surround System', '7.1.2 Dolby Atmos Immersive 3D']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ee470f46-e5f4-46be-a3ce-b096f022b0b8', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', '76ed5878-a379-4be3-99bb-ac3dd7148b8a', 'el_av_receivers_subwoofer', 'Subwoofer Type', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Active Subwoofer', 'Built-in Dual Subwoofers', 'Wired External Subwoofer', 'No Subwoofer (Bookshelf Stereo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d74bf59e-09dc-4daf-ad73-b67f598ff00b', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', '76ed5878-a379-4be3-99bb-ac3dd7148b8a', 'el_av_receivers_connectivity', 'Connectivity & Inputs', 'select'::attr_type, true, true, true, 4, ARRAY['HDMI eARC + Optical + Bluetooth 5.3', 'Bluetooth + AUX + USB', 'Wi-Fi AirPlay 2 + Spotify Connect + HDMI eARC', 'RCA Phono + XLR Balanced Inputs']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('352a7181-7685-49af-a0b3-d513d33dc66c', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', '76ed5878-a379-4be3-99bb-ac3dd7148b8a', 'el_av_receivers_surround_format', 'Surround Sound Decoders', 'select'::attr_type, false, true, true, 5, ARRAY['Dolby Atmos & DTS:X Decoding', 'Dolby Digital Plus & DTS Virtual:X', 'High-Resolution Audio 24-bit/192kHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('aef6c5d1-263a-4781-a028-677d2d430216', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', '76ed5878-a379-4be3-99bb-ac3dd7148b8a', 'el_av_receivers_color', 'Unit Colour / Finish', 'select'::attr_type, false, true, true, 6, ARRAY['Matte Black', 'Brushed Charcoal Grey', 'Walnut Wood Grain Finish', 'Pure White']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e51535b8-e0a9-4b41-a0d6-7ab8fc060d38', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', 'b8634efb-a74d-4282-9f25-7834e9cd760a', 'el_bluetooth_portable_speakers_power_watts', 'Total Audio Output (RMS Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 100W RMS', '150W - 300W RMS', '400W - 800W RMS (Heavy Bass)', '1,000W+ High Power Home Cinema']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('12d0d368-600b-499a-acbc-8845621ac08c', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', 'b8634efb-a74d-4282-9f25-7834e9cd760a', 'el_bluetooth_portable_speakers_channels', 'Audio Channel Configuration', 'select'::attr_type, true, true, true, 2, ARRAY['2.0 Channel Stereo', '2.1 Channel (with Subwoofer)', '3.1 Channel with Center Dialog', '5.1 Channel Surround System', '7.1.2 Dolby Atmos Immersive 3D']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b218c0ab-67ab-4c2d-a9f4-d41ee4ae55cd', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', 'b8634efb-a74d-4282-9f25-7834e9cd760a', 'el_bluetooth_portable_speakers_subwoofer', 'Subwoofer Type', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Active Subwoofer', 'Built-in Dual Subwoofers', 'Wired External Subwoofer', 'No Subwoofer (Bookshelf Stereo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f796e9ba-fa49-476c-a90c-b3c4efd78839', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', 'b8634efb-a74d-4282-9f25-7834e9cd760a', 'el_bluetooth_portable_speakers_connectivity', 'Connectivity & Inputs', 'select'::attr_type, true, true, true, 4, ARRAY['HDMI eARC + Optical + Bluetooth 5.3', 'Bluetooth + AUX + USB', 'Wi-Fi AirPlay 2 + Spotify Connect + HDMI eARC', 'RCA Phono + XLR Balanced Inputs']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5bc27ce7-c103-4b28-a010-ece7d5c54fe0', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', 'b8634efb-a74d-4282-9f25-7834e9cd760a', 'el_bluetooth_portable_speakers_surround_format', 'Surround Sound Decoders', 'select'::attr_type, false, true, true, 5, ARRAY['Dolby Atmos & DTS:X Decoding', 'Dolby Digital Plus & DTS Virtual:X', 'High-Resolution Audio 24-bit/192kHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fbdeae6e-e847-4c62-a0dc-b5a85135e1c0', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', 'b8634efb-a74d-4282-9f25-7834e9cd760a', 'el_bluetooth_portable_speakers_color', 'Unit Colour / Finish', 'select'::attr_type, false, true, true, 6, ARRAY['Matte Black', 'Brushed Charcoal Grey', 'Walnut Wood Grain Finish', 'Pure White']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f6e33539-46a9-4d41-a590-89710d22e0f7', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', '3e41baae-b9b1-4aed-a32a-1958f323cd5f', 'el_floorstanding_bookshelf_speakers_power_watts', 'Total Audio Output (RMS Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 100W RMS', '150W - 300W RMS', '400W - 800W RMS (Heavy Bass)', '1,000W+ High Power Home Cinema']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a54a25f2-54a0-407b-a03b-5f99087a06e3', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', '3e41baae-b9b1-4aed-a32a-1958f323cd5f', 'el_floorstanding_bookshelf_speakers_channels', 'Audio Channel Configuration', 'select'::attr_type, true, true, true, 2, ARRAY['2.0 Channel Stereo', '2.1 Channel (with Subwoofer)', '3.1 Channel with Center Dialog', '5.1 Channel Surround System', '7.1.2 Dolby Atmos Immersive 3D']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a12e8440-bf6b-4b79-a2fd-f7a8d2ee4727', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', '3e41baae-b9b1-4aed-a32a-1958f323cd5f', 'el_floorstanding_bookshelf_speakers_subwoofer', 'Subwoofer Type', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Active Subwoofer', 'Built-in Dual Subwoofers', 'Wired External Subwoofer', 'No Subwoofer (Bookshelf Stereo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a70f15d8-c86a-4036-a3a1-2a19b6c9cb69', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', '3e41baae-b9b1-4aed-a32a-1958f323cd5f', 'el_floorstanding_bookshelf_speakers_connectivity', 'Connectivity & Inputs', 'select'::attr_type, true, true, true, 4, ARRAY['HDMI eARC + Optical + Bluetooth 5.3', 'Bluetooth + AUX + USB', 'Wi-Fi AirPlay 2 + Spotify Connect + HDMI eARC', 'RCA Phono + XLR Balanced Inputs']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('03a18879-d5d9-4477-a68b-e5fe4f79934e', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', '3e41baae-b9b1-4aed-a32a-1958f323cd5f', 'el_floorstanding_bookshelf_speakers_surround_format', 'Surround Sound Decoders', 'select'::attr_type, false, true, true, 5, ARRAY['Dolby Atmos & DTS:X Decoding', 'Dolby Digital Plus & DTS Virtual:X', 'High-Resolution Audio 24-bit/192kHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7ae6cf23-3555-4b23-a1f4-40d2fa5231cb', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'a54b514d-a92e-4a6b-bba6-6c9067636143', '3e41baae-b9b1-4aed-a32a-1958f323cd5f', 'el_floorstanding_bookshelf_speakers_color', 'Unit Colour / Finish', 'select'::attr_type, false, true, true, 6, ARRAY['Matte Black', 'Brushed Charcoal Grey', 'Walnut Wood Grain Finish', 'Pure White']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8e0f8bc2-4687-4860-abe9-54d9a48ed91c', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'b59cec22-e7bf-4434-8323-9436e304cb84', 'el_home_cinema_surround_packages_brand_model', 'Brand & Model Identification', 'text'::attr_type, true, false, true, 1, NULL, NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d1ec1d49-2066-4176-a7f2-4d978f1eda31', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'b59cec22-e7bf-4434-8323-9436e304cb84', 'el_home_cinema_surround_packages_spec_cap', 'Capacity / Primary Specification', 'select'::attr_type, true, true, true, 2, ARRAY['Standard Capacity', 'High Performance Capacity', 'Heavy Duty Commercial Grade']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6bc89e90-edca-48ec-aa93-1729738f694c', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'b59cec22-e7bf-4434-8323-9436e304cb84', 'el_home_cinema_surround_packages_connectivity', 'Connectivity & Interface', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Wi-Fi & Bluetooth', 'USB-C Direct Connection', 'AC Mains Wired Power']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('48950963-7713-428c-a792-a01606f738a0', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'b59cec22-e7bf-4434-8323-9436e304cb84', 'el_home_cinema_surround_packages_power', 'Power Consumption / Voltage', 'select'::attr_type, false, true, true, 4, ARRAY['220V - 240V Standard Mains', 'Energy Star A+++ Certified', 'Low Voltage Operable']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('35e41bf6-7ecc-4461-a200-2c33a05bd4d8', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'b59cec22-e7bf-4434-8323-9436e304cb84', 'el_home_cinema_surround_packages_condition', 'Product Condition', 'select'::attr_type, true, true, true, 5, ARRAY['Brand New Factory Sealed', 'Open Box Tested', 'Foreign Used Grade A']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d21d42f6-30ce-4f7e-a0f5-ea1d69b530af', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'b59cec22-e7bf-4434-8323-9436e304cb84', 'el_home_cinema_surround_packages_warranty', 'Warranty Period', 'select'::attr_type, false, true, true, 6, ARRAY['2 Years Official Warranty', '1 Year Official Warranty', '6 Months Store Warranty', 'No Warranty']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9c9483e4-a88c-4dbd-abf3-450097a96723', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', 'fadb223b-79dd-4612-a1cf-1c661f2c3354', 'el_large_format_8k_tvs_screen_size', 'Screen Size Class', 'select'::attr_type, true, true, true, 1, ARRAY['43-inch', '50-inch', '55-inch', '65-inch', '75-inch', '85-inch', '98-inch Large Format']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('34eb9951-6a59-449a-a559-bb2e79daf9ae', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', 'fadb223b-79dd-4612-a1cf-1c661f2c3354', 'el_large_format_8k_tvs_display_tech', 'Panel & Backlight Technology', 'select'::attr_type, true, true, true, 2, ARRAY['OLED (Self-Lit Pixels)', 'QLED Quantum Dot', 'Mini-LED High Peak Brightness', '4K UHD Direct-LED Backlight', 'Nanocell / Crystal UHD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('5b1618aa-d6a9-47ca-acce-b5e79fd91c2a', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', 'fadb223b-79dd-4612-a1cf-1c661f2c3354', 'el_large_format_8k_tvs_resolution', 'Display Resolution', 'select'::attr_type, true, true, true, 3, ARRAY['4K Ultra HD (3840 x 2160)', '8K UHD (7680 x 4320)', 'Full HD 1080p']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a1227f6e-d118-433f-a795-7606fd4e7aec', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', 'fadb223b-79dd-4612-a1cf-1c661f2c3354', 'el_large_format_8k_tvs_smart_os', 'Smart TV Operating System', 'select'::attr_type, true, true, true, 4, ARRAY['Google TV / Android TV', 'LG webOS Smart Platform', 'Samsung Tizen OS', 'Vidaa OS / Roku TV']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('96395589-cca4-4d24-aceb-cffdee4e94ec', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', 'fadb223b-79dd-4612-a1cf-1c661f2c3354', 'el_large_format_8k_tvs_refresh_rate', 'Native Refresh Rate', 'select'::attr_type, false, true, true, 5, ARRAY['120Hz Native (VRR / ALLM Gaming)', '144Hz Native Gaming', '60Hz Smooth Motion']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d9fc5aab-0007-43dc-a53f-a400722772f8', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', 'fadb223b-79dd-4612-a1cf-1c661f2c3354', 'el_large_format_8k_tvs_audio_hdmi', 'Audio & HDMI Specification', 'select'::attr_type, false, true, true, 6, ARRAY['Dolby Atmos + 4x HDMI 2.1 eARC', 'Dolby Audio + 3x HDMI 2.0', 'DTS Virtual:X + Optical Output']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b5df0dc4-bc7f-44e3-ac92-b050bf4e82e1', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '5f6167c8-ecbc-455c-823b-5e8d8ab08e50', 'el_oled_qled_smart_tvs_screen_size', 'Screen Size Class', 'select'::attr_type, true, true, true, 1, ARRAY['43-inch', '50-inch', '55-inch', '65-inch', '75-inch', '85-inch', '98-inch Large Format']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c0ce6255-b4bd-4526-a84d-2c6e8a6c3bff', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '5f6167c8-ecbc-455c-823b-5e8d8ab08e50', 'el_oled_qled_smart_tvs_display_tech', 'Panel & Backlight Technology', 'select'::attr_type, true, true, true, 2, ARRAY['OLED (Self-Lit Pixels)', 'QLED Quantum Dot', 'Mini-LED High Peak Brightness', '4K UHD Direct-LED Backlight', 'Nanocell / Crystal UHD']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ebd38233-7880-46c6-a297-015bf6453fef', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '5f6167c8-ecbc-455c-823b-5e8d8ab08e50', 'el_oled_qled_smart_tvs_resolution', 'Display Resolution', 'select'::attr_type, true, true, true, 3, ARRAY['4K Ultra HD (3840 x 2160)', '8K UHD (7680 x 4320)', 'Full HD 1080p']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('63b946e3-0297-4a91-a661-4ed4fc92404b', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '5f6167c8-ecbc-455c-823b-5e8d8ab08e50', 'el_oled_qled_smart_tvs_smart_os', 'Smart TV Operating System', 'select'::attr_type, true, true, true, 4, ARRAY['Google TV / Android TV', 'LG webOS Smart Platform', 'Samsung Tizen OS', 'Vidaa OS / Roku TV']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('507149a9-9d54-4d29-a66d-cb5611dbf200', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '5f6167c8-ecbc-455c-823b-5e8d8ab08e50', 'el_oled_qled_smart_tvs_refresh_rate', 'Native Refresh Rate', 'select'::attr_type, false, true, true, 5, ARRAY['120Hz Native (VRR / ALLM Gaming)', '144Hz Native Gaming', '60Hz Smooth Motion']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('31d7c5b7-8ec8-4afb-a62a-ba1a5531e3a9', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'ae4ccb79-3883-4592-bc9f-9f6dbde494dd', '5f6167c8-ecbc-455c-823b-5e8d8ab08e50', 'el_oled_qled_smart_tvs_audio_hdmi', 'Audio & HDMI Specification', 'select'::attr_type, false, true, true, 6, ARRAY['Dolby Atmos + 4x HDMI 2.1 eARC', 'Dolby Audio + 3x HDMI 2.0', 'DTS Virtual:X + Optical Output']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f4b18b60-feda-4451-a31e-9d8cda79c49e', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'ae9f5bf7-d790-4a00-9ecb-cd3f898654c5', 'el_soundbars_subwoofer_systems_power_watts', 'Total Audio Output (RMS Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 100W RMS', '150W - 300W RMS', '400W - 800W RMS (Heavy Bass)', '1,000W+ High Power Home Cinema']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b626dbdf-6291-412d-a286-78bbe45e634b', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'ae9f5bf7-d790-4a00-9ecb-cd3f898654c5', 'el_soundbars_subwoofer_systems_channels', 'Audio Channel Configuration', 'select'::attr_type, true, true, true, 2, ARRAY['2.0 Channel Stereo', '2.1 Channel (with Subwoofer)', '3.1 Channel with Center Dialog', '5.1 Channel Surround System', '7.1.2 Dolby Atmos Immersive 3D']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a68c2241-6a0b-42a7-a4b4-e803076e7772', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'ae9f5bf7-d790-4a00-9ecb-cd3f898654c5', 'el_soundbars_subwoofer_systems_subwoofer', 'Subwoofer Type', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Active Subwoofer', 'Built-in Dual Subwoofers', 'Wired External Subwoofer', 'No Subwoofer (Bookshelf Stereo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6a04aa81-dd2d-40e7-af61-735b89179ff3', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'ae9f5bf7-d790-4a00-9ecb-cd3f898654c5', 'el_soundbars_subwoofer_systems_connectivity', 'Connectivity & Inputs', 'select'::attr_type, true, true, true, 4, ARRAY['HDMI eARC + Optical + Bluetooth 5.3', 'Bluetooth + AUX + USB', 'Wi-Fi AirPlay 2 + Spotify Connect + HDMI eARC', 'RCA Phono + XLR Balanced Inputs']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('daac985c-8323-4bd9-a63e-4b3b974d9b3b', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'ae9f5bf7-d790-4a00-9ecb-cd3f898654c5', 'el_soundbars_subwoofer_systems_surround_format', 'Surround Sound Decoders', 'select'::attr_type, false, true, true, 5, ARRAY['Dolby Atmos & DTS:X Decoding', 'Dolby Digital Plus & DTS Virtual:X', 'High-Resolution Audio 24-bit/192kHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('658cf29f-79e7-4670-af24-ddb92ef88451', '4d09212a-7f77-4c9b-a918-d682e4a2332c', 'd52b63d3-f5f8-4ae9-a84f-d48bfe5a4866', 'ae9f5bf7-d790-4a00-9ecb-cd3f898654c5', 'el_soundbars_subwoofer_systems_color', 'Unit Colour / Finish', 'select'::attr_type, false, true, true, 6, ARRAY['Matte Black', 'Brushed Charcoal Grey', 'Walnut Wood Grain Finish', 'Pure White']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('16e5b56b-fc37-49f3-ac77-a0d5a4e2947d', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', 'd1dbe384-57ff-497d-8e83-a087324606d2', 'el_stereo_amplifiers_hifi_power_watts', 'Total Audio Output (RMS Watts)', 'select'::attr_type, true, true, true, 1, ARRAY['Under 100W RMS', '150W - 300W RMS', '400W - 800W RMS (Heavy Bass)', '1,000W+ High Power Home Cinema']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c532119f-1fa7-4889-a1af-e52f4d406dfd', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', 'd1dbe384-57ff-497d-8e83-a087324606d2', 'el_stereo_amplifiers_hifi_channels', 'Audio Channel Configuration', 'select'::attr_type, true, true, true, 2, ARRAY['2.0 Channel Stereo', '2.1 Channel (with Subwoofer)', '3.1 Channel with Center Dialog', '5.1 Channel Surround System', '7.1.2 Dolby Atmos Immersive 3D']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9fa81781-d82f-4b2d-a4e9-8b11976908ae', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', 'd1dbe384-57ff-497d-8e83-a087324606d2', 'el_stereo_amplifiers_hifi_subwoofer', 'Subwoofer Type', 'select'::attr_type, false, true, true, 3, ARRAY['Wireless Active Subwoofer', 'Built-in Dual Subwoofers', 'Wired External Subwoofer', 'No Subwoofer (Bookshelf Stereo)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1af8e1c4-bae0-4604-ab23-9d732423a241', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', 'd1dbe384-57ff-497d-8e83-a087324606d2', 'el_stereo_amplifiers_hifi_connectivity', 'Connectivity & Inputs', 'select'::attr_type, true, true, true, 4, ARRAY['HDMI eARC + Optical + Bluetooth 5.3', 'Bluetooth + AUX + USB', 'Wi-Fi AirPlay 2 + Spotify Connect + HDMI eARC', 'RCA Phono + XLR Balanced Inputs']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('df82f3ac-dba4-49d2-a5bf-3ad70008bfaa', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', 'd1dbe384-57ff-497d-8e83-a087324606d2', 'el_stereo_amplifiers_hifi_surround_format', 'Surround Sound Decoders', 'select'::attr_type, false, true, true, 5, ARRAY['Dolby Atmos & DTS:X Decoding', 'Dolby Digital Plus & DTS Virtual:X', 'High-Resolution Audio 24-bit/192kHz']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('eecb6ff2-5710-4aba-a564-5b5c20fe14c9', '4d09212a-7f77-4c9b-a918-d682e4a2332c', '96da3289-74af-4ac3-8b1f-4511bb410ea0', 'd1dbe384-57ff-497d-8e83-a087324606d2', 'el_stereo_amplifiers_hifi_color', 'Unit Colour / Finish', 'select'::attr_type, false, true, true, 6, ARRAY['Matte Black', 'Brushed Charcoal Grey', 'Walnut Wood Grain Finish', 'Pure White']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('6eace7b2-565c-4c82-abfc-67fa0e17c537', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', 'b0f3a795-83bf-4b82-8190-7f3e2c9b57b8', 'el_controllers_racing_wheels_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('e0fb9715-d535-468a-aacb-d12ab8bacd4e', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', 'b0f3a795-83bf-4b82-8190-7f3e2c9b57b8', 'el_controllers_racing_wheels_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4c39a726-ca4f-465d-ad52-3cc27abbd29e', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', 'b0f3a795-83bf-4b82-8190-7f3e2c9b57b8', 'el_controllers_racing_wheels_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4fadeea5-6f40-49ce-a11a-70c6380f8d73', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', 'b0f3a795-83bf-4b82-8190-7f3e2c9b57b8', 'el_controllers_racing_wheels_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d0db3f7f-ca82-4ff5-a53e-3d8076cfc510', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', 'b0f3a795-83bf-4b82-8190-7f3e2c9b57b8', 'el_controllers_racing_wheels_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('1dd2c6cb-11fa-4305-a6a5-c7593dfa8a92', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', 'b0f3a795-83bf-4b82-8190-7f3e2c9b57b8', 'el_controllers_racing_wheels_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('cb1cdc7d-7013-42d5-ac51-5a24f495786a', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', '31456115-41fa-42d4-9b67-a0e54027c62e', 'el_gaming_headsets_capture_cards_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('f2cda37a-d604-4431-acf1-882456539e2e', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', '31456115-41fa-42d4-9b67-a0e54027c62e', 'el_gaming_headsets_capture_cards_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('98ba32be-729e-4897-a6c9-a95222e81f4b', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', '31456115-41fa-42d4-9b67-a0e54027c62e', 'el_gaming_headsets_capture_cards_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('83974ec5-858c-47f5-a970-2c8772d29d84', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', '31456115-41fa-42d4-9b67-a0e54027c62e', 'el_gaming_headsets_capture_cards_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('071df66a-bad1-43be-a1fa-568e7af5ef6a', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', '31456115-41fa-42d4-9b67-a0e54027c62e', 'el_gaming_headsets_capture_cards_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b6168b9e-655b-4cce-a985-ad1714256a5b', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '195fffee-287a-4a6b-8f69-6c55dea7fd75', '31456115-41fa-42d4-9b67-a0e54027c62e', 'el_gaming_headsets_capture_cards_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('34df6836-acac-4527-ad80-b024acb9e599', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '11ba61cd-7226-4ad1-9069-891ed0621cfe', 'el_nintendo_switch_consoles_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c21ff443-3905-4818-a783-02b5e7de9e04', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '11ba61cd-7226-4ad1-9069-891ed0621cfe', 'el_nintendo_switch_consoles_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b4562ce8-6d28-4ff5-adbe-914344361abf', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '11ba61cd-7226-4ad1-9069-891ed0621cfe', 'el_nintendo_switch_consoles_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('26f88b43-976a-4930-a47b-da2219d516f0', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '11ba61cd-7226-4ad1-9069-891ed0621cfe', 'el_nintendo_switch_consoles_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('0d04d94d-90b3-4b2c-a434-ae894025c9fc', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '11ba61cd-7226-4ad1-9069-891ed0621cfe', 'el_nintendo_switch_consoles_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('33df920f-46ef-4e83-aac6-663a8eadcc4f', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '11ba61cd-7226-4ad1-9069-891ed0621cfe', 'el_nintendo_switch_consoles_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('43f6e9c9-8269-406d-a181-b173b383d3e0', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea3b4920-5a01-40cb-9827-dc1e9be4e1b4', 'el_playstation_5_consoles_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2fb94cf5-6d07-47f3-a9ce-6c148b30208e', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea3b4920-5a01-40cb-9827-dc1e9be4e1b4', 'el_playstation_5_consoles_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9a9adbd5-be31-405f-a6c5-eb3c19e58638', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea3b4920-5a01-40cb-9827-dc1e9be4e1b4', 'el_playstation_5_consoles_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bf54e39b-8bee-4051-af94-38b01e113064', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea3b4920-5a01-40cb-9827-dc1e9be4e1b4', 'el_playstation_5_consoles_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('4d000b46-cb92-41d1-a7e8-afa2369ff56f', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea3b4920-5a01-40cb-9827-dc1e9be4e1b4', 'el_playstation_5_consoles_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('018b967d-0fc2-485c-a5c9-4dbc2d548777', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea3b4920-5a01-40cb-9827-dc1e9be4e1b4', 'el_playstation_5_consoles_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('3b8b9bda-e4b6-4ff6-ad20-a1a55dec5a79', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea288c3b-0cd2-4ec3-9345-855aef9a8507', 'el_playstation_games_software_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8e2b6f0d-5843-42cb-aa9e-02b703f57ffa', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea288c3b-0cd2-4ec3-9345-855aef9a8507', 'el_playstation_games_software_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('431af427-0b85-4da4-a6d4-d98714ddf842', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea288c3b-0cd2-4ec3-9345-855aef9a8507', 'el_playstation_games_software_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('06fe8ac9-cbad-42c1-a042-1a30ab594388', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea288c3b-0cd2-4ec3-9345-855aef9a8507', 'el_playstation_games_software_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('b785c780-3f2f-49b8-ab55-2dacf39de969', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea288c3b-0cd2-4ec3-9345-855aef9a8507', 'el_playstation_games_software_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('800d3849-e525-47f5-a045-3a7cf7a5b7bb', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', 'ea288c3b-0cd2-4ec3-9345-855aef9a8507', 'el_playstation_games_software_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('36ef30c2-148a-463b-ab3a-530a6c360367', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', '332c220f-c083-412e-ae8c-8d223a213d21', 'el_playstation_vr_accessories_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('c4bc4066-2c3e-4226-a1cf-3b72df400dcc', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', '332c220f-c083-412e-ae8c-8d223a213d21', 'el_playstation_vr_accessories_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('8f2aeafe-ae35-4453-a875-453d5745a081', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', '332c220f-c083-412e-ae8c-8d223a213d21', 'el_playstation_vr_accessories_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('707655fc-02c2-4cd8-a82c-92c165f4fff8', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', '332c220f-c083-412e-ae8c-8d223a213d21', 'el_playstation_vr_accessories_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a9f34d6d-f322-4800-a11b-f785ba991fa2', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', '332c220f-c083-412e-ae8c-8d223a213d21', 'el_playstation_vr_accessories_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('63509e0a-d63d-4b06-a08d-ef83934892b2', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', '337b9358-57d6-42c9-bb9a-32851ce4a4fa', '332c220f-c083-412e-ae8c-8d223a213d21', 'el_playstation_vr_accessories_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d26e7a34-7142-4c63-a8cc-aa7c41ed7dea', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '4c5b8198-3ee3-493d-aa84-a541b03dec4b', 'el_pc_gaming_handhelds_cpu', 'Processor (CPU)', 'select'::attr_type, true, true, true, 1, ARRAY['Intel Core i7 (12th/13th/14th Gen)', 'Intel Core i9 / Core Ultra 7/9', 'Intel Core i5 (11th/12th/13th Gen)', 'AMD Ryzen 7 / Ryzen 9', 'Apple M2 / M3 / M4 Series', 'Intel Celeron / Core i3 Entry']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ba3f839a-22c1-4f53-a385-c9d7539542bd', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '4c5b8198-3ee3-493d-aa84-a541b03dec4b', 'el_pc_gaming_handhelds_ram', 'RAM Memory Installed', 'select'::attr_type, true, true, true, 2, ARRAY['8GB High Speed RAM', '16GB DDR4 / DDR5', '32GB DDR5 Performance RAM', '64GB Professional RAM', '16GB / 24GB Unified Memory (Apple)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7da1d062-4daf-4305-aa27-a05e9e6128d2', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '4c5b8198-3ee3-493d-aa84-a541b03dec4b', 'el_pc_gaming_handhelds_storage', 'Storage Drive Capacity', 'select'::attr_type, true, true, true, 3, ARRAY['256GB PCIe NVMe SSD', '512GB PCIe NVMe SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB NVMe SSD', '1TB HDD + 256GB SSD Dual Drive']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('99ec4ac4-5b3f-4fc3-a337-7a0f9f7208cd', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '4c5b8198-3ee3-493d-aa84-a541b03dec4b', 'el_pc_gaming_handhelds_gpu', 'Graphics Card (GPU)', 'select'::attr_type, true, true, true, 4, ARRAY['Dedicated NVIDIA GeForce RTX 4060 (8GB)', 'Dedicated NVIDIA GeForce RTX 4070 / 4080', 'Dedicated RTX 3050 / 3060 (6GB)', 'Integrated Intel Iris Xe / Intel Arc', 'Integrated AMD Radeon Graphics', 'Apple Silicon Integrated 10-40 Core GPU']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('84127958-0b0a-415a-af57-2699a25fcc39', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '4c5b8198-3ee3-493d-aa84-a541b03dec4b', 'el_pc_gaming_handhelds_display', 'Screen Display Size & Panel', 'select'::attr_type, false, true, true, 5, ARRAY['13.3" - 13.6" Liquid Retina / IPS', '14.0" 2.8K OLED / IPS 90Hz-120Hz', '15.6" Full HD 1080p Anti-Glare', '16.0" QHD+ 165Hz-240Hz High Refresh', '17.3" Desktop Replacement Gaming Screen', 'N/A (Desktop Tower / Mini PC)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('06bbba9c-8b9d-414e-a787-9a39785a8449', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'ba3790f8-1560-42b3-a873-07b376ab3e8b', '4c5b8198-3ee3-493d-aa84-a541b03dec4b', 'el_pc_gaming_handhelds_condition', 'Device Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Factory Sealed', 'Open Box / Like New in Box', 'Foreign Used (UK / US Used - Grade A Pristine)', 'Foreign Used (Grade B Clean)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('a70f6953-b20f-410a-a6fc-748cdadd383f', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '0826415c-caab-4467-8bc0-4245151b6211', 'el_xbox_games_software_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('2bb9263c-142f-4dc2-aafb-4e9563905245', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '0826415c-caab-4467-8bc0-4245151b6211', 'el_xbox_games_software_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('fcd1abb0-ce7e-440e-a034-1d1b3aa40dc9', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '0826415c-caab-4467-8bc0-4245151b6211', 'el_xbox_games_software_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bb46cec1-598b-4f6d-a2d0-b2a1f53f932e', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '0826415c-caab-4467-8bc0-4245151b6211', 'el_xbox_games_software_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('ab8e25dc-7040-4413-ac1c-da110d8eb4aa', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '0826415c-caab-4467-8bc0-4245151b6211', 'el_xbox_games_software_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('9cbe51dd-7a01-4a73-a47f-b1767b82e0ee', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '0826415c-caab-4467-8bc0-4245151b6211', 'el_xbox_games_software_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('7cc2792d-39c4-417d-a6dc-56318c98b5f3', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '3ba582dd-88c0-48b5-87fb-e27bb9a7c88c', 'el_xbox_series_consoles_platform', 'Gaming Platform / Ecosystem', 'select'::attr_type, true, true, true, 1, ARRAY['Sony PlayStation 5 (PS5)', 'Microsoft Xbox Series X / Series S', 'Nintendo Switch (OLED / Standard)', 'Steam Deck / Windows PC Handheld', 'Multi-Platform Compatible']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('46675937-7d5b-45d9-abe2-f5ccc029d462', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '3ba582dd-88c0-48b5-87fb-e27bb9a7c88c', 'el_xbox_series_consoles_edition', 'Console Edition / Model Type', 'select'::attr_type, true, true, true, 2, ARRAY['PS5 Slim Disc Edition', 'PS5 Slim Digital Edition', 'PS5 Pro Enhanced Edition', 'Xbox Series X (1TB 4K Disc)', 'Xbox Series S (512GB/1TB All-Digital)', 'Nintendo Switch OLED Model', 'Physical Game Disc / Cartridge', 'Wireless Controller / Accessory']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('d4c290b5-e5be-46e8-a5fb-cecf080c4615', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '3ba582dd-88c0-48b5-87fb-e27bb9a7c88c', 'el_xbox_series_consoles_storage_cap', 'Storage / SSD Capacity', 'select'::attr_type, false, true, true, 3, ARRAY['512GB High-Speed NVMe SSD', '825GB Custom SSD', '1TB Ultra Fast PCIe Gen4 SSD', '2TB Internal SSD', '64GB eMMC (Nintendo Switch)', 'N/A (Accessory / Disc)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('bcd9822b-a019-409f-a8f2-2eed76b1e313', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '3ba582dd-88c0-48b5-87fb-e27bb9a7c88c', 'el_xbox_series_consoles_connectivity', 'Wireless & Output Ports', 'select'::attr_type, false, true, true, 4, ARRAY['HDMI 2.1 (4K 120Hz / 8K Support) + Wi-Fi 6', 'Dual Wireless Bluetooth 5.2 + USB-C', 'Low-Latency 2.4GHz Wireless Dongle + Bluetooth', 'HDMI 2.0 (1080p Dock Output)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('02f0eda1-df8d-4e5e-a383-253fca18206d', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '3ba582dd-88c0-48b5-87fb-e27bb9a7c88c', 'el_xbox_series_consoles_controllers_inc', 'Controllers Included in Box', 'select'::attr_type, false, true, true, 5, ARRAY['1x Wireless Controller Included', '2x Wireless Controllers Included (Bundle)', 'Controller Only (No Console)', 'No Controllers (Software / Game Title)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();

INSERT INTO attribute_definitions (id, category_id, subcategory_id, family_id, key, label, data_type, is_required, is_filterable, is_searchable, sort_order, options, unit, is_active, created_at, updated_at)
VALUES ('62fc0cbe-03af-46af-afde-ac05076519ac', '7e7ae9fa-88df-495a-8c3c-84a248bc7874', 'acb0f18d-9741-44f3-93a1-950c06f2d346', '3ba582dd-88c0-48b5-87fb-e27bb9a7c88c', 'el_xbox_series_consoles_condition', 'Product Condition', 'select'::attr_type, true, true, true, 6, ARRAY['Brand New Sealed in Box', 'Open Box / Pristine Complete', 'Foreign Used (Clean Condition - Tested 100%)']::text[], NULL, true, now(), now())
ON CONFLICT (category_id, key) DO UPDATE
SET family_id = EXCLUDED.family_id, subcategory_id = EXCLUDED.subcategory_id, label = EXCLUDED.label, data_type = EXCLUDED.data_type, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_searchable = true, sort_order = EXCLUDED.sort_order, options = EXCLUDED.options, is_active = true, updated_at = now();
