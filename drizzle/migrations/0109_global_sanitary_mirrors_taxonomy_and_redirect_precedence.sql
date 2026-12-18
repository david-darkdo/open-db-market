-- 0109_global_sanitary_mirrors_taxonomy_and_redirect_precedence.sql
-- Purpose:
-- 1. Add missing global Sanitary Ware & Bathrooms taxonomy:
--      - Subcategory: Bathroom & Vanity Mirrors (bathroom-vanity-mirrors)
--      - Family: Toilet Seats & Smart Bidet Seats (toilet-seats-bidet-seats)
--      - Family: Bathroom & LED Vanity Mirrors (bathroom-led-vanity-mirrors)
-- 2. Safely repair existing Sanitary Ware catalogue_families with unambiguous missing subcategory_id links
--    and restrict category-level Flush Mechanism fallback strictly to Toilets & Smart Closets.
-- 3. Establish family-scoped global specifications (<= 6 per family per Zitro's Six-Specification Rule)
--    supporting decimal measurements with units (cm), materials, finishes, installation types,
--    smart features, condition, and warranty — without location-hardcoded options.
-- 4. Fix resolve_public_url_lifecycle so registered seo_url_redirects (e.g., 301 replacement URLs)
--    take precedence over superseded draft/archived/rejected product or service slugs.

DO $$
DECLARE
  v_cat_sanitary uuid := '70db7f5e-f0eb-4599-a790-135c63ea69b5'; -- Sanitary Ware & Bathrooms
  v_sub_toilets  uuid := '73cf7ccb-e405-47cd-ad9a-8347683d810e'; -- Toilets & Smart Closets
  v_sub_basins   uuid := '91c6e0d0-2544-475f-b831-289ee3bdb1a5'; -- Wash Basins & Vanities
  v_sub_showers  uuid := '02c97ed3-e877-4f7c-9780-bea5aa782ba7'; -- Rain Showers & Mixers
  v_sub_sinks    uuid := '7589dcdd-7eea-4869-8af9-9e90d5813104'; -- Kitchen Sinks & Faucets
  v_sub_mirrors  uuid;

  v_fam_seats        uuid;
  v_fam_mirrors      uuid;
  v_fam_wc           uuid := 'a357e752-e5b1-4744-8798-35ff21dba8d3'; -- One-Piece & Two-Piece Water Closets
  v_fam_wall_hung    uuid := 'd69a2ca4-840b-4c49-bec1-0651357f753c'; -- Wall-Hung Toilets & Concealed Cisterns
  v_fam_basin_ct     uuid := '9204b709-1469-466e-bb1f-ca0570cd6304'; -- Countertop & Pedestal Wash Basins
  v_fam_basin_wall   uuid := 'b99bc438-eed4-4404-9fb4-8872e24d2a76'; -- Wall-Mounted Wash Basins
  v_fam_shower_mix   uuid := 'e4d9afb4-84df-46ac-83eb-cb3b06e9c68f'; -- Exposed & Concealed Shower Mixers
  v_fam_shower_col   uuid := '14c9a0c2-30f5-45ea-aaf4-1270c7d38028'; -- Thermostatic & Rain Shower Columns
  v_fam_sink_single  uuid := '23e98b32-a11b-43f9-a54b-78bb6138eade'; -- Single Bowl Sink
  v_fam_sink_double  uuid := 'd96ffa4a-71bc-4c01-9803-13290a613189'; -- Double Bowl Sink
  v_fam_sink_triple  uuid := '136a8c62-1dfd-4445-bae6-25224635f8a5'; -- Triple Bowl Sink
  v_fam_sink_smart   uuid := 'c0a19c3f-8edc-4455-8cb3-6680f64c44b7'; -- Smart Sink
  v_fam_mixers_acc   uuid := 'e6c5d314-3b8c-4be7-a673-96173e9a5603'; -- Basin Mixers, Taps & Bathroom Accessories
  v_fam_matte_black  uuid := '18923a2d-a140-4462-bbd8-59a68519bf53'; -- Executive Matte Black Bath Suite
  v_fam_champ_gold   uuid := 'ad7de968-8634-4ae1-8f56-852ab5c37168'; -- Champagne Gold Waterfall Line
BEGIN
  -- 1. Create genuinely missing Bathroom & Vanity Mirrors subcategory under Sanitary Ware & Bathrooms
  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, 'Bathroom & Vanity Mirrors', 'bathroom-vanity-mirrors', 7, true)
  ON CONFLICT (category_id, slug) DO UPDATE
    SET name = EXCLUDED.name,
        is_active = true
  RETURNING id INTO v_sub_mirrors;

  -- 2. Create genuinely missing families under their proper subcategories
  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_toilets, 'Toilet Seats & Smart Bidet Seats', 'toilet-seats-bidet-seats', 12, true)
  ON CONFLICT (category_id, slug) DO UPDATE
    SET subcategory_id = EXCLUDED.subcategory_id,
        name = EXCLUDED.name,
        is_active = true
  RETURNING id INTO v_fam_seats;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active)
  VALUES (v_cat_sanitary, v_sub_mirrors, 'Bathroom & LED Vanity Mirrors', 'bathroom-led-vanity-mirrors', 13, true)
  ON CONFLICT (category_id, slug) DO UPDATE
    SET subcategory_id = EXCLUDED.subcategory_id,
        name = EXCLUDED.name,
        is_active = true
  RETURNING id INTO v_fam_mirrors;

  -- 3. Repair unambiguous NULL subcategory_id links on existing Sanitary Ware families
  UPDATE public.catalogue_families SET subcategory_id = v_sub_toilets WHERE id = v_fam_wc AND subcategory_id IS NULL;
  UPDATE public.catalogue_families SET subcategory_id = v_sub_toilets WHERE id = v_fam_wall_hung AND subcategory_id IS NULL;
  UPDATE public.catalogue_families SET subcategory_id = v_sub_basins  WHERE id = v_fam_basin_ct AND subcategory_id IS NULL;
  UPDATE public.catalogue_families SET subcategory_id = v_sub_showers WHERE id = v_fam_shower_col AND subcategory_id IS NULL;

  -- 4. Seed clean family-scoped global specifications (up to 6 specs per family)
  -- Preserves existing category-level attribute_definitions rows so published_listing_integrity remains intact.
  INSERT INTO public.attribute_definitions
    (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, min_value, max_value, sort_order, is_active, help_text)
  VALUES
    -- A. Toilet Seats & Smart Bidet Seats (6 specs)
    (v_cat_sanitary, v_sub_toilets, v_fam_seats, 'seat_type', 'Seat Type', 'select', NULL, true, true, true,
      ARRAY['Standard Soft-Close Seat', 'Heavy-Duty Solid Seat', 'Manual Bidet Toilet Seat', 'Electric Smart Bidet Seat', 'Elongated Seat Cover', 'Round-Front Seat Cover'], NULL, NULL, 1, true, 'Distinguishes standalone manual covers from smart bidet seats.'),
    (v_cat_sanitary, v_sub_toilets, v_fam_seats, 'seat_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['UF (Urea-Formaldehyde)', 'PP (Polypropylene)', 'ABS Thermoplastic', 'Duroplast', 'Wood / Resin Composite', 'Other'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_seats, 'seat_shape_fit', 'Bowl Shape & Fit', 'select', NULL, false, true, true,
      ARRAY['Universal U-Shape', 'D-Shape', 'V-Shape', 'Elongated Oval', 'Round', 'Square'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_seats, 'seat_smart_features', 'Comfort & Smart Features', 'multiselect', NULL, false, true, true,
      ARRAY['Soft-Close Lid & Hinges', 'Quick-Release Hinges', 'Heated Seat', 'Warm Water Bidet Wash', 'Auto Open & Close Lid', 'Warm Air Dryer', 'LED Night Light', 'Remote / Side Control'], NULL, NULL, 4, true, 'Select only verified features present on the seat.'),
    (v_cat_sanitary, v_sub_toilets, v_fam_seats, 'seat_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 25, 60, 5, true, 'External seat width in cm (decimals allowed, e.g. 36.5).'),
    (v_cat_sanitary, v_sub_toilets, v_fam_seats, 'seat_length_cm', 'Length', 'measurement', 'cm', false, false, false,
      NULL, 30, 70, 6, true, 'Front-to-hinge length in cm (decimals allowed, e.g. 46.8).'),

    -- B. One-Piece & Two-Piece Water Closets (6 specs)
    (v_cat_sanitary, v_sub_toilets, v_fam_wc, 'wc_configuration', 'Toilet Configuration', 'select', NULL, true, true, true,
      ARRAY['One-Piece Water Closet', 'Two-Piece Close-Coupled', 'Back-to-Wall Floor-Standing', 'Smart Integrated Bidet Toilet'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wc, 'wc_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Vitreous China Ceramic', 'Porcelain', 'Ceramic with Nano-Glaze'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wc, 'wc_flush_system', 'Flush Mechanism', 'select', NULL, false, true, true,
      ARRAY['Dual Flush (3L/6L)', 'Tornado / Vortex Siphonic', 'Washdown Flush', 'Touchless Sensor Automatic'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wc, 'wc_rough_in_cm', 'Rough-In Distance', 'measurement', 'cm', false, false, false,
      NULL, 10, 50, 4, true, 'Outlet center distance from wall in cm (e.g. 25, 30.5).'),
    (v_cat_sanitary, v_sub_toilets, v_fam_wc, 'wc_finish_colour', 'Colour & Finish', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 5, true, 'e.g. Gloss White, Matte Black, Black & Gold'),
    (v_cat_sanitary, v_sub_toilets, v_fam_wc, 'wc_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- C. Wall-Hung Toilets & Concealed Cisterns (6 specs)
    (v_cat_sanitary, v_sub_toilets, v_fam_wall_hung, 'wh_suite_type', 'Product Type', 'select', NULL, true, true, true,
      ARRAY['Wall-Hung Toilet Bowl', 'Wall-Hung Bowl + Concealed Cistern', 'Smart Wall-Hung Toilet', 'Concealed Cistern & Frame Only', 'Flush Plate / Actuator'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wall_hung, 'wh_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Vitreous China Ceramic', 'Rimless Porcelain', 'Steel Frame & HDPE Tank'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wall_hung, 'wh_flush_system', 'Flush System', 'select', NULL, false, true, false,
      ARRAY['Rimless Dual Flush', 'Pneumatic Concealed Flush', 'Sensor Automatic Flush'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wall_hung, 'wh_projection_cm', 'Bowl Projection (Depth)', 'measurement', 'cm', false, false, false,
      NULL, 35, 80, 4, true, 'Distance extending from finished wall in cm.'),
    (v_cat_sanitary, v_sub_toilets, v_fam_wall_hung, 'wh_finish_colour', 'Colour & Finish', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_toilets, v_fam_wall_hung, 'wh_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- D. Countertop & Pedestal Wash Basins (6 specs)
    (v_cat_sanitary, v_sub_basins, v_fam_basin_ct, 'basin_installation', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Countertop / Vessel', 'Freestanding Pedestal', 'Monolithic Floor-Standing', 'Under-Mount', 'Semi-Recessed'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_ct, 'basin_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Ceramic / Porcelain', 'Tempered Glass', 'Natural Marble / Stone', 'Resin Stone / Solid Surface', 'Stainless Steel'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_ct, 'basin_shape', 'Basin Shape', 'select', NULL, false, true, true,
      ARRAY['Round', 'Oval', 'Square', 'Rectangular', 'Asymmetric / Art'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_ct, 'basin_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 20, 150, 4, true, 'Width in cm (decimals supported, e.g. 40, 48.5).'),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_ct, 'basin_depth_cm', 'Front-to-Back Depth', 'measurement', 'cm', false, false, false,
      NULL, 20, 100, 5, true, 'Depth in cm (decimals supported).'),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_ct, 'basin_finish_colour', 'Colour & Finish', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 6, true, 'e.g. Alpine White, Matte Black, Dual-Tone'),

    -- E. Wall-Mounted Wash Basins (6 specs)
    (v_cat_sanitary, v_sub_basins, v_fam_basin_wall, 'wall_basin_style', 'Basin Style', 'select', NULL, true, true, true,
      ARRAY['Wall-Hung Rectangular Basin', 'Wall-Hung Corner Basin', 'Integrated Vanity Basin', 'Cloakroom Compact Basin', 'Trough Basin'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_wall, 'wall_basin_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Ceramic / Porcelain', 'Sintered Stone / Marble', 'Stainless Steel', 'Solid Surface Resin'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_wall, 'wall_basin_tap_holes', 'Tap Hole Configuration', 'select', NULL, false, true, false,
      ARRAY['Single Tap Hole', 'No Tap Hole (Wall Mixer)', 'Three Tap Holes', 'Faucet Included'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_wall, 'wall_basin_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 20, 180, 4, true, 'Width in cm (decimals allowed).'),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_wall, 'wall_basin_depth_cm', 'Projection (Depth)', 'measurement', 'cm', false, false, false,
      NULL, 15, 80, 5, true, 'Projection from wall in cm.'),
    (v_cat_sanitary, v_sub_basins, v_fam_basin_wall, 'wall_basin_finish_colour', 'Colour & Finish', 'text', NULL, false, false, true,
      NULL, NULL, NULL, 6, true, NULL),

    -- F. Kitchen Sinks: Single Bowl Sink (6 specs)
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_single, 'ssink_installation', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Top-Mount / Drop-In', 'Under-Mount', 'Flush-Mount', 'Apron-Front / Farmhouse', 'Freestanding Workstation'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_single, 'ssink_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'SUS 201 Stainless Steel', 'Granite / Quartz Composite', 'Nano-Coated Steel', 'Ceramic Fireclay'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_single, 'ssink_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Brushed Satin Stainless', 'Matte Black Nano', 'Gunmetal Grey Nano', 'Brushed Gold', 'White Ceramic / Quartz', 'Honeycomb Embossed'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_single, 'ssink_length_cm', 'Overall Length', 'measurement', 'cm', false, false, false,
      NULL, 30, 150, 4, true, 'Outer length in cm (e.g. 68, 75.5).'),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_single, 'ssink_width_cm', 'Front-to-Back Width', 'measurement', 'cm', false, false, false,
      NULL, 25, 100, 5, true, 'Outer width in cm (e.g. 45, 46.5).'),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_single, 'ssink_depth_cm', 'Bowl Depth', 'measurement', 'cm', false, false, false,
      NULL, 12, 45, 6, true, 'Internal bowl depth in cm (e.g. 21.5).'),

    -- G. Kitchen Sinks: Double Bowl Sink (6 specs)
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_double, 'dsink_installation', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Top-Mount / Drop-In', 'Under-Mount', 'Flush-Mount', 'Apron-Front / Farmhouse', 'Freestanding Workstation'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_double, 'dsink_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'SUS 201 Stainless Steel', 'Granite / Quartz Composite', 'Nano-Coated Steel', 'Ceramic Fireclay'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_double, 'dsink_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Brushed Satin Stainless', 'Matte Black Nano', 'Gunmetal Grey Nano', 'Brushed Gold', 'White Ceramic / Quartz', 'Honeycomb Embossed'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_double, 'dsink_length_cm', 'Overall Length', 'measurement', 'cm', false, false, false,
      NULL, 50, 180, 4, true, 'Outer length in cm (e.g. 82, 116.5).'),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_double, 'dsink_width_cm', 'Front-to-Back Width', 'measurement', 'cm', false, false, false,
      NULL, 25, 100, 5, true, 'Outer width in cm.'),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_double, 'dsink_depth_cm', 'Bowl Depth', 'measurement', 'cm', false, false, false,
      NULL, 12, 45, 6, true, 'Bowl depth in cm.'),

    -- H. Kitchen Sinks: Triple Bowl Sink (6 specs)
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_triple, 'tsink_installation', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Top-Mount / Drop-In', 'Under-Mount', 'Flush-Mount', 'Apron-Front / Farmhouse'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_triple, 'tsink_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'SUS 201 Stainless Steel', 'Granite / Quartz Composite', 'Nano-Coated Steel'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_triple, 'tsink_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Brushed Satin Stainless', 'Matte Black Nano', 'Gunmetal Grey Nano', 'Brushed Gold', 'Honeycomb Embossed'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_triple, 'tsink_length_cm', 'Overall Length', 'measurement', 'cm', false, false, false,
      NULL, 70, 200, 4, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_triple, 'tsink_width_cm', 'Front-to-Back Width', 'measurement', 'cm', false, false, false,
      NULL, 30, 100, 5, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_triple, 'tsink_depth_cm', 'Bowl Depth', 'measurement', 'cm', false, false, false,
      NULL, 12, 45, 6, true, NULL),

    -- I. Kitchen Sinks: Smart Sink (6 specs)
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_smart, 'smsink_installation', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Top-Mount / Drop-In', 'Under-Mount', 'Flush-Mount', 'Freestanding Workstation'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_smart, 'smsink_material', 'Material', 'select', NULL, true, true, true,
      ARRAY['SUS 304 Stainless Steel', 'Nano-Coated HoneyComb Steel', 'SUS 201 Stainless Steel', 'Granite / Quartz Composite'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_smart, 'smsink_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Gunmetal Grey Nano', 'Matte Black Nano', 'Brushed Satin Stainless', 'Brushed Gold', 'Honeycomb Embossed'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_smart, 'smsink_length_cm', 'Overall Length', 'measurement', 'cm', false, false, false,
      NULL, 50, 150, 4, true, 'Outer length in cm (e.g. 75, 80.5).'),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_smart, 'smsink_width_cm', 'Front-to-Back Width', 'measurement', 'cm', false, false, false,
      NULL, 30, 80, 5, true, 'Outer width in cm (e.g. 46).'),
    (v_cat_sanitary, v_sub_sinks, v_fam_sink_smart, 'smsink_smart_features', 'Smart & Digital Features', 'multiselect', NULL, false, true, true,
      ARRAY['Waterfall Pull-Out Spray', 'LED Digital Temperature Display', 'Cup Rinser / Glass Washer', 'Rotary Drain Control', 'Rain Curtain Mode', 'Filtered Water Tap'], NULL, NULL, 6, true, 'Select only features visible or verified on this sink.'),

    -- J. Exposed & Concealed Shower Mixers (6 specs)
    (v_cat_sanitary, v_sub_showers, v_fam_shower_mix, 'mixer_install_type', 'Installation Type', 'select', NULL, true, true, true,
      ARRAY['Exposed Wall-Mounted Mixer', 'Concealed In-Wall Valve & Trim', 'Thermostatic Concealed Mixer', 'Digital / Push-Button Mixer', 'Single-Lever Bath & Shower Mixer'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_mix, 'mixer_material', 'Body Material', 'select', NULL, true, true, true,
      ARRAY['Solid Brass', 'SUS 304 Stainless Steel', 'Brass & ABS Trim', 'Zinc Alloy'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_mix, 'mixer_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Matte Black', 'Brushed Gold', 'Polished Chrome', 'Gunmetal Grey', 'Brushed Nickel', 'Rose Gold'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_mix, 'mixer_control', 'Temperature & Control', 'select', NULL, false, true, true,
      ARRAY['Hot & Cold Dual Control', 'Thermostatic Anti-Scald', 'Digital LED Temperature Readout', 'Single-Lever Ceramic Cartridge'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_mix, 'mixer_functions', 'Water Outlets / Functions', 'select', NULL, false, true, false,
      ARRAY['1-Way Mixer Valve', '2-Way (Overhead + Handset)', '3-Way (Rain + Handset + Spout)', '4-Way (Piano Keys + Bidet)'], NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_mix, 'mixer_warranty', 'Warranty', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 6, true, 'Optional verified manufacturer warranty (e.g. 2 years).'),

    -- K. Thermostatic & Rain Shower Columns (6 specs)
    (v_cat_sanitary, v_sub_showers, v_fam_shower_col, 'scol_system_type', 'Shower System Type', 'select', NULL, true, true, true,
      ARRAY['Thermostatic Rain Shower Column', 'Piano-Key Digital Shower Set', 'Exposed Hot & Cold Rain Column', 'Concealed Ceiling Rain System', 'Sensor / Smart LED Shower Panel'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_col, 'scol_material', 'Body Material', 'select', NULL, false, true, true,
      ARRAY['Solid Brass', 'SUS 304 Stainless Steel', 'Aerospace Aluminium', 'Brass & Tempered Glass Shelf'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_col, 'scol_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Matte Black', 'Gunmetal Grey', 'Brushed Gold', 'Polished Chrome', 'White & Chrome', 'Brushed Nickel'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_col, 'scol_head_size_cm', 'Overhead Rain Head Size', 'measurement', 'cm', false, false, false,
      NULL, 15, 80, 4, true, 'Rain shower head span in cm (e.g. 25, 30.5).'),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_col, 'scol_functions', 'Spray & Outlet Functions', 'multiselect', NULL, false, true, true,
      ARRAY['Overhead Rain Shower', 'Waterfall Mode', '3-Mode Hand Shower', 'Tub Spout', 'Bidet / Hygiene Sprayer', 'LED Temperature Display'], NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, v_sub_showers, v_fam_shower_col, 'scol_warranty', 'Warranty', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 6, true, NULL),

    -- L. Bathroom & LED Vanity Mirrors (6 specs)
    (v_cat_sanitary, v_sub_mirrors, v_fam_mirrors, 'mirror_type', 'Mirror Type', 'select', NULL, true, true, true,
      ARRAY['LED Touch Smart Mirror', 'LED Mirror Cabinet', 'Framed Wall Vanity Mirror', 'Frameless Beveled Mirror', 'Anti-Fog Demister Mirror', 'Bluetooth Smart Bathroom Mirror'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, v_sub_mirrors, v_fam_mirrors, 'mirror_shape', 'Mirror Shape', 'select', NULL, true, true, true,
      ARRAY['Rectangular', 'Round / Circular', 'Oval / Pill', 'Arch', 'Irregular / Organic'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, v_sub_mirrors, v_fam_mirrors, 'mirror_features', 'Lighting & Smart Features', 'multiselect', NULL, false, true, true,
      ARRAY['Front-Lit LED', 'Backlit Halo LED', '3-Colour Dimmable Touch', 'Built-In Anti-Fog Defogger', 'Digital Clock & Temp Display', 'Magnifying Inset', 'Motion / Hand-Wave Sensor', 'No Electrical Lighting'], NULL, NULL, 3, true, 'Select only verified lighting or sensor features.'),
    (v_cat_sanitary, v_sub_mirrors, v_fam_mirrors, 'mirror_frame_material', 'Frame / Glass Construction', 'select', NULL, false, true, true,
      ARRAY['Frameless HD Copper-Free Glass', 'Anodized Aluminium Frame', 'Stainless Steel Frame', 'PVC / Moisture-Resistant Polymer', 'Solid Wood / Engineered Wood'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, v_sub_mirrors, v_fam_mirrors, 'mirror_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 20, 250, 5, true, 'Mirror width in cm (decimals allowed, e.g. 60.5).'),
    (v_cat_sanitary, v_sub_mirrors, v_fam_mirrors, 'mirror_height_cm', 'Height', 'measurement', 'cm', false, false, false,
      NULL, 20, 250, 6, true, 'Mirror height in cm (decimals allowed, e.g. 80.5).'),

    -- M. Basin Mixers, Taps & Bathroom Accessories (6 specs, cross-subcategory)
    (v_cat_sanitary, NULL, v_fam_mixers_acc, 'mixacc_item_type', 'Fixture / Accessory Type', 'select', NULL, true, true, true,
      ARRAY['Basin Mixer Tap', 'Wall-Mounted Spout & Valve', '6-Piece Bathroom Accessory Set', 'Towel Bar / Robe Hook Set', 'Soap Dispenser & Holder', 'Angle Valve / Pop-Up Drain'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, NULL, v_fam_mixers_acc, 'mixacc_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Solid Brass', 'SUS 304 Stainless Steel', 'Zinc Alloy', 'Ceramic & Brass', 'ABS / Polymer'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, NULL, v_fam_mixers_acc, 'mixacc_finish', 'Finish & Colour', 'select', NULL, false, true, true,
      ARRAY['Matte Black', 'Brushed Gold', 'Polished Chrome', 'Gunmetal Grey', 'Brushed Nickel', 'White & Gold'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, NULL, v_fam_mixers_acc, 'mixacc_mounting', 'Mounting / Installation', 'select', NULL, false, true, false,
      ARRAY['Deck-Mounted (Single Hole)', 'Wall-Mounted', 'Screw-Mounted Hardware', 'Freestanding'], NULL, NULL, 4, true, NULL),
    (v_cat_sanitary, NULL, v_fam_mixers_acc, 'mixacc_warranty', 'Warranty', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, NULL, v_fam_mixers_acc, 'mixacc_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL),

    -- N. Executive Matte Black Bath Suite (6 specs, cross-subcategory)
    (v_cat_sanitary, NULL, v_fam_matte_black, 'matte_fixture_type', 'Fixture Type', 'select', NULL, true, true, true,
      ARRAY['Countertop Vessel Basin', 'Toilet / Smart Closet', 'Shower Column / Mixer', 'Basin Faucet / Accessory', 'Complete Matte Black Bath Suite'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, NULL, v_fam_matte_black, 'matte_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Ceramic / Porcelain', 'Solid Brass', 'SUS 304 Stainless Steel', 'Sintered Stone'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, NULL, v_fam_matte_black, 'matte_finish', 'Finish', 'select', NULL, false, true, true,
      ARRAY['Matte Black', 'Dual-Tone Matte Black & White', 'Matte Black & Brushed Gold'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, NULL, v_fam_matte_black, 'matte_width_cm', 'Width', 'measurement', 'cm', false, false, false,
      NULL, 10, 200, 4, true, 'Width in cm (decimals allowed).'),
    (v_cat_sanitary, NULL, v_fam_matte_black, 'matte_depth_cm', 'Depth / Length', 'measurement', 'cm', false, false, false,
      NULL, 10, 200, 5, true, 'Depth or length in cm (decimals allowed).'),
    (v_cat_sanitary, NULL, v_fam_matte_black, 'matte_warranty', 'Warranty', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 6, true, NULL),

    -- O. Champagne Gold Waterfall Line (6 specs, cross-subcategory)
    (v_cat_sanitary, NULL, v_fam_champ_gold, 'cgold_fixture_type', 'Fixture Type', 'select', NULL, true, true, true,
      ARRAY['Basin / Vessel Waterfall Faucet', 'Shower Column / Mixer', 'Sink Waterfall Faucet', 'Bathroom Accessory Set'], NULL, NULL, 1, true, NULL),
    (v_cat_sanitary, NULL, v_fam_champ_gold, 'cgold_material', 'Material', 'select', NULL, false, true, true,
      ARRAY['Solid Brass', 'SUS 304 Stainless Steel', 'Ceramic & Brass'], NULL, NULL, 2, true, NULL),
    (v_cat_sanitary, NULL, v_fam_champ_gold, 'cgold_finish', 'Finish', 'select', NULL, false, true, true,
      ARRAY['Champagne Gold', 'Brushed Gold', 'Gold & Matte Black'], NULL, NULL, 3, true, NULL),
    (v_cat_sanitary, NULL, v_fam_champ_gold, 'cgold_height_cm', 'Height / Reach', 'measurement', 'cm', false, false, false,
      NULL, 5, 180, 4, true, 'Height or reach in cm (decimals allowed).'),
    (v_cat_sanitary, NULL, v_fam_champ_gold, 'cgold_warranty', 'Warranty', 'text', NULL, false, false, false,
      NULL, NULL, NULL, 5, true, NULL),
    (v_cat_sanitary, NULL, v_fam_champ_gold, 'cgold_condition', 'Product Condition', 'select', NULL, false, true, false,
      ARRAY['Brand new', 'Refurbished', 'Used'], NULL, NULL, 6, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
END $$;

-- 5. Fix resolve_public_url_lifecycle so seo_url_redirects wins over non-published listing/service slugs
CREATE OR REPLACE FUNCTION public.resolve_public_url_lifecycle(p_entity_type text, p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_type text := lower(coalesce(p_entity_type, ''));
  v_slug text := lower(btrim(coalesce(p_slug, '')));
  v_path text;
  v_rec RECORD;
  v_redir RECORD;
  v_entitlement integer := 0;
  v_inv_count integer := 0;
BEGIN
  IF v_slug = '' THEN
    RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
  END IF;

  IF v_type = 'product' THEN
    v_path := '/p/' || v_slug;
    SELECT
      l.id, l.slug, l.title, l.status::text AS item_status, l.quota_paused_at, l.quota_pause_reason, l.published_at,
      s.id AS seller_id, s.status::text AS seller_status,
      sf.slug AS seller_slug, sf.display_name AS seller_name,
      c.slug AS category_slug, c.name AS category_name,
      sub.slug AS subcategory_slug, sub.name AS subcategory_name,
      (SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1) AS primary_path
    INTO v_rec
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    WHERE lower(l.slug) = v_slug
    LIMIT 1;

    IF FOUND THEN
      v_entitlement := coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_listings'), 0);
      IF v_rec.item_status = 'published' AND v_rec.quota_paused_at IS NULL AND v_rec.seller_status = 'active' AND v_entitlement > 0 THEN
        RETURN jsonb_build_object('outcome', 'active', 'http_status', 200, 'indexable', true, 'robots', 'index, follow', 'entity_id', v_rec.id, 'canonical_path', '/p/' || v_rec.slug);
      ELSIF v_rec.item_status = 'published' THEN
        RETURN jsonb_build_object(
          'outcome', 'temporarily_unavailable',
          'http_status', 200,
          'indexable', false,
          'robots', 'noindex, follow',
          'reason', coalesce(v_rec.quota_pause_reason, CASE WHEN v_rec.seller_status <> 'active' THEN 'seller_inactive' ELSE 'plan_quota_exceeded' END),
          'canonical_path', '/p/' || v_rec.slug,
          'entity', jsonb_build_object(
            'id', v_rec.id,
            'slug', v_rec.slug,
            'title', v_rec.title,
            'primary_path', v_rec.primary_path,
            'category_slug', v_rec.category_slug,
            'category_name', v_rec.category_name,
            'subcategory_slug', v_rec.subcategory_slug,
            'subcategory_name', v_rec.subcategory_name,
            'seller_slug', v_rec.seller_slug,
            'seller_name', v_rec.seller_name
          )
        );
      ELSE
        -- Superseded draft / archived / rejected rows must NOT shadow explicit replacement redirects
        SELECT * INTO v_redir FROM public.seo_url_redirects r WHERE r.old_path = v_path LIMIT 1;
        IF FOUND THEN
          RETURN jsonb_build_object(
            'outcome', CASE WHEN v_redir.http_status IN (301, 302) THEN 'redirect' ELSE 'gone' END,
            'http_status', v_redir.http_status,
            'indexable', false,
            'robots', 'noindex, follow',
            'target_path', v_redir.target_path,
            'reason', v_redir.reason,
            'entity', jsonb_build_object(
              'title', coalesce(v_redir.entity_title, v_rec.title),
              'category_slug', coalesce(v_redir.category_slug, v_rec.category_slug),
              'subcategory_slug', coalesce(v_redir.subcategory_slug, v_rec.subcategory_slug),
              'seller_slug', coalesce(v_redir.seller_slug, v_rec.seller_slug)
            )
          );
        END IF;

        IF v_rec.item_status IN ('archived', 'rejected') AND v_rec.published_at IS NOT NULL THEN
          RETURN jsonb_build_object(
            'outcome', 'gone',
            'http_status', 410,
            'indexable', false,
            'robots', 'noindex, follow',
            'reason', CASE WHEN v_rec.item_status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
            'entity', jsonb_build_object(
              'id', v_rec.id, 'slug', v_rec.slug, 'title', v_rec.title,
              'category_slug', v_rec.category_slug, 'category_name', v_rec.category_name,
              'subcategory_slug', v_rec.subcategory_slug, 'subcategory_name', v_rec.subcategory_name,
              'seller_slug', v_rec.seller_slug, 'seller_name', v_rec.seller_name
            )
          );
        END IF;

        RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
      END IF;
    END IF;

  ELSIF v_type = 'service' THEN
    v_path := '/service/' || v_slug;
    SELECT
      sv.id, sv.slug, sv.title, sv.status::text AS item_status, sv.quota_paused_at, sv.quota_pause_reason, sv.published_at,
      s.id AS seller_id, s.status::text AS seller_status,
      sf.slug AS seller_slug, sf.display_name AS seller_name,
      c.slug AS category_slug, c.name AS category_name,
      sub.slug AS subcategory_slug, sub.name AS subcategory_name,
      (SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id WHERE sm.service_id = sv.id ORDER BY sm.position ASC LIMIT 1) AS primary_path
    INTO v_rec
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    WHERE lower(sv.slug) = v_slug
    LIMIT 1;

    IF FOUND THEN
      v_entitlement := coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_services'), 0);
      IF v_rec.item_status = 'published' AND v_rec.quota_paused_at IS NULL AND v_rec.seller_status = 'active' AND v_entitlement > 0 THEN
        RETURN jsonb_build_object('outcome', 'active', 'http_status', 200, 'indexable', true, 'robots', 'index, follow', 'entity_id', v_rec.id, 'canonical_path', '/service/' || v_rec.slug);
      ELSIF v_rec.item_status = 'published' THEN
        RETURN jsonb_build_object(
          'outcome', 'temporarily_unavailable',
          'http_status', 200,
          'indexable', false,
          'robots', 'noindex, follow',
          'reason', coalesce(v_rec.quota_pause_reason, 'plan_quota_exceeded'),
          'canonical_path', '/service/' || v_rec.slug,
          'entity', jsonb_build_object(
            'id', v_rec.id, 'slug', v_rec.slug, 'title', v_rec.title, 'primary_path', v_rec.primary_path,
            'category_slug', v_rec.category_slug, 'category_name', v_rec.category_name,
            'subcategory_slug', v_rec.subcategory_slug, 'subcategory_name', v_rec.subcategory_name,
            'seller_slug', v_rec.seller_slug, 'seller_name', v_rec.seller_name
          )
        );
      ELSE
        SELECT * INTO v_redir FROM public.seo_url_redirects r WHERE r.old_path = v_path LIMIT 1;
        IF FOUND THEN
          RETURN jsonb_build_object(
            'outcome', CASE WHEN v_redir.http_status IN (301, 302) THEN 'redirect' ELSE 'gone' END,
            'http_status', v_redir.http_status,
            'indexable', false,
            'robots', 'noindex, follow',
            'target_path', v_redir.target_path,
            'reason', v_redir.reason,
            'entity', jsonb_build_object(
              'title', coalesce(v_redir.entity_title, v_rec.title),
              'category_slug', coalesce(v_redir.category_slug, v_rec.category_slug),
              'subcategory_slug', coalesce(v_redir.subcategory_slug, v_rec.subcategory_slug),
              'seller_slug', coalesce(v_redir.seller_slug, v_rec.seller_slug)
            )
          );
        END IF;

        IF v_rec.item_status IN ('archived', 'rejected') AND v_rec.published_at IS NOT NULL THEN
          RETURN jsonb_build_object(
            'outcome', 'gone',
            'http_status', 410,
            'indexable', false,
            'robots', 'noindex, follow',
            'reason', CASE WHEN v_rec.item_status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
            'entity', jsonb_build_object(
              'id', v_rec.id, 'slug', v_rec.slug, 'title', v_rec.title,
              'category_slug', v_rec.category_slug, 'category_name', v_rec.category_name,
              'subcategory_slug', v_rec.subcategory_slug, 'subcategory_name', v_rec.subcategory_name,
              'seller_slug', v_rec.seller_slug, 'seller_name', v_rec.seller_name
            )
          );
        END IF;

        RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
      END IF;
    END IF;

  ELSIF v_type = 'showroom' THEN
    v_path := '/s/' || v_slug;
    SELECT sf.id, sf.slug, sf.display_name, s.id AS seller_id, s.status::text AS seller_status
    INTO v_rec
    FROM public.storefronts sf
    JOIN public.sellers s ON s.id = sf.seller_id
    WHERE lower(sf.slug) = v_slug
    LIMIT 1;

    IF FOUND THEN
      v_entitlement := greatest(
        coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_listings'), 0),
        coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_services'), 0)
      );
      SELECT (
        (SELECT count(*) FROM public.listings l WHERE l.seller_id = v_rec.seller_id AND l.status = 'published' AND l.quota_paused_at IS NULL) +
        (SELECT count(*) FROM public.services sv WHERE sv.seller_id = v_rec.seller_id AND sv.status = 'published' AND sv.quota_paused_at IS NULL)
      )::int INTO v_inv_count;

      RETURN jsonb_build_object(
        'outcome', CASE WHEN v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0 THEN 'active' ELSE 'inactive_or_empty' END,
        'http_status', 200,
        'indexable', (v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0),
        'robots', CASE WHEN v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0 THEN 'index, follow' ELSE 'noindex, follow' END,
        'eligible_inventory_count', v_inv_count,
        'effective_entitlement', v_entitlement,
        'seller_status', v_rec.seller_status,
        'canonical_path', '/s/' || v_rec.slug
      );
    END IF;
  END IF;

  -- Check historical redirect/gone registry (and legacy storefront_slug_redirects)
  SELECT * INTO v_redir
  FROM public.seo_url_redirects r
  WHERE r.old_path = v_path
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'outcome', CASE WHEN v_redir.http_status IN (301, 302) THEN 'redirect' ELSE 'gone' END,
      'http_status', v_redir.http_status,
      'indexable', false,
      'robots', 'noindex, follow',
      'target_path', v_redir.target_path,
      'reason', v_redir.reason,
      'entity', jsonb_build_object(
        'title', v_redir.entity_title,
        'category_slug', v_redir.category_slug,
        'subcategory_slug', v_redir.subcategory_slug,
        'seller_slug', v_redir.seller_slug
      )
    );
  END IF;

  IF v_type = 'showroom' THEN
    SELECT '/s/' || sf.slug AS target_path INTO v_redir
    FROM public.storefront_slug_redirects sr
    JOIN public.storefronts sf ON sf.seller_id = sr.seller_id
    WHERE lower(sr.old_slug) = v_slug
    LIMIT 1;

    IF FOUND AND v_redir.target_path IS NOT NULL THEN
      RETURN jsonb_build_object(
        'outcome', 'redirect',
        'http_status', 301,
        'indexable', false,
        'robots', 'noindex, follow',
        'target_path', v_redir.target_path,
        'reason', 'storefront_slug_renamed'
      );
    END IF;
  END IF;

  RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
END;
$function$;
