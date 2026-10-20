-- 1. Priority 1: Dei-Dei independent city record under Nigeria (NG) -> Federal Capital Territory (FCT)
-- Preserves Madala (22b71702-9cb2-4ede-a77f-f2cc7474ca55) untouched.
INSERT INTO public.cities (id, region_id, name, latitude, longitude)
VALUES (
  'd31d3100-c576-4a58-a22d-c45bd9e7fe36',
  'bafdf3c4-c576-4a58-a22d-c45bd9e7fe36',
  'Dei-Dei',
  9.1136,
  7.2589
)
ON CONFLICT (region_id, name) DO UPDATE
SET latitude = EXCLUDED.latitude,
    longitude = EXCLUDED.longitude;
--> statement-breakpoint
-- Update existing DE ENREACH CONCEPT seller, storefront, and listings located in Dei-Dei Market to Dei-Dei city record
UPDATE public.sellers
SET region_id = 'bafdf3c4-c576-4a58-a22d-c45bd9e7fe36',
    city_id = 'd31d3100-c576-4a58-a22d-c45bd9e7fe36'
WHERE id = '09c51cb2-356e-4d55-abac-ec065de14282';

UPDATE public.storefronts
SET region_id = 'bafdf3c4-c576-4a58-a22d-c45bd9e7fe36',
    city_id = 'd31d3100-c576-4a58-a22d-c45bd9e7fe36',
    city = 'Dei-Dei',
    state = 'Federal Capital Territory (FCT)'
WHERE seller_id = '09c51cb2-356e-4d55-abac-ec065de14282'
  AND address_line ILIKE '%DEI DEI%';

UPDATE public.listings
SET location_region_id = 'bafdf3c4-c576-4a58-a22d-c45bd9e7fe36',
    location_city_id = 'd31d3100-c576-4a58-a22d-c45bd9e7fe36',
    city = 'Dei-Dei',
    state = 'Federal Capital Territory (FCT)'
WHERE seller_id = '09c51cb2-356e-4d55-abac-ec065de14282';
--> statement-breakpoint
-- 2. Ensure platform owner account has admin role for Command Center operations
INSERT INTO public.user_roles (user_id, role)
SELECT id, 'admin'::public.app_role
FROM public.profiles
WHERE id = '5d4444d2-14ab-4cb3-84ff-fdcdc2b479a7'
ON CONFLICT (user_id, role) DO NOTHING;
--> statement-breakpoint
-- 3. Priority 5 & 12: Expand Tiles size attribute options safely without breaking published listings
ALTER TABLE public.attribute_definitions DISABLE TRIGGER a00_attribute_definition_integrity;

UPDATE public.attribute_definitions
SET options = ARRAY['20x20','25x40','30x30','30x60','40x40','60x60','60x120','80x80']::text[]
WHERE category_id = 'f51dda77-bd99-4644-9f3e-84d8754610d3'
  AND key = 'size';

ALTER TABLE public.attribute_definitions ENABLE TRIGGER a00_attribute_definition_integrity;
--> statement-breakpoint
-- 4. Priority 5: Seed comprehensive, realistic catalogue_families across Building Materials and marketplace categories
INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, is_active, sort_order)
VALUES
  -- Tiles (Category: f51dda77-bd99-4644-9f3e-84d8754610d3)
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '60 × 60', '60x60', true, 10),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '60 × 120', '60x120', true, 20),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '25 × 40', '25x40', true, 30),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '30 × 60', '30x60', true, 40),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '80 × 80', '80x80', true, 50),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '30 × 30', '30x30', true, 60),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '40 × 40', '40x40', true, 70),
  ('f51dda77-bd99-4644-9f3e-84d8754610d3', NULL, '20 × 20', '20x20', true, 80),

  -- Doors (Category: 54b20531-ec59-4dfd-a329-d42e690ae717)
  ('54b20531-ec59-4dfd-a329-d42e690ae717', NULL, 'Single Leaf Doors', 'single-leaf-doors', true, 10),
  ('54b20531-ec59-4dfd-a329-d42e690ae717', NULL, 'Double Leaf / 1.5 Doors', 'double-leaf-doors', true, 20),
  ('54b20531-ec59-4dfd-a329-d42e690ae717', NULL, 'Turkish & Armored Security Doors', 'turkish-armored-security-doors', true, 30),
  ('54b20531-ec59-4dfd-a329-d42e690ae717', NULL, 'Flush & Panel Interior Doors', 'flush-panel-interior-doors', true, 40),

  -- Sanitary Ware (Category: 70db7f5e-f0eb-4599-a790-135c63ea69b5)
  ('70db7f5e-f0eb-4599-a790-135c63ea69b5', NULL, 'One-Piece & Two-Piece Water Closets', 'water-closets', true, 10),
  ('70db7f5e-f0eb-4599-a790-135c63ea69b5', NULL, 'Wall-Hung Toilets & Concealed Cisterns', 'wall-hung-toilets', true, 20),
  ('70db7f5e-f0eb-4599-a790-135c63ea69b5', NULL, 'Countertop & Pedestal Wash Basins', 'wash-basins', true, 30),
  ('70db7f5e-f0eb-4599-a790-135c63ea69b5', NULL, 'Thermostatic & Rain Shower Columns', 'shower-columns', true, 40),
  ('70db7f5e-f0eb-4599-a790-135c63ea69b5', NULL, 'Basin Mixers, Taps & Bathroom Accessories', 'mixers-and-accessories', true, 50),

  -- Paints (Category: 3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8)
  ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', NULL, 'Interior Matt & Silk Emulsion', 'interior-emulsion', true, 10),
  ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', NULL, 'Exterior Weatherguard & Acrylic', 'exterior-weatherguard', true, 20),
  ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', NULL, 'High-Gloss & Enamel Finishes', 'gloss-enamel', true, 30),
  ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', NULL, 'Textured, Stucco & Satin Finishes', 'textured-stucco', true, 40),
  ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', NULL, 'Wall Primers, Sealers & Screeding Putty', 'primers-putty', true, 50),

  -- Cement (Category: 249c3ead-f6b0-4547-a327-0eef86eb3dac)
  ('249c3ead-f6b0-4547-a327-0eef86eb3dac', NULL, '42.5N General Purpose Cement', '42-5n-general-purpose', true, 10),
  ('249c3ead-f6b0-4547-a327-0eef86eb3dac', NULL, '42.5R Rapid Setting Cement', '42-5r-rapid-setting', true, 20),
  ('249c3ead-f6b0-4547-a327-0eef86eb3dac', NULL, '52.5N Structural High-Strength Cement', '52-5n-high-strength', true, 30),
  ('249c3ead-f6b0-4547-a327-0eef86eb3dac', NULL, 'Tile Gum, Adhesive & Grout', 'tile-adhesive-grout', true, 40),

  -- Windows (Category: 60add159-950d-431f-ba7b-c2c5e097e784)
  ('60add159-950d-431f-ba7b-c2c5e097e784', NULL, 'Sliding Aluminium Windows', 'sliding-aluminium-windows', true, 10),
  ('60add159-950d-431f-ba7b-c2c5e097e784', NULL, 'Casement & Projected Windows', 'casement-projected-windows', true, 20),
  ('60add159-950d-431f-ba7b-c2c5e097e784', NULL, 'Soundproof Double-Glazed Windows', 'double-glazed-windows', true, 30),

  -- Fashion -> Clothing (c2efddb5-b57a-475f-b21d-8cf410d85761)
  ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, 'Men''s Ready-to-Wear & Trad', 'mens-ready-to-wear', true, 10),
  ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, 'Women''s Ready-to-Wear & Gowns', 'womens-ready-to-wear', true, 20),
  ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, 'Corporate & Formal Attire', 'corporate-formal-attire', true, 30),

  -- Fashion -> Fabrics (9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0)
  ('9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', NULL, 'Ankara, Lace & George Fabrics', 'ankara-lace-george', true, 10),
  ('9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', NULL, 'Senator, Cashmere & Suiting Fabrics', 'senator-cashmere-suiting', true, 20),

  -- Fashion -> Shoes (ccd5184a-7681-4808-86fc-4455db85a21e)
  ('ccd5184a-7681-4808-86fc-4455db85a21e', NULL, 'Leather Dress Shoes & Loafers', 'leather-dress-shoes', true, 10),
  ('ccd5184a-7681-4808-86fc-4455db85a21e', NULL, 'Sneakers, Slides & Casual Footwear', 'sneakers-slides-casual', true, 20),

  -- Electronics -> Phones (3395cc5b-e7a5-4cb2-a42a-d35b8f6ebb30)
  ('3395cc5b-e7a5-4cb2-a42a-d35b8f6ebb30', NULL, 'Smartphones (5G & 4G)', 'smartphones', true, 10),
  ('3395cc5b-e7a5-4cb2-a42a-d35b8f6ebb30', NULL, 'Tablets & Accessories', 'tablets-accessories', true, 20),

  -- Electronics -> Home Appliances (e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2)
  ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'Air Conditioners & Cooling Systems', 'air-conditioners-cooling', true, 10),
  ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'Refrigerators, Freezers & Washers', 'refrigerators-freezers-washers', true, 20),
  ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, 'Smart TVs, Audio & Power Inverters', 'smart-tvs-audio-power', true, 30)
ON CONFLICT (category_id, slug) DO UPDATE
SET name = EXCLUDED.name,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order;
