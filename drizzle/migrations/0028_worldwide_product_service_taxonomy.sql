-- =========================================================================
-- 0028_worldwide_product_service_taxonomy.sql
-- Zitro Market: Worldwide Scalable Product & Service Architecture Seed
-- Fully Idempotent with ON CONFLICT resolution
-- =========================================================================

DO $$
DECLARE
  v_niche_id uuid;
  v_cat_id uuid;
  v_sub_id uuid;
BEGIN

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('building-materials', 'Building Materials', 'product', 'Construction finishing, structural supplies and building hardware', 1)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('fashion', 'Fashion & Apparel', 'product', 'African and international ready-to-wear, fabrics, footwear and luxury accessories', 2)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('electronics', 'Electronics & Gadgets', 'product', 'Smartphones, computing, home entertainment and consumer electronics', 3)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('furniture-home', 'Furniture & Home Decor', 'product', 'Living, bedroom, office furniture, lighting and interior accents', 4)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('automotive', 'Automotive & Vehicles', 'product', 'Tokunbo and new vehicles, commercial trucks, spare parts and fluids', 5)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('agriculture', 'Agriculture & Agro-Allied', 'product', 'Farm machinery, irrigation, animal feed and agricultural inputs', 6)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('industrial-power', 'Industrial Equipment & Power', 'product', 'Generators, solar systems, industrial machinery and safety gear', 7)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('food-groceries', 'Food & Groceries', 'product', 'Packaged groceries, rice, grains, bulk food staples and seasonings', 8)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('health-beauty', 'Health & Beauty', 'product', 'Skincare, Arabian fragrances, makeup, hair and personal wellness', 9)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('construction-finishing', 'Construction & Finishing Services', 'service', 'Master artisans, installations, structural works and building maintenance', 10)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('interior-design', 'Interior Design & Renovation', 'service', 'Space planning, interior styling, custom fit-outs and residential finishing', 11)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  INSERT INTO public.niches (slug, name, mode, description, sort_order)
  VALUES ('professional-creative-services', 'Professional & Creative Services', 'service', 'Tailoring, event planning, logistics, automotive diagnostics and technical consulting', 12)
  ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name, description = EXCLUDED.description, mode = EXCLUDED.mode, sort_order = EXCLUDED.sort_order;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'tiles', 'Tiles & Slabs', 1, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'doors', 'Doors & Entryways', 2, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'sanitary-ware', 'Sanitary Ware & Bathrooms', 3, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'paints', 'Paints & Wall Coatings', 4, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'cement', 'Cement & Concrete Products', 5, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'windows', 'Windows & Glazing', 6, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'roofing-materials', 'Roofing Materials', 7, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'steel-iron-reinforcement', 'Steel, Iron & Reinforcement', 8, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'plumbing-pipes-fittings', 'Plumbing Pipes & Fittings', 9, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'electrical-cables-fittings', 'Electrical Cables & Distribution', 10, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'building-materials';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'stainless-steel', 'Stainless Steel & Hardware', 11, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'clothing', 'Men & Women Native Wear', 12, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'mens-clothing', 'Men''s Formal & Native Attire', 13, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'womens-clothing', 'Women''s Dresses & RTW', 14, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'fabrics', 'Textiles, Ankara & Lace', 15, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'shoes', 'Shoes & Footwear', 16, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'bags-leather-goods', 'Bags, Luggage & Leather', 17, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'fashion';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'jewelry-watches', 'Jewelry & Luxury Watches', 18, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'phones', 'Smartphones & Tablets', 19, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'home-appliances', 'Home & Kitchen Appliances', 20, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'computers-laptops', 'Computers & Laptops', 21, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'tvs-home-audio', 'TVs & Home Audio', 22, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'video-gaming', 'Video Gaming & Consoles', 23, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'phone-accessories', 'Phone Cases & Power Accessories', 24, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'electronics';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'computer-accessories', 'Computer Peripherals & Networking', 25, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'furniture-home';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'living-room-furniture', 'Living Room Furniture', 26, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'furniture-home';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'bedroom-furniture', 'Bedroom Furniture & Mattresses', 27, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'furniture-home';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'office-furniture', 'Office & Commercial Furniture', 28, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'furniture-home';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'home-lighting', 'Home Lighting & Fixtures', 29, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'automotive';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'cars-vehicles', 'Cars, SUVs & Commercial Vehicles', 30, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'automotive';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'auto-parts-spares', 'Auto Spare Parts & Fluids', 31, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'agriculture';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'farm-machinery-tools', 'Farm Machinery & Implements', 32, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'agriculture';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'agro-inputs-feeds', 'Agro Inputs, Seeds & Feeds', 33, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'industrial-power';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'generators-solar-power', 'Generators, Solar & Inverters', 34, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'industrial-power';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'safety-ppe', 'Industrial Safety Gear & PPE', 35, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'food-groceries';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'packaged-groceries', 'Packaged Groceries & Grains', 36, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'health-beauty';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'skincare-cosmetics', 'Skincare, Fragrances & Cosmetics', 37, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'tiling-services', 'Tiling Services', 101, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'painting-services', 'Painting & Wall Finishes', 102, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'pop-ceilings', 'POP & Suspended Ceilings', 103, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'electrical-services', 'Electrical Installation & Repair', 104, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'plumbing-services', 'Plumbing & Pipefitting', 105, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'carpentry-woodwork', 'Carpentry & Woodwork', 106, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'welding-metal-fabrication', 'Welding & Metal Fabrication', 107, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'solar-inverter-services', 'Solar & Inverter Installation', 108, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'borehole-water-treatment', 'Borehole Drilling & Water Treatment', 109, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'cctv-security-services', 'CCTV & Security Systems', 110, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'ac-refrigeration-services', 'AC & Refrigeration Services', 111, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'construction-finishing';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'generator-repair-services', 'Generator Repair & Servicing', 112, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'interior-design';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'residential-interiors', 'Residential & Commercial Interiors', 113, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'tailoring-fashion-services', 'Bespoke Tailoring & Fashion Design', 114, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'event-planning-catering', 'Event Planning & Catering', 115, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'auto-mechanic-diagnostics', 'Auto Mechanic & Diagnostics', 116, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'cleaning-fumigation-services', 'Cleaning, Janitorial & Fumigation', 117, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'makeup-beauty-services', 'Makeup, Beauty & Hairstyling', 118, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'logistics-dispatch-services', 'Logistics, Freight & Dispatch', 119, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_niche_id FROM public.niches WHERE slug = 'professional-creative-services';
  IF v_niche_id IS NOT NULL THEN
    INSERT INTO public.categories (niche_id, slug, name, sort_order, is_active)
    VALUES (v_niche_id, 'architectural-structural-design', 'Architectural & Structural Design', 120, true)
    ON CONFLICT (niche_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'floor-tiles', 'Floor Tiles', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'wall-tiles', 'Wall Tiles', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'outdoor-tiles', 'Exterior & Pavers', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'porcelain-slabs', 'Porcelain Slabs', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'mosaics-borders', 'Mosaic & Borders', 5, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'step-riser-tiles', 'Step & Riser Tiles', 6, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'security-doors', 'Armored Security Doors', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'pivot-doors', 'Modern Pivot Doors', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'interior-doors', 'Flush Interior Doors', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'wooden-doors', 'Solid Hardwood Doors', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'wpc-glass-doors', 'Waterproof WPC & Glass Doors', 5, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'toilets', 'Toilets & Smart Closets', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'basins', 'Wash Basins & Vanities', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'showers', 'Rain Showers & Mixers', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'kitchen-sink', 'Kitchen Sinks & Faucets', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'bathtubs-jacuzzis', 'Bathtubs & Jacuzzis', 5, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'bathroom-accessories', 'Bathroom Accessories Sets', 6, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'emulsion', 'Interior Emulsion & Silk', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'exterior-weatherguard', 'Exterior Weatherguard', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'textured', 'Textured & Stucco Plaster', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'gloss', 'High-Gloss Enamel', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'primers-sealers', 'Primers & Undercoats', 5, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'floor-epoxy', 'Floor Epoxy & Industrial Coatings', 6, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'portland', 'Portland Grey Cement', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'tile-adhesives-grouts', 'Tile Adhesives & Grouts', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'white-cement-pop', 'White Cement & POP Plaster', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'waterproofing-mortars', 'Waterproofing Mortars', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'windows';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'aluminium-windows', 'Sliding Aluminium Windows', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'windows';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'casement-windows', 'Casement & Projected Windows', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'windows';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'glazing-glass', 'Acoustic & Tinted Glass', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'windows';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'louvres-grilles', 'Louvres & Security Grilles', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'roofing-materials';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'stone-coated-metrotiles', 'Stone-Coated Metrotiles', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'roofing-materials';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'aluminium-longspan', 'Aluminium Longspan Sheets', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'roofing-materials';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'step-tile-sheets', 'Step-Tile Corrugated Sheets', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'roofing-materials';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'roofing-felt-waterproofing', 'Roofing Felt & Bitumen Membrane', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'steel-iron-reinforcement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'tmt-deformed-rebars', 'TMT Deformed Rebars', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'steel-iron-reinforcement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'structural-beams', 'Structural H & I Beams', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'steel-iron-reinforcement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'brc-mesh-binding-wire', 'BRC Mesh & Binding Wire', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'steel-iron-reinforcement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'hollow-pipes-tubes', 'Hollow Steel Pipes & Tubes', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-pipes-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ppr-pipes', 'PPR Hot & Cold Pipes', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-pipes-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'pvc-drainage-pipes', 'PVC Drainage & Waste Pipes', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-pipes-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'cpvc-supply-pipes', 'CPVC Water Supply Pipes', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-pipes-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'brass-valves-couplings', 'Brass Valves & Couplings', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-cables-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'copper-conduit-cables', 'Pure Copper Conduit Cables', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-cables-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'armored-cables', 'Armored Underground Cables', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-cables-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'distribution-boards-mcbs', 'Distribution Boards & Breakers', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-cables-fittings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'switches-sockets', 'Designer Switches & Sockets', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'stainless-steel';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'rails', 'Handrails & Balustrades', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'stainless-steel';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'pipes', 'Stainless Pipes & Tubes', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'stainless-steel';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'sheets', 'Stainless Sheets & Plates', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'kaftans-agbada', 'Kaftans & Agbada Native Sets', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'mens-suits', 'Corporate Suits & Blazers', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'shirts-polos', 'Casual Shirts & Polos', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'trousers-jeans', 'Chinos, Trousers & Jeans', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'womens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ankara-dresses', 'Ready-to-Wear Ankara Dresses', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'womens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'corporate-women', 'Corporate Blouses & Skirts', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'womens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'evening-gowns', 'Evening & Reception Gowns', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'womens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'loungewear-coords', 'Loungewear & Co-ord Sets', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ankara-prints', 'Cotton Ankara Prints', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'swiss-voile-laces', 'Swiss Voile & Cord Laces', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'george-textiles', 'George & Indian Silks', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'cashmere-suiting', 'Cashmere & Wool Suiting', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'shoes';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'mens-formal-shoes', 'Men''s Handcrafted Loafers & Oxfords', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'shoes';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'womens-heels-sandals', 'Women''s Heels & Sandals', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'shoes';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'sneakers-casual-shoes', 'Sneakers & Casual Shoes', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'shoes';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'traditional-leather-slippers', 'Traditional Leather Slippers', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'bags-leather-goods';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'womens-handbags', 'Women''s Handbags & Totes', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'bags-leather-goods';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'travel-luggage', 'Luggage & Travel Trolleys', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'bags-leather-goods';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'mens-briefcases-wallets', 'Men''s Briefcases & Wallets', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'jewelry-watches';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'luxury-watches', 'Luxury Chronographs & Watches', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'jewelry-watches';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'gold-diamond-jewelry', 'Gold & Diamond Fine Jewelry', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'jewelry-watches';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'traditional-coral-beads', 'Traditional Coral Beads', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'flagship-smartphones', 'Flagship Smartphones', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'mid-range-budget-smartphones', 'Mid-Range Smartphones', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ipads-tablets', 'Tablets & iPads', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'smartwatches-fitness', 'Smartwatches & Trackers', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-appliances';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'refrigerators-freezers', 'Refrigerators & Chest Freezers', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-appliances';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'air-conditioners', 'Air Conditioners & Inverters', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-appliances';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'washing-machines', 'Washing Machines & Dryers', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-appliances';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'kitchen-cookers-ovens', 'Gas Cookers & Built-in Ovens', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'computers-laptops';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'business-laptops', 'Business & Ultrabooks', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'computers-laptops';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'gaming-laptops', 'Gaming Laptops & Workstations', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'computers-laptops';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'desktop-workstations', 'All-in-One & Desktop PCs', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tvs-home-audio';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'smart-4k-oled-tvs', '4K Ultra HD & OLED Smart TVs', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tvs-home-audio';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'home-theater-soundbars', 'Soundbars & Surround Systems', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'video-gaming';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'playstation-consoles-games', 'PlayStation Consoles & Titles', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'video-gaming';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'xbox-consoles-games', 'Xbox Consoles & Titles', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phone-accessories';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'fast-chargers-cables', 'Fast Chargers & Heavy Cables', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phone-accessories';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'heavy-power-banks', 'High-Capacity Power Banks', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phone-accessories';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'airpods-earbuds', 'Wireless Earbuds & Headsets', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'computer-accessories';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'monitors-displays', 'Monitors & Displays', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'computer-accessories';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'external-storage-ssds', 'External SSDs & Hard Drives', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'computer-accessories';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'networking-routers-switches', 'Wi-Fi Routers & 5G Modems', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'living-room-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'luxury-sofa-sets', 'Luxury Sofa Sets & Sectionals', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'living-room-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'tv-media-consoles', 'TV Consoles & Media Walls', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'living-room-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'center-coffee-tables', 'Center & Coffee Tables', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'bedroom-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'orthopaedic-mattresses', 'Orthopaedic Mattresses', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'bedroom-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'luxury-royal-beds', 'Royal & Upholstered Beds', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'bedroom-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'wardrobes-closets', 'Fitted Wardrobes & Closets', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'office-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ergonomic-executive-chairs', 'Ergonomic Executive Chairs', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'office-furniture';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'executive-office-desks', 'Executive Desks & Workstations', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-lighting';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'crystal-chandeliers', 'Crystal Chandeliers', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-lighting';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'led-cove-downlights', 'LED Cove Lights & Downlights', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'home-lighting';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'solar-floodlights', 'Solar Street & Flood Lights', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cars-vehicles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'suvs-crossovers', 'SUVs & Crossovers', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cars-vehicles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'sedans-hatchbacks', 'Sedans & Hatchbacks', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cars-vehicles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'commercial-trucks-buses', 'Commercial Buses & Heavy Trucks', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'auto-parts-spares';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'engine-transmission-parts', 'Engine & Gearbox Parts', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'auto-parts-spares';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'brake-pads-suspension', 'Brake Pads & Suspension Struts', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'auto-parts-spares';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'car-batteries-fluids', 'Batteries, Engine Oils & Fluids', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'farm-machinery-tools';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'tractors-cultivators', 'Tractors & Tillage Implements', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'farm-machinery-tools';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'irrigation-solar-pumps', 'Solar Irrigation Water Pumps', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'agro-inputs-feeds';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'hybrid-crop-seeds', 'Hybrid Seeds & Seedlings', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'agro-inputs-feeds';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'livestock-poultry-feed', 'Livestock & Poultry Feed', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'generators-solar-power';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'heavy-diesel-generators', 'Heavy Diesel Generators', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'generators-solar-power';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'pure-sine-inverters', 'Pure Sine Wave Inverters', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'generators-solar-power';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'lithium-lifepo4-batteries', 'Lithium LiFePO4 Batteries', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'generators-solar-power';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'monocrystalline-solar-panels', 'Monocrystalline Solar Panels', 4, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'safety-ppe';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'steel-toe-safety-boots', 'Steel-Toe Safety Boots', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'safety-ppe';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'helmets-vests-harnesses', 'Helmets, Hi-Vis Vests & Harnesses', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'packaged-groceries';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'parboiled-rice-grains', 'Parboiled Rice & Grains', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'packaged-groceries';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'cooking-vegetable-oils', 'Pure Vegetable & Olive Oils', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'skincare-cosmetics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'dermatological-skincare', 'Dermatological Skincare & Serums', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'skincare-cosmetics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'arabian-perfumes-oud', 'Arabian Perfumes & Oud Oils', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'floor-wall-tiling', 'Floor & Wall Tiling Installation', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'marble-granite-laying', 'Marble & Granite Slab Laying', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'pool-outdoor-tiling', 'Swimming Pool & Exterior Tiling', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'interior-painting', 'Interior Silk & Matte Painting', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'exterior-weatherproofing', 'Exterior Facade Weatherproofing', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'stucco-decorative-paint', 'Stucco, Marble & Screeding Finishes', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'pop-ceilings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'suspended-pop-ceilings', 'Suspended POP Ceiling Design', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'pop-ceilings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'led-cove-ceilings', 'LED Cove Lighting Ceilings', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'residential-commercial-wiring', 'Residential & Commercial Wiring', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'panel-breaker-upgrades', 'Distribution Panel Upgrades', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'water-supply-piping', 'PPR Hot & Cold Supply Piping', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'sanitary-fixture-fitting', 'Water Closet & Fixture Fitting', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'carpentry-woodwork';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'kitchen-cabinet-fabrication', 'Modular Kitchen Cabinets', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'carpentry-woodwork';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'fitted-wardrobes', 'Fitted Master Wardrobes', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'welding-metal-fabrication';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'security-gates-railings', 'Security Gates & Balustrades', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'welding-metal-fabrication';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'structural-steel-trusses', 'Structural Trusses & Carports', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'solar-inverter-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'solar-rooftop-installation', 'Turnkey Rooftop Solar Installation', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'solar-inverter-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'inverter-battery-maintenance', 'Inverter & Battery Servicing', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'borehole-water-treatment';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'borehole-drilling', 'Commercial & Domestic Drilling', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'borehole-water-treatment';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'submersible-pump-treatment', 'Submersible Pumps & Filtration', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cctv-security-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ip-cctv-surveillance', 'IP CCTV & Remote Surveillance', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cctv-security-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'electric-fence-intercom', 'Electric Fencing & Video Intercoms', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'ac-refrigeration-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'split-ac-installation', 'Split AC Installation & Piping', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'ac-refrigeration-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ac-gas-leak-maintenance', 'Gas Recharging & Chiller Repair', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'generator-repair-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'diesel-generator-servicing', 'Heavy Diesel Routine Maintenance', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'generator-repair-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'ats-panel-automation', 'Automatic Transfer Switch (ATS) Setup', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'residential-interiors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'turnkey-interior-styling', 'Turnkey Residential Interior Styling', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'residential-interiors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'commercial-office-fitout', 'Commercial Office Space Fitout', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tailoring-fashion-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'bespoke-agbada-senator', 'Bespoke Senator & Agbada Tailoring', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tailoring-fashion-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'bridal-evening-wear', 'Bridal Gowns & Reception Tailoring', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'event-planning-catering';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'full-wedding-planning', 'Full-Service Wedding Coordination', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'event-planning-catering';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'party-event-catering', 'Corporate & Party Catering', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'auto-mechanic-diagnostics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'computerized-auto-diagnostics', 'Computerized Engine Diagnostics', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'auto-mechanic-diagnostics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'engine-gearbox-overhaul', 'Engine & Gearbox Complete Overhaul', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cleaning-fumigation-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'post-construction-cleaning', 'Post-Construction Deep Cleaning', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cleaning-fumigation-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'pest-control-fumigation', 'Pest Extermination & Fumigation', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'makeup-beauty-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'bridal-event-makeup', 'Bridal & Studio Glam Makeup', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'makeup-beauty-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'traditional-gele-styling', 'Traditional Gele & Hair Styling', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'logistics-dispatch-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'intracity-express-dispatch', 'Intra-City Express Dispatch Delivery', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'logistics-dispatch-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'interstate-freight-haulage', 'Inter-State Heavy Freight Haulage', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'architectural-structural-design';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, '3d-architectural-plans', '3D Architectural Plans & Visuals', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'architectural-structural-design';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.subcategories (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'structural-engineering-drawings', 'Structural & MEP Drawings', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'royal-carrara-collection', 'Royal Carrara Marble Collection', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'spanish-travertine-line', 'Spanish Travertine Series', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'monolithic-porcelain-slabs', 'Monolithic Slabs Architecture Series', 3, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'turkish-fortress-armored', 'Turkish Fortress Armored Series', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'architectural-pivot-suite', 'Architectural Minimalist Pivot Line', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'executive-matte-black', 'Executive Matte Black Bath Suite', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'champagne-gold-luxury', 'Champagne Gold Waterfall Line', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'royal-velvet-silk-collection', 'Royal Velvet Silk Series', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'armorshield-weatherguard-facade', 'ArmorShield Weatherguard Facade Line', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'senator-monarch-collection', 'Monarch Bespoke Senator Line', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'vlisco-heritage-wax', 'Vlisco Heritage Wax Line', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'shoes';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'handcrafted-oxford-heritage', 'Handcrafted Heritage Footwear Line', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'iphone-flagship-line', 'Apple iPhone Flagship Ecosystem', 1, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.catalogue_families (category_id, slug, name, sort_order, is_active)
    VALUES (v_cat_id, 'galaxy-ultra-line', 'Samsung Galaxy Ultra Series', 2, true)
    ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name, sort_order = EXCLUDED.sort_order, is_active = true;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'tile_size', 'Tile Dimensions', 'select', ARRAY['30 x 30 cm', '40 x 40 cm', '30 x 60 cm', '60 x 60 cm', '60 x 120 cm', '80 x 80 cm', '120 x 240 cm'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'tile_material', 'Material', 'select', ARRAY['Glazed Porcelain', 'Full Body Porcelain', 'Ceramic', 'Granite Slabs', 'Natural Marble', 'Vitrified Pavers'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'surface_finish', 'Surface Finish', 'select', ARRAY['Polished High Gloss', 'Honed Matte', 'Sugar Lappato', 'Textured Anti-Slip (R11)', 'Satin Silk'], NULL, false, true, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'thickness_mm', 'Thickness', 'measurement', NULL, 'mm', false, true, true, 4)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'pieces_per_box', 'Pieces Per Box', 'number', NULL, NULL, false, true, true, 5)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiles';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'edge_type', 'Edge Type', 'select', ARRAY['Rectified (Laser Cut)', 'Pressed / Cushion Edge'], NULL, false, false, true, 6)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'door_width', 'Door Width', 'select', ARRAY['3 ft (900mm)', '3.5 ft (1050mm)', '4 ft (1200mm)', '4.5 ft (1350mm)', '5 ft Double Leaf (1500mm)'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'core_material', 'Core Material', 'select', ARRAY['Armored Galvanized Steel', 'Solid Teak Wood', 'Hardwood Core', 'WPC Composite', 'Engineered Honeycomb'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'locking_system', 'Security Lock System', 'select', ARRAY['Single Lock (4 points)', 'Multi-Point Security (12-16 points)', 'Smart Biometric Digital Lock'], NULL, false, true, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'doors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'opening_direction', 'Opening Direction', 'select', ARRAY['Left Inward', 'Right Inward', 'Left Outward', 'Right Outward'], NULL, false, false, true, 4)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'mounting_type', 'Mounting Style', 'select', ARRAY['Wall-Hung (Concealed Cistern)', 'Floor-Mounted Close-Coupled', 'Countertop Vessel', 'Under-Mount'], NULL, false, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'flush_mechanism', 'Flush Mechanism', 'select', ARRAY['Tornado Dual Flush (3L/6L)', 'Siphonic Jet Flush', 'Touchless Sensor Automatic'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'sanitary-ware';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'fixture_finish', 'Color / Finish', 'select', ARRAY['Alpine White Ceramic', 'Matte Black', 'Brushed Gold', 'Gunmetal Grey', 'Polished Chrome'], NULL, false, true, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'container_size', 'Volume / Size', 'select', ARRAY['4 Litres (1 Gallon)', '20 Litres (1 Drum)', '200 Litres Industrial'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'sheen_level', 'Sheen Level', 'select', ARRAY['Dead Matt', 'Eggshell / Satin', 'Soft Silk', 'High Gloss'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'paints';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'washability_grade', 'Washability Grade', 'select', ARRAY['Class 1 High Scrub Resistant', 'Class 2 Wipeable', 'Standard Economy'], NULL, false, false, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'strength_grade', 'Strength Grade', 'select', ARRAY['32.5N General Purpose', '42.5N Structural Grade', '42.5R Rapid Hardening', '52.5N Heavy Civil'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'cement';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'bag_weight_kg', 'Bag Weight', 'measurement', NULL, 'kg', true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'windows';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'glazing_type', 'Glass Specification', 'select', ARRAY['Single Clear Glass (5mm)', 'Double Glazed Acoustic (5+9A+5mm)', 'Reflective Bronze Tinted', 'Laminated Security Glass'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'windows';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'profile_finish', 'Aluminium Powder Coating', 'select', ARRAY['Matte Black', 'Pure White', 'Bronze', 'Wood Grain Transfer'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'clothing_size', 'Size', 'select', ARRAY['S', 'M', 'L', 'XL', '2XL', '3XL', 'Custom Tailored Fit'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'mens-clothing';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'fabric_material', 'Fabric Material', 'select', ARRAY['100% Egyptian Cotton', 'Super 150s Wool', 'Irish Linen', 'Brocade / Damask'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'cut_length_yards', 'Cut Length', 'select', ARRAY['4 Yards', '5 Yards', '6 Yards Full Piece', '12 Yards Double Piece'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'fabrics';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'fabric_grade', 'Textile Origin / Quality', 'select', ARRAY['Original Dutch Wax (Hollandais)', 'Swiss Voile Lace', 'Austrian Brocade', 'Heavy George'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'storage_capacity', 'Storage Capacity', 'select', ARRAY['64 GB', '128 GB', '256 GB', '512 GB', '1 TB'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'ram_size', 'RAM Size', 'select', ARRAY['4 GB', '6 GB', '8 GB', '12 GB', '16 GB'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'phones';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'network_connectivity', 'Network', 'select', ARRAY['5G Ready', '4G LTE'], NULL, false, true, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'tiling_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per square meter (sqm)', 'Per room', 'Per whole project', 'Daily rate artisan labor'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'tile_materials_handled', 'Tile Materials Handled', 'multiselect', ARRAY['Glazed Porcelain', 'Full Body Porcelain', 'Ceramic', 'Granite Slabs', 'Natural Marble', 'Glass Mosaic', 'Vitrified Pavers'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'substrate_prep_included', 'Substrate Preparation Included', 'multiselect', ARRAY['Floor Screeding / Leveling', 'Waterproof Membrane Application', 'Old Tile Chipping & Disposal', 'Laser Level Alignment'], NULL, false, true, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tiling-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'workmanship_warranty', 'Workmanship Warranty', 'select', ARRAY['None', '3 Months Guarantee', '6 Months Guarantee', '1 Year Workmanship Warranty', '2+ Years'], NULL, false, true, true, 4)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'painting_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per square meter (sqm)', 'Per room', 'Per 2-bedroom flat', 'Per 3-bedroom flat', 'Per duplex facade', 'Daily rate'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'paint_types_handled', 'Paint Types Handled', 'multiselect', ARRAY['Silk / Satin', 'Dead Matt Emulsion', 'Textured Paint', 'Stucco / Marble Plaster', 'Gloss Enamel', 'Epoxy Resin'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'materials_supply_contract', 'Supply Contract Model', 'select', ARRAY['Labour Only (Client supplies paint)', 'Turnkey (Artisan supplies all paint & primer)'], NULL, false, true, true, 3)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'painting-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'durability_guarantee', 'Durability Guarantee', 'select', ARRAY['1 Year Durability Guarantee', '3 Years Facade Guarantee', '5+ Years Commercial Guarantee'], NULL, false, true, true, 4)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'pop-ceilings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'pop_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per square meter (sqm)', 'Per room', 'Per duplex / full house'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'pop-ceilings';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'pop_styles_offered', 'Styles Offered', 'multiselect', ARRAY['Suspended Flat POP', 'Multi-Level Cove Lighting Design', 'Cornice & Medallion Moldings', '3D Wall Panel Integration'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'electrical_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per conduit point', 'Per whole duplex / house', 'Daily artisan rate', 'Per service callout'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'electrical-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'certifications_held', 'Standards & Warranty', 'select', ARRAY['Licensed Electrical Contractor', 'Certified Wireman', 'Standard 1-Year Workmanship Warranty'], NULL, false, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'plumbing_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per piping point', 'Per bathroom suite installation', 'Per whole house plumbing', 'Daily rate'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'plumbing-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'systems_handled', 'Piping Systems Handled', 'multiselect', ARRAY['PPR Heat Fusion Piping', 'PVC Drainage & Venting', 'Underground Sewage & Soakaway', 'Water Pump & Pressure Tank Setup'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'solar-inverter-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'solar_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per kVA installation', 'Per solar panel installed', 'Turnkey complete package', 'System audit / maintenance fee'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'solar-inverter-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'battery_chemistries_supported', 'Battery Chemistries Supported', 'multiselect', ARRAY['Lithium Iron Phosphate (LiFePO4)', 'Tubular Deep Cycle Gel', 'AGM Lead Acid'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'residential-interiors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'interior_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per consultation session', 'Per room 3D design', 'Per square meter turnkey execution', 'Full project lump-sum'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'residential-interiors';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'scope_deliverables', 'Deliverables Included', 'multiselect', ARRAY['3D Photorealistic Renders', 'Material & Furniture Specification Schedule', 'Onsite Contractor Supervision', 'Full Turnkey Procurement & Styling'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tailoring-fashion-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'tailoring_pricing_unit', 'Pricing Unit', 'select', ARRAY['Per garment outfit', 'Per 2-piece native set', 'Per 3-piece agbada set', 'Per bridal dress'], NULL, true, true, true, 1)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

  SELECT id INTO v_cat_id FROM public.categories WHERE slug = 'tailoring-fashion-services';
  IF v_cat_id IS NOT NULL THEN
    INSERT INTO public.attribute_definitions (category_id, key, label, data_type, options, unit, is_required, is_filterable, is_active, sort_order)
    VALUES (v_cat_id, 'turnaround_time', 'Standard Delivery Time', 'select', ARRAY['24-48 Hours Express', '3-5 Working Days', '1-2 Weeks Standard', '3+ Weeks Couture / Bridal'], NULL, true, true, true, 2)
    ON CONFLICT (category_id, key) DO UPDATE
    SET label = EXCLUDED.label, data_type = EXCLUDED.data_type, options = EXCLUDED.options, unit = EXCLUDED.unit, is_required = EXCLUDED.is_required, is_filterable = EXCLUDED.is_filterable, is_active = true, sort_order = EXCLUDED.sort_order;
  END IF;

END $$;
