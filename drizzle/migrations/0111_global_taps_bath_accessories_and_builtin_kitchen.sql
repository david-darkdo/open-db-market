-- 0111_global_taps_bath_accessories_and_builtin_kitchen.sql
-- Purpose:
-- 1. Add missing global families under Sanitary Ware & Bathrooms:
--      - Basin Mixers & Concealed Taps (under Wash Basins & Vanities)
--      - Bathtub Fillers & Bath Mixers (under Rain Showers & Mixers)
--      - Kitchen Faucets & Sink Dispensers (under Kitchen Sinks & Faucets)
--      - Bidet Sprayers & Shattaf Valves (under Bathroom Accessories Sets)
--      - Towel Rails, Paper Holders & Bath Hardware (under Bathroom Accessories Sets)
-- 2. Add global Building Materials category Built-In Kitchen Appliances & Cabinet Hardware
--    with 4 subcategories, 4 families, and 6 global family-scoped specs each.

DO $$
DECLARE
  v_niche_bm        uuid := '4ed459f9-2fd1-422c-87e5-6a6df0abee3b'; -- Building Materials
  v_cat_sanitary    uuid := '70db7f5e-f0eb-4599-a790-135c63ea69b5'; -- Sanitary Ware & Bathrooms
  v_sub_basins      uuid := '91c6e0d0-2544-475f-b831-289ee3bdb1a5'; -- Wash Basins & Vanities
  v_sub_showers     uuid := '02c97ed3-e877-4f7c-9780-bea5aa782ba7'; -- Rain Showers & Mixers
  v_sub_sinks       uuid := '7589dcdd-7eea-4869-8af9-9e90d5813104'; -- Kitchen Sinks & Faucets
  v_sub_bacc        uuid := '7fba0ff4-a055-4da3-903e-29a25264a39b'; -- Bathroom Accessories Sets

  v_fam_basin_taps  uuid;
  v_fam_bath_mixers uuid;
  v_fam_kfaucets    uuid;
  v_fam_shattaf     uuid;
  v_fam_bath_hw     uuid;

  v_cat_kitchen_app uuid;
  v_sub_hobs        uuid;
  v_sub_ovens       uuid;
  v_sub_hoods       uuid;
  v_sub_cabfit      uuid;
  v_fam_hobs        uuid;
  v_fam_ovens       uuid;
  v_fam_hoods       uuid;
  v_fam_cabfit      uuid;
BEGIN
  -- 1. Sanitary Ware missing global families
  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_basins, 'Basin Mixers & Concealed Taps', 'basin-mixers-concealed-taps', 14, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_basin_taps;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_showers, 'Bathtub Fillers & Bath Mixers', 'bathtub-fillers-bath-mixers', 15, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_bath_mixers;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_sinks, 'Kitchen Faucets & Sink Dispensers', 'kitchen-faucets-sink-dispensers', 16, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_kfaucets;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_bacc, 'Bidet Sprayers & Shattaf Valves', 'bidet-sprayers-shattaf', 17, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_shattaf;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_bacc, 'Towel Rails, Paper Holders & Bath Hardware', 'bath-hardware-accessories', 18, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_bath_hw;

  -- Specs for the 5 Sanitary Ware families (<= 6 per family)
  INSERT INTO public.attribute_definitions
    (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, min_value, max_value, sort_order, is_active, help_text)
  VALUES
    -- Basin Mixers & Concealed Taps (6)
    (v_cat_sanitary, v_sub_basins, v_fam_basin_taps, 'btap_install_type', 'Mounting Type', 'select', NULL, true, true, true,
      ARRAY['Deck-Mounted Single Hole', 'Deck-Mounted High Rise', 'Concealed Wall-Mounted', 'Sensor Automatic', 'Single Cold Tap'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_taps, 'btap_material', 'Body Material', 'select', NULL, true, true, true,
      ARRAY['Solid Brass', 'SUS 304 Stainless Steel', 'Brass & Tempered Glass', 'Zinc Alloy'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_taps, 'btap_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Polished Chrome', 'Matte Black', 'Brushed Nickel', 'Brushed Gold', 'Gunmetal Grey', 'White & Gold'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_taps, 'btap_control_type', 'Water Control', 'select', NULL, false, true, false,
      ARRAY['Hot & Cold Single Lever', 'Dual-Control Knobs', 'Cold Water Only', 'Touchless Infrared Sensor'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_taps, 'btap_spout_style', 'Spout Design', 'select', NULL, false, true, false,
      ARRAY['Straight / Angled Spout', 'Curved Swivel Neck', 'Waterfall Spout', 'Pull-Out Spray'], NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_taps, 'btap_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Bathtub Fillers & Bath Mixers (6)
    (v_cat_sanitary, v_sub_showers, v_fam_bath_mixers, 'bmix_install_type', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Floor-Standing Freestanding Filler', 'Wall-Mounted Bath Mixer', 'Deck-Mounted Bathtub Mixer', 'Thermostatic Bath & Shower Mixer'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_bath_mixers, 'bmix_material', 'Body Material', 'select', NULL, true, true, true,
      ARRAY['Solid Brass', 'SUS 304 Stainless Steel', 'Stainless Steel & Brass'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_bath_mixers, 'bmix_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Polished Chrome', 'Matte Black', 'Brushed Gold', 'Gunmetal Grey', 'Brushed Nickel'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_bath_mixers, 'bmix_control', 'Temperature Control', 'select', NULL, false, true, false,
      ARRAY['Single-Lever Hot & Cold', 'Thermostatic Anti-Scald', 'Dual Knob / Crosshead', 'Piano-Key Diverter'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_bath_mixers, 'bmix_outlets', 'Outlets Included', 'select', NULL, false, true, false,
      ARRAY['Tub Spout + Hand Shower', 'Swivel Spout + Hand Shower', '3-Outlet Bath & Shower Set', 'Bath Spout Only'], NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_bath_mixers, 'bmix_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Kitchen Faucets & Sink Dispensers (6)
    (v_cat_sanitary, v_sub_sinks, v_fam_kfaucets, 'kfau_type', 'Product Type', 'select', NULL, true, true, true,
      ARRAY['Pull-Out Kitchen Mixer Tap', 'Spring / Pre-Rinse Kitchen Faucet', '360° Swivel Kitchen Mixer', 'Built-In Sink Soap Dispenser', 'Filtered Drinking Water Tap'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_kfaucets, 'kfau_material', 'Body Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'Solid Brass', 'Stainless Steel'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_kfaucets, 'kfau_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Brushed Stainless / Nickel', 'Matte Black', 'Polished Chrome', 'Brushed Gold', 'Gunmetal Grey', 'Chrome & Gold Duo'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_kfaucets, 'kfau_spray_features', 'Faucet Features', 'multiselect', NULL, false, true, true,
      ARRAY['Pull-Out Spray Head', '360° Swivel Spout', 'Dual Spray / Stream Mode', 'Hot & Cold Mixer', 'Chain / Spring Flex Hose', 'Under-Sink Refill Bottle'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_kfaucets, 'kfau_mounting', 'Mounting Style', 'select', NULL, false, true, false,
      ARRAY['Deck-Mounted Single Hole', 'Wall-Mounted'], NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_kfaucets, 'kfau_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Bidet Sprayers & Shattaf Valves (6)
    (v_cat_sanitary, v_sub_bacc, v_fam_shattaf, 'shattaf_type', 'Sprayer Type', 'select', NULL, true, true, true,
      ARRAY['Handheld Bidet Spray Kit', 'Dual-Outlet Angle Valve + Shattaf', 'Concealed Shattaf Mixer Set'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_shattaf, 'shattaf_material', 'Construction Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'Solid Brass', 'Brass & Stainless Steel', 'ABS Polymer'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_shattaf, 'shattaf_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Matte Black', 'Brushed Nickel', 'Polished Chrome', 'Brushed Gold', 'Gunmetal Grey', 'Gloss White'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_shattaf, 'shattaf_hose_length_m', 'Hose Length', 'measurement', 'm', false, false, false,
      NULL, 0.5, 3, 4, true, 'Hose length in metres (decimals allowed, e.g. 1.2).'),
    (v_cat_sanitary, v_sub_bacc, v_fam_shattaf, 'shattaf_control', 'Trigger & Valve', 'select', NULL, false, true, false,
      ARRAY['Spring Thumb Trigger + Wall Dock', 'Dual Control Valve + Trigger', 'Single Valve Stopcock'], NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_shattaf, 'shattaf_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Towel Rails, Paper Holders & Bath Hardware (6)
    (v_cat_sanitary, v_sub_bacc, v_fam_bath_hw, 'bacc_type', 'Accessory Type', 'select', NULL, true, true, true,
      ARRAY['Towel Bar / Rack / Ring', 'Toilet Paper / Tissue Holder', 'Wall Bathroom Shelf / Caddy', 'Toilet Brush Holder Set', 'Complete Multi-Piece Accessory Set', 'Concealed Cistern Frame / Tank'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_bath_hw, 'bacc_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'Space Aluminum', 'Solid Brass', 'Brass & Stainless Steel', 'Steel & HDPE Polymer'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_bath_hw, 'bacc_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Matte Black', 'Polished Chrome', 'Brushed Silver', 'Brushed Gold', 'Gunmetal Grey', 'White'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_bath_hw, 'bacc_mounting', 'Mounting Style', 'select', NULL, false, true, false,
      ARRAY['Wall-Mounted Screw Fixings', 'Concealed In-Wall', 'Freestanding / Floor'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, v_sub_bacc, v_fam_bath_hw, 'bacc_pieces', 'Tiers / Piece Count', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 5, true, 'e.g. 2-Tier, 7-Piece Set, 600mm rail'),
    (v_cat_sanitary, v_sub_bacc, v_fam_bath_hw, 'bacc_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;

  -- 2. New global Building Materials category: Built-In Kitchen Appliances & Cabinet Hardware
  SELECT id INTO v_cat_kitchen_app
  FROM public.categories
  WHERE niche_id = v_niche_bm AND slug = 'built-in-kitchen-appliances'
  LIMIT 1;

  IF v_cat_kitchen_app IS NULL THEN
    INSERT INTO public.categories (niche_id, name, slug, sort_order, is_active)
    VALUES (v_niche_bm, 'Built-In Kitchen Appliances & Cabinet Hardware', 'built-in-kitchen-appliances', 42, true)
    RETURNING id INTO v_cat_kitchen_app;
  ELSE
    UPDATE public.categories
    SET name = 'Built-In Kitchen Appliances & Cabinet Hardware', is_active = true
    WHERE id = v_cat_kitchen_app;
  END IF;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, 'Built-In Gas & Induction Hobs', 'built-in-hobs', 1, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_sub_hobs;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, 'Built-In Ovens & Microwaves', 'built-in-ovens-microwaves', 2, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_sub_ovens;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, 'Range Hoods & Kitchen Extractors', 'range-hoods-extractors', 3, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_sub_hoods;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, 'Kitchen Cabinet Fittings & Organisers', 'kitchen-cabinet-fittings', 4, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_sub_cabfit;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, v_sub_hobs, 'Built-In Gas & Electric Cooktops', 'built-in-gas-electric-cooktops', 1, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_hobs;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, v_sub_ovens, 'Built-In Ovens & Microwaves', 'built-in-ovens-microwaves', 2, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_ovens;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, v_sub_hoods, 'Chimney & Under-Cabinet Range Hoods', 'chimney-under-cabinet-range-hoods', 3, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_hoods;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_kitchen_app, v_sub_cabfit, 'Pull-Out Baskets & Cabinet Hardware', 'pull-out-baskets-cabinet-hardware', 4, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true
  RETURNING id INTO v_fam_cabfit;

  INSERT INTO public.attribute_definitions
    (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, min_value, max_value, sort_order, is_active, help_text)
  VALUES
    -- Built-In Hobs (6)
    (v_cat_kitchen_app, v_sub_hobs, v_fam_hobs, 'hob_fuel_type', 'Fuel / Power Type', 'select', NULL, true, true, true,
      ARRAY['Gas Hob', 'Dual-Fuel (Gas + Electric Hotplate)', 'Electric / Ceramic Hob', 'Induction Hob'], NULL, NULL, 1, true, NULL),
    (v_cat_kitchen_app, v_sub_hobs, v_fam_hobs, 'hob_burners_zones', 'Burners / Zones', 'text', NULL, false, true, true,
      NULL, NULL, NULL, 2, true, 'e.g. 4 Burners, 5 Burners, 3 Gas + 1 Electric'),
    (v_cat_kitchen_app, v_sub_hobs, v_fam_hobs, 'hob_surface_material', 'Surface & Pan Support', 'select', NULL, true, true, true,
      ARRAY['Tempered Glass & Cast Iron', 'Stainless Steel & Cast Iron', 'Ceramic Glass', 'Tempered Glass'], NULL, NULL, 3, true, NULL),
    (v_cat_kitchen_app, v_sub_hobs, v_fam_hobs, 'hob_colour_finish', 'Finish & Colour', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 4, true, NULL),
    (v_cat_kitchen_app, v_sub_hobs, v_fam_hobs, 'hob_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 25, 120, 5, true, 'Cooktop width in cm (decimals allowed).'),
    (v_cat_kitchen_app, v_sub_hobs, v_fam_hobs, 'hob_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Built-In Ovens & Microwaves (6)
    (v_cat_kitchen_app, v_sub_ovens, v_fam_ovens, 'oven_type', 'Appliance Type', 'select', NULL, true, true, true,
      ARRAY['Built-In Single Oven', 'Built-In Dual-Fuel Oven', 'Built-In Microwave Oven', 'Built-In Combi Steam / Grill Oven'], NULL, NULL, 1, true, NULL),
    (v_cat_kitchen_app, v_sub_ovens, v_fam_ovens, 'oven_power_fuel', 'Heating Source', 'select', NULL, true, true, true,
      ARRAY['Electric Convection', 'Gas & Electric Dual-Fuel', 'Microwave + Grill'], NULL, NULL, 2, true, NULL),
    (v_cat_kitchen_app, v_sub_ovens, v_fam_ovens, 'oven_capacity_liters', 'Cavity Volume', 'measurement', 'L', false, false, false,
      NULL, 15, 120, 3, true, 'Internal oven capacity in litres.'),
    (v_cat_kitchen_app, v_sub_ovens, v_fam_ovens, 'oven_finish', 'Front Finish', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 4, true, NULL),
    (v_cat_kitchen_app, v_sub_ovens, v_fam_ovens, 'oven_control_features', 'Door & Controls', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 5, true, NULL),
    (v_cat_kitchen_app, v_sub_ovens, v_fam_ovens, 'oven_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Range Hoods (6)
    (v_cat_kitchen_app, v_sub_hoods, v_fam_hoods, 'hood_style', 'Hood Style', 'select', NULL, true, true, true,
      ARRAY['Angled Tempered Glass Chimney Hood', 'T-Shape Chimney Range Hood', 'Slide-Out / Telescopic Under-Cabinet Hood', 'Island Range Hood'], NULL, NULL, 1, true, NULL),
    (v_cat_kitchen_app, v_sub_hoods, v_fam_hoods, 'hood_material', 'Body Material', 'select', NULL, true, true, true,
      ARRAY['Stainless Steel & Tempered Glass', 'Stainless Steel', 'Powder-Coated Steel & Glass'], NULL, NULL, 2, true, NULL),
    (v_cat_kitchen_app, v_sub_hoods, v_fam_hoods, 'hood_finish', 'Finish & Colour', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 3, true, NULL),
    (v_cat_kitchen_app, v_sub_hoods, v_fam_hoods, 'hood_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 50, 120, 4, true, 'Hood width in cm (e.g. 60, 90).'),
    (v_cat_kitchen_app, v_sub_hoods, v_fam_hoods, 'hood_features', 'Controls & Extraction', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 5, true, NULL),
    (v_cat_kitchen_app, v_sub_hoods, v_fam_hoods, 'hood_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- Pull-Out Baskets & Cabinet Hardware (6)
    (v_cat_kitchen_app, v_sub_cabfit, v_fam_cabfit, 'cab_fitting_type', 'Cabinet Fitting Type', 'select', NULL, true, true, true,
      ARRAY['Pull-Out Dish / Bottle Basket', 'Corner Carousel / Magic Corner', 'Tall Larder Pantry Unit', 'Drawer Cutlery Organizer Tray', 'Under-Sink / Waste Bin Pull-Out'], NULL, NULL, 1, true, NULL),
    (v_cat_kitchen_app, v_sub_cabfit, v_fam_cabfit, 'cab_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'Anodized Aluminum & Polymer', 'Powder-Coated Steel', 'Chrome-Plated Steel Wire'], NULL, NULL, 2, true, NULL),
    (v_cat_kitchen_app, v_sub_cabfit, v_fam_cabfit, 'cab_finish', 'Finish & Colour', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 3, true, NULL),
    (v_cat_kitchen_app, v_sub_cabfit, v_fam_cabfit, 'cab_cabinet_width_mm', 'Cabinet Width', 'measurement', 'mm', false, false, false,
      NULL, 150, 1200, 4, true, 'Target carcass width in mm (e.g. 400, 600, 900).'),
    (v_cat_kitchen_app, v_sub_cabfit, v_fam_cabfit, 'cab_mounting_motion', 'Runner / Mechanism', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 5, true, NULL),
    (v_cat_kitchen_app, v_sub_cabfit, v_fam_cabfit, 'cab_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
END $$;
