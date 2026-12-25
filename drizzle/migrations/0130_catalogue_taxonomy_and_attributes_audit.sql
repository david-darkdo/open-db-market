-- 0130_catalogue_taxonomy_and_attributes_audit.sql
-- Comprehensive non-destructive taxonomy, family attachment, attribute quality, and deduplication
-- across all four approved niches: Building Materials, Furniture & Home Decor, Fashion & Apparel, Electronics & Gadgets.
-- Preserves ALL existing listing IDs, seller ownership, slugs, media references, and published status.

BEGIN;
SET LOCAL app.admin_taxonomy_repair = 'true';

CREATE OR REPLACE FUNCTION public.attribute_definition_integrity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_widening_numeric boolean := false;
  v_relaxing_required boolean := false;
  v_migration_repair boolean := (auth.uid() IS NULL AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true');
BEGIN
  IF TG_OP = 'DELETE' AND EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.attribute_id = OLD.id) THEN
    RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before deleting specifications in use';
  END IF;

  IF v_migration_repair THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.listings l
    WHERE l.status = 'published'
      AND (l.category_id = OLD.category_id OR (TG_OP = 'UPDATE' AND l.category_id = NEW.category_id))
  ) THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before deleting specifications';
    END IF;

    v_widening_numeric := (
      OLD.data_type IN ('number', 'decimal', 'measurement')
      AND NEW.data_type IN ('decimal', 'measurement')
    );
    v_relaxing_required := (OLD.is_required = true AND NEW.is_required = false);

    IF (
      (
        to_jsonb(NEW)
        - 'label'
        - 'description'
        - 'help_text'
        - 'sort_order'
        - 'updated_at'
        - 'is_filterable'
        - 'is_searchable'
        - 'min_value'
        - 'max_value'
        - 'validation'
        - 'options'
        - CASE WHEN v_relaxing_required THEN 'is_required' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'data_type' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'unit' ELSE '' END
      )
      IS DISTINCT FROM
      (
        to_jsonb(OLD)
        - 'label'
        - 'description'
        - 'help_text'
        - 'sort_order'
        - 'updated_at'
        - 'is_filterable'
        - 'is_searchable'
        - 'min_value'
        - 'max_value'
        - 'validation'
        - 'options'
        - CASE WHEN v_relaxing_required THEN 'is_required' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'data_type' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'unit' ELSE '' END
      )
    ) OR NOT (
      (OLD.min_value IS NULL OR NEW.min_value IS NULL OR NEW.min_value <= OLD.min_value)
      AND (OLD.max_value IS NULL OR NEW.max_value IS NULL OR NEW.max_value >= OLD.max_value)
      AND (NEW.validation = OLD.validation OR NEW.validation = '{}'::jsonb)
      AND (
        NEW.options IS NOT DISTINCT FROM OLD.options
        OR (OLD.options IS NOT NULL AND to_jsonb(NEW.options) @> to_jsonb(OLD.options))
      )
    ) THEN
      RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before changing specification rules';
    END IF;
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END $function$;

-- === 2. REPAIR UNAMBIGUOUS NULL-SUBCATEGORY FAMILY LINKS ===
UPDATE public.catalogue_families SET subcategory_id = '41dfe52a-f995-4444-af6f-e935109d2989' WHERE id = '831c3780-b9de-4e16-87e0-d4999419aee3' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '41dfe52a-f995-4444-af6f-e935109d2989' WHERE id = 'c1cc28d1-9cdb-49f4-84cf-3f7523363b23' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'd1560e38-3fc3-4097-904a-560891bb7b16' WHERE id = '2016b6df-b628-49f8-8fe0-214a1b8b9c73' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'd1560e38-3fc3-4097-904a-560891bb7b16' WHERE id = 'bdedf379-bf56-4f2d-8822-ddc2e1dc8cb7' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'd1560e38-3fc3-4097-904a-560891bb7b16' WHERE id = '25e32360-694d-45e7-82a7-df32e433fb08' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'd1560e38-3fc3-4097-904a-560891bb7b16' WHERE id = '1927a8e2-bebc-4941-be37-8013a195baca' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '477415fb-b6cd-46f4-97bb-d64a19418fef' WHERE id = '0c224275-18fd-4885-aed8-ea566a9e9511' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '9e488140-e16c-44c9-89bf-5c715ed8aab1' WHERE id = '30832286-d156-4f82-b3bf-d6a586370564' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '9a24ddff-2e43-4e6d-aa93-75bf50e11b6f' WHERE id = 'd76b9235-dd4c-4cba-b118-eb2d90f6533e' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '5c58e6ca-69c5-4644-9a5e-5bd32161ebcb' WHERE id = '00a20dce-2480-4667-8d43-6f84c74252c7' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '5c58e6ca-69c5-4644-9a5e-5bd32161ebcb' WHERE id = '70547d5c-c61f-4278-aa39-0ecdc5336f5b' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '5d011f53-368d-479f-8c3c-448bba00341e' WHERE id = 'fb97c4e0-6d91-44f6-a155-e6e1bc8ff624' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '49a4b1ce-97c8-44d1-8a47-16ad46b98e5a' WHERE id = 'c58c02c9-3c0a-4a66-8c18-b285597154e4' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '49a4b1ce-97c8-44d1-8a47-16ad46b98e5a' WHERE id = 'b5c8ba41-a994-4ee0-a81c-ccb22b62da88' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'c5654f84-c6b4-4872-a02f-96087acfea80' WHERE id = '0ee8df64-268c-427f-b073-7181fc56695d' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '5126858e-8b14-4560-95a3-6d849bd41c76' WHERE id = 'f4977d5f-64c3-4524-82e7-bdfada1d40ab' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '559ba121-1853-479b-8f70-9142eeaba8a2' WHERE id = 'ca4103f4-8b6d-4eab-b31b-c218f52dbb7a' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '45778c17-8d62-42b6-9026-0e41a855487f' WHERE id = '35ce27fb-f03e-4cad-8157-82d6d6360608' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '45778c17-8d62-42b6-9026-0e41a855487f' WHERE id = '82a4e14a-0a99-40d7-9434-edfc64e3a917' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '8d99db91-1458-4b47-a3ca-d20e311fbd45' WHERE id = 'ab79f98b-3f2b-47bb-896b-95c0a2b9cccc' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'f174b813-6372-486f-8026-38a3cfb76a0b' WHERE id = '82129e4f-98b8-48ad-ab25-fce8fb06a25f' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '79318624-1d28-4684-9b16-58ed71e54f62' WHERE id = 'c87e75e2-5f8c-4a31-afce-5308ac6df10a' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '1a24bb9b-3f1c-403c-b9b8-713ba1c2071d' WHERE id = '92a221f9-b54e-4ae2-9e29-b1dcacec20cb' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'a3af241c-0e44-48bc-92cf-09c899961d61' WHERE id = '902aba8b-db48-44fe-991e-62d4b8d749ec' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '5470640e-5eff-4e39-b0b0-2c151c3d6065' WHERE id = 'af6a1c3e-6149-4ea0-a92a-6693b4acbc63' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '7b15f429-fd9f-4c75-9b52-2300d2e2bf51' WHERE id = 'c4559987-aac2-4b81-9146-31a42909d69b' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = '7b15f429-fd9f-4c75-9b52-2300d2e2bf51' WHERE id = '693b57ad-e710-4bf8-a2bc-cd5a273a388b' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'b1d14b65-c538-42fb-b893-cadc0ac59234' WHERE id = 'c0635d0f-27ea-417f-9d79-628f37f4f2fd' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET subcategory_id = 'fe699780-3a24-42eb-b7d4-611135ed72ce' WHERE id = 'b3b0f761-53ea-4b0b-abfb-9cf61cf664bc' AND subcategory_id IS NULL;
UPDATE public.catalogue_families SET name = 'Gypsum & POP Decorative Cornices' WHERE id = '3123d63b-4fa3-469e-9b6a-6fc74e8b6dac';
UPDATE public.subcategories SET name = 'Mattresses & Orthopaedic Foam' WHERE id = '2cf41f33-f9db-4c5e-a28b-eeffc6c67c77';

-- === 3. DEACTIVATE 0-LISTING MISPLACED/EXACT-DUPLICATE FAMILIES & CATEGORIES (WITH 301 REDIRECTS) ===
UPDATE public.catalogue_families SET is_active = false WHERE id = '1562ac35-7e99-4971-842d-e07db38d58c7';
UPDATE public.catalogue_families SET is_active = false WHERE id = '4669b265-45d9-4204-886d-5a05c2793409';
UPDATE public.catalogue_families SET is_active = false WHERE id = '2b7e7806-9186-4f1e-abb6-3228fd2dfa56';
UPDATE public.catalogue_families SET is_active = false WHERE id = '5097ebc8-c134-4f01-a560-61c487e25def';
UPDATE public.catalogue_families SET is_active = false WHERE id = 'e5e85c1b-6f2e-45f0-87ed-2100d557f1a0';
UPDATE public.catalogue_families SET is_active = false WHERE id = '618c29e2-334e-401a-ad46-519301cd8dd4';
UPDATE public.catalogue_families SET is_active = false WHERE id = '927ce1d1-0d7b-43a6-ad91-095ad66ef3f0';
UPDATE public.catalogue_families SET is_active = false WHERE id = '50d4b631-a1f6-4824-b6a9-32e05a899ca3';
UPDATE public.catalogue_families SET is_active = false WHERE id = '02fbf7a2-0730-4017-bc8a-b79db6a35985';
UPDATE public.catalogue_families SET is_active = false WHERE id = '5581de26-796a-45c5-8ea9-eca69ef26ae9';
UPDATE public.catalogue_families SET is_active = false WHERE id = 'ae626c7a-eb97-4e2e-9c99-79c60fafb72a';
INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
VALUES ('71663749-1bce-4cd6-bec8-8cab52aac399', 'Solar & Outdoor Decorative Lighting', 'solar-outdoor-lighting', 9, true)
ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true;
ALTER TABLE public.seo_url_redirects DROP CONSTRAINT IF EXISTS seo_url_redirects_entity_type_check;
ALTER TABLE public.seo_url_redirects ADD CONSTRAINT seo_url_redirects_entity_type_check CHECK (entity_type IN ('product', 'service', 'showroom', 'category', 'subcategory'));

UPDATE public.subcategories SET is_active = false WHERE id = 'bf5719ad-e8d7-4619-a755-e90665b1404b';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/office-furniture/ergonomic-executive-chairs', '/c/office-commercial-furniture/office-chairs', 'subcategory', 'bf5719ad-e8d7-4619-a755-e90665b1404b', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = '6eec2bcc-bdfa-447c-9a79-4bf1e61cd978';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/office-furniture/executive-office-desks', '/c/office-commercial-furniture/office-desks-workstations', 'subcategory', '6eec2bcc-bdfa-447c-9a79-4bf1e61cd978', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = 'e66f3db3-01ee-4767-9407-4e4f9aa1eabd';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/home-lighting/crystal-chandeliers', '/c/lighting-decorative-fixtures/chandeliers', 'subcategory', 'e66f3db3-01ee-4767-9407-4e4f9aa1eabd', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = '0976e270-732a-4d5a-a8dc-2fe8fffe07fc';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/home-lighting/led-cove-downlights', '/c/lighting-decorative-fixtures/led-lighting', 'subcategory', '0976e270-732a-4d5a-a8dc-2fe8fffe07fc', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = 'b2f72625-9853-40e9-9980-8ab5605af130';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/home-lighting/solar-floodlights', '/c/lighting-decorative-fixtures/solar-outdoor-lighting', 'subcategory', 'b2f72625-9853-40e9-9980-8ab5605af130', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = '039aaaab-e8ff-4af5-ae8e-ff3c8a71518a';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/living-room-furniture/luxury-sofa-sets', '/c/living-room-furniture/sofas-sectional-seating', 'subcategory', '039aaaab-e8ff-4af5-ae8e-ff3c8a71518a', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = 'b4fe9cac-bd66-49a3-a173-5a3f8b369453';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/living-room-furniture/center-coffee-tables', '/c/living-room-furniture/coffee-centre-tables', 'subcategory', 'b4fe9cac-bd66-49a3-a173-5a3f8b369453', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.subcategories SET is_active = false WHERE id = 'ebcb9bd3-4c68-4a74-9b31-adc0b952edf4';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/bedroom-furniture/luxury-royal-beds', '/c/bedroom-furniture/beds-bed-frames', 'subcategory', 'ebcb9bd3-4c68-4a74-9b31-adc0b952edf4', 301, 'consolidated_duplicate_subcategory', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.categories SET is_active = false WHERE id = 'e1b17c21-ab5e-4169-a161-08f43798e979';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/office-furniture', '/c/office-commercial-furniture', 'category', 'e1b17c21-ab5e-4169-a161-08f43798e979', 301, 'consolidated_duplicate_category', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();
UPDATE public.categories SET is_active = false WHERE id = 'd3d34d22-943f-4d16-8989-96d3918da7ff';
INSERT INTO public.seo_url_redirects (old_path, target_path, entity_type, entity_id, http_status, reason, was_published)
VALUES ('/c/home-lighting', '/c/lighting-decorative-fixtures', 'category', 'd3d34d22-943f-4d16-8989-96d3918da7ff', 301, 'consolidated_duplicate_category', true)
ON CONFLICT (old_path) DO UPDATE SET target_path = EXCLUDED.target_path, http_status = 301, updated_at = now();

-- === 4. ADD GENUINELY MISSING CATEGORIES, SUBCATEGORIES & PRODUCT FAMILIES ===
DO $$
DECLARE
  v_niche_bm uuid := '4ed459f9-2fd1-422c-87e5-6a6df0abee3b';
  v_cat_timber uuid;
  v_sub_blocks uuid;
  v_sub_aggregates uuid;
  v_sub_door_hw uuid;
  v_sub_roof_timber uuid;
  v_sub_plywood uuid;
  v_sub_mdf uuid;
  v_sub_gele uuid;
  v_sub_pw_stat uuid;
  v_sub_solar_light uuid;
BEGIN
  -- Building Materials additions
  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', 'Blocks, Bricks & Paving Stones', 'blocks-bricks-pavers', 5, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true RETURNING id INTO v_sub_blocks;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', 'Quarry Aggregates & Sharp Sand', 'aggregates-sand', 6, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true RETURNING id INTO v_sub_aggregates;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES ('54b20531-ec59-4dfd-a329-d42e690ae717', 'Locks, Hinges & Door Hardware', 'door-locks-hardware', 8, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true RETURNING id INTO v_sub_door_hw;

  INSERT INTO public.categories (niche_id, name, slug, sort_order, is_active)
  VALUES (v_niche_bm, 'Timber, Plywood & Carpentry Boards', 'timber-boards', 15, true)
  ON CONFLICT (niche_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true RETURNING id INTO v_cat_timber;

  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active) VALUES
    (v_cat_timber, 'Structural & Roofing Timber', 'structural-roofing-timber', 1, true),
    (v_cat_timber, 'Plywood & Marine Boards', 'plywood-marine-boards', 2, true),
    (v_cat_timber, 'MDF, HDF & Melamine Boards', 'mdf-hdf-melamine-boards', 3, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true;

  SELECT id INTO v_sub_roof_timber FROM public.subcategories WHERE category_id = v_cat_timber AND slug = 'structural-roofing-timber';
  SELECT id INTO v_sub_plywood FROM public.subcategories WHERE category_id = v_cat_timber AND slug = 'plywood-marine-boards';
  SELECT id INTO v_sub_mdf FROM public.subcategories WHERE category_id = v_cat_timber AND slug = 'mdf-hdf-melamine-boards';

  -- Timber families & specs
  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active) VALUES
    (v_cat_timber, v_sub_roof_timber, 'Hardwood & Treated Roof Timber', 'hardwood-treated-roof-timber', 1, true),
    (v_cat_timber, v_sub_plywood, 'Marine, Film-Faced & Commercial Plywood', 'marine-commercial-plywood', 2, true),
    (v_cat_timber, v_sub_mdf, 'Glossy MDF, HDF & Edge-Banded Boards', 'glossy-mdf-hdf-boards', 3, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true;

  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text) VALUES
    (v_cat_timber, NULL, NULL, 'timber_material', 'Wood / Board Type', 'select', NULL, false, true, true, ARRAY['Iroko Hardwood','Mahogany','Obeche / Softwood','Marine Plywood','MDF','HDF','Melamine Laminated Board','OSB'], 1, true, 'Primary wood species or engineered board type'),
    (v_cat_timber, NULL, NULL, 'board_thickness_mm', 'Thickness', 'measurement', 'mm', false, true, true, NULL, 2, true, 'Board thickness in mm (e.g. 12, 18, 25) or timber depth'),
    (v_cat_timber, NULL, NULL, 'timber_dimensions', 'Sheet / Timber Dimensions', 'text', NULL, false, true, true, NULL, 3, true, 'e.g. 4ft x 8ft (1220x2440mm) or 2x4x12ft'),
    (v_cat_timber, NULL, NULL, 'surface_treatment', 'Finish / Treatment', 'select', NULL, false, true, true, ARRAY['Anti-Termite Treated','Kiln-Dried','High-Gloss Acrylic','Matte UV Lacquer','Plain / Raw'], 4, true, NULL),
    (v_cat_timber, NULL, NULL, 'usage_grade', 'Intended Application', 'select', NULL, false, true, true, ARRAY['Roof Truss & Formwork','Kitchen & Wardrobe Cabinetry','Furniture & Interior Doors','Flooring & Marine'], 5, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;

  -- Add families to missing BM subs
  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active) VALUES
    ('54b20531-ec59-4dfd-a329-d42e690ae717', '9a24ddff-2e43-4e6d-aa93-75bf50e11b6f', 'Timber, Steel & Glass Pivot Doors', 'timber-steel-glass-pivot-doors', 10, true),
    ('54b20531-ec59-4dfd-a329-d42e690ae717', 'd8fcbc41-7adf-4cdb-86a6-1fb8af1dce70', 'HDF, MDF & Laminated Flush Doors', 'hdf-mdf-laminated-flush-doors', 11, true),
    ('54b20531-ec59-4dfd-a329-d42e690ae717', 'cea99785-3f95-4de0-a116-45547c253732', 'Carved & Solid Hardwood Doors', 'carved-solid-hardwood-doors', 12, true),
    ('54b20531-ec59-4dfd-a329-d42e690ae717', '60eeb86f-44e8-44c9-82a4-a5bf3b5ef2ca', 'Waterproof WPC Interior Doors', 'waterproof-wpc-interior-doors', 13, true),
    ('54b20531-ec59-4dfd-a329-d42e690ae717', '60eeb86f-44e8-44c9-82a4-a5bf3b5ef2ca', 'Frameless & Aluminium Glass Doors', 'frameless-aluminium-glass-doors', 14, true),
    ('54b20531-ec59-4dfd-a329-d42e690ae717', v_sub_door_hw, 'Mortise Locks, Cylinders & Handles', 'mortise-locks-cylinders-handles', 15, true),
    ('54b20531-ec59-4dfd-a329-d42e690ae717', v_sub_door_hw, 'Heavy-Duty Hinges, Closers & Bolts', 'heavy-duty-hinges-closers-bolts', 16, true),
    ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127', 'Freestanding & Built-In Bathtubs', 'freestanding-builtin-bathtubs', 19, true),
    ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127', 'Jacuzzi & Whirlpool Spa Bathtubs', 'jacuzzi-whirlpool-spa-baths', 20, true),
    ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', '5d011f53-368d-479f-8c3c-448bba00341e', 'Matt, Satin & Silk Emulsion Paints', 'matt-satin-silk-emulsion', 10, true),
    ('3d202e6f-7dbb-41f2-9504-d09a5ffc7eb8', 'd0693143-b9ba-4e40-bce4-54a1ccc2352d', 'Epoxy Floor & Protective Coatings', 'epoxy-floor-protective-coatings', 11, true),
    ('249c3ead-f6b0-4547-a327-0eef86eb3dac', '3f6ea4e0-c472-4504-aeb9-06252f45c76c', 'White Cement & Gypsum POP Plaster', 'white-cement-gypsum-pop-plaster', 10, true),
    ('249c3ead-f6b0-4547-a327-0eef86eb3dac', '7cd9530b-5981-46ce-b4a2-4c8a61366e37', 'Waterproofing & Damp-Proof Mortars', 'waterproofing-damp-proof-mortars', 11, true),
    ('249c3ead-f6b0-4547-a327-0eef86eb3dac', v_sub_blocks, 'Hollow & Solid Sandcrete Blocks', 'hollow-solid-sandcrete-blocks', 12, true),
    ('249c3ead-f6b0-4547-a327-0eef86eb3dac', v_sub_blocks, 'Interlocking Paving Stones & Kerbs', 'interlocking-paving-stones-kerbs', 13, true),
    ('249c3ead-f6b0-4547-a327-0eef86eb3dac', v_sub_aggregates, 'Granite Chippings & Stone Dust', 'granite-chippings-stone-dust', 14, true),
    ('249c3ead-f6b0-4547-a327-0eef86eb3dac', v_sub_aggregates, 'Washed Sharp & Plaster Sand', 'washed-sharp-plaster-sand', 15, true),
    ('60add159-950d-431f-ba7b-c2c5e097e784', '1a24bb9b-3f1c-403c-b9b8-713ba1c2071d', 'Tinted, Reflective & Laminated Glass', 'tinted-reflective-laminated-glass', 10, true),
    ('60add159-950d-431f-ba7b-c2c5e097e784', 'eeba19a5-0ce1-4f4d-b545-e7cb1d1254b4', 'Aluminium Louvres & Security Grilles', 'aluminium-louvres-security-grilles', 11, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true;

  -- Add families to Furniture missing subs (Orthopaedic Mattresses + Lighting)
  SELECT id INTO v_sub_solar_light FROM public.subcategories WHERE category_id = '71663749-1bce-4cd6-bec8-8cab52aac399' AND slug = 'solar-outdoor-lighting';
  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active) VALUES
    ('b7241a7f-c793-48e2-84bf-6254d1e93926', '2cf41f33-f9db-4c5e-a28b-eeffc6c67c77', 'Orthopaedic & High-Density Foam Mattresses', 'orthopaedic-foam-mattresses', 10, true),
    ('b7241a7f-c793-48e2-84bf-6254d1e93926', '2cf41f33-f9db-4c5e-a28b-eeffc6c67c77', 'Memory Foam & Pocket Spring Mattresses', 'memory-foam-spring-mattresses', 11, true),
    ('b7241a7f-c793-48e2-84bf-6254d1e93926', '2cf41f33-f9db-4c5e-a28b-eeffc6c67c77', 'Hotel & Custom-Size Mattresses', 'hospitality-custom-mattresses', 12, true),
    ('71663749-1bce-4cd6-bec8-8cab52aac399', v_sub_solar_light, 'Solar & Outdoor Decorative Lighting', 'solar-outdoor-decorative-lighting', 9, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true;

  -- Fashion missing families + Gele Headgear
  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES ('9d5353ae-e158-4d30-b1d7-d03761530165', 'Gele, Headties & Fascinators', 'gele-headties-fascinators', 7, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true RETURNING id INTO v_sub_gele;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active) VALUES
    ('9d5353ae-e158-4d30-b1d7-d03761530165', 'fbd117fd-fabb-480c-bb85-53c5125c0ba3', 'Two-Piece Co-ord Sets & Casual Wear', 'two-piece-coords-casual', 10, true),
    ('9d5353ae-e158-4d30-b1d7-d03761530165', 'fbd117fd-fabb-480c-bb85-53c5125c0ba3', 'Silk Robes, Pyjamas & Loungewear', 'silk-robes-pyjamas-loungewear', 11, true),
    ('9d5353ae-e158-4d30-b1d7-d03761530165', v_sub_gele, 'Pre-Tied Auto-Gele & Bridals Headties', 'auto-gele-bridal-headties', 12, true),
    ('9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7e8b7e4c-7fb8-45a1-94c8-9d90bb0939ff', 'Embroidered & Beaded George Wrappers', 'embroidered-beaded-george', 10, true),
    ('9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', '7e8b7e4c-7fb8-45a1-94c8-9d90bb0939ff', 'Raw Silk & Jacquard Textiles', 'raw-silk-jacquard-textiles', 11, true),
    ('34537d33-af4e-4193-b340-55836cd3e5ea', '880e5ef9-3f18-4423-a051-411246b30f66', 'Laptop & Travel Backpacks', 'laptop-travel-backpacks', 10, true),
    ('34537d33-af4e-4193-b340-55836cd3e5ea', '880e5ef9-3f18-4423-a051-411246b30f66', 'School Bags & Daypacks', 'school-bags-daypacks', 11, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true;

  -- Electronics Nigeria & Global additions
  INSERT INTO public.subcategories (category_id, name, slug, sort_order, is_active)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', 'Portable Power Stations, Stabilizers & UPS', 'power-stations-ups-stabilizers', 7, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET name = EXCLUDED.name, is_active = true RETURNING id INTO v_sub_pw_stat;

  INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, sort_order, is_active) VALUES
    ('6688eccd-3237-43c6-8ef4-21bcf5045058', v_sub_pw_stat, 'Portable Lithium Power Stations', 'portable-lithium-power-stations', 10, true),
    ('6688eccd-3237-43c6-8ef4-21bcf5045058', v_sub_pw_stat, 'Router Mini-UPS & Surge Protectors', 'router-mini-ups-surge-protectors', 11, true),
    ('6688eccd-3237-43c6-8ef4-21bcf5045058', v_sub_pw_stat, 'Automatic Voltage Regulators & Stabilizers', 'automatic-voltage-regulators-stabilizers', 12, true),
    ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', 'cacc8c36-7b97-4625-994a-bb84c753f4e9', 'Solar & AC/DC Rechargeable Fans', 'solar-rechargeable-fans', 10, true),
    ('be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', 'Starlink Kits & Satellite Internet Hardware', 'starlink-satellite-internet-kits', 10, true),
    ('be76d023-c806-41f8-ba28-babf0a88e371', '6ebd1691-eaf2-46eb-8e7d-9366ae2dd94f', '4G/5G Pocket MiFi & SIM Routers', '4g-5g-pocket-mifi-routers', 11, true)
  ON CONFLICT (category_id, slug) DO UPDATE SET subcategory_id = EXCLUDED.subcategory_id, name = EXCLUDED.name, is_active = true;
END $$;

-- === 5. ATTRIBUTE DATA QUALITY: RELAX REDUNDANT REQUIRED FLAGS & CLARIFY LABELS ===
UPDATE public.attribute_definitions SET is_required = false WHERE id = ANY(ARRAY['ed1f520b-b456-4f0c-b5ab-c0a0d0eee041'::uuid,'7eeba39e-1211-43e9-ba23-387e8831d1f8'::uuid,'d64012b8-1b85-44a4-9b26-e4b683c899e6'::uuid,'d3e567b0-d631-492d-9909-2f047dd0f14c'::uuid,'c6fc045a-c81d-488a-836d-403eacf74673'::uuid,'16941415-c335-4b37-8241-687e45cd79e0'::uuid,'24ec7f09-4af1-4b27-8420-a7ae2a8f5824'::uuid,'0b6e5d0c-bec4-44b6-b825-5d2a9f42978f'::uuid,'56860408-8c26-4bb9-819c-1bf8d24a0396'::uuid,'c2f51d7d-31b5-47c4-a4ef-eb59927b2dbd'::uuid,'5c0d3aed-8caa-4540-a7b3-a1662b7eeba9'::uuid,'38feace4-1e6e-4de6-abb8-e660ba55294b'::uuid,'70b4b573-4a51-475f-a108-27443cb46b48'::uuid,'ab82c0a1-14cf-4713-ab26-d0570109d5f9'::uuid,'4f4639a3-5d16-4c28-ac78-a2cc826f4223'::uuid,'6d8761d0-55e0-46d2-a71b-ca4815bfa360'::uuid,'59932ca1-436d-44cc-a4c0-ca7e6da7b5af'::uuid,'ec969881-62d5-430e-affa-d783bab2bc0c'::uuid,'2b97687a-2f54-48fe-af3c-7d81653bc877'::uuid,'e8221f3c-eb2a-4cf8-a3b5-13663c24d469'::uuid,'5fa0eb42-77a8-4bab-a3b2-579f0e291a83'::uuid,'8a771038-6879-41ea-a35d-6d32b74d7c77'::uuid,'9a33c9ba-b798-4148-a2d5-775f9bd3e7ef'::uuid,'0a78fe57-20f0-477e-a9f6-9075695f4c52'::uuid,'0a39ba3e-9188-4478-a345-14f3c94b6502'::uuid,'1ec6a034-6e36-4284-a398-a43dfab373b2'::uuid,'9cb4c13c-a109-479d-a4ff-90e79e05c4e2'::uuid,'16e0b841-08b5-483a-af41-afce2553b049'::uuid,'647f3459-4342-4ac4-a252-fde0c9050cac'::uuid,'b5ff4026-a118-4ac5-a657-49dae0dfa2b7'::uuid,'39e989ce-538c-4b0d-a303-17655d4420c9'::uuid,'7377da67-2f47-4e04-a49c-ed7ceca9ba7d'::uuid,'d0a72e93-dd78-402f-a4bb-58169c66f0b6'::uuid,'e6c28543-85ed-4bf6-ae55-40f6589ee009'::uuid,'59edcee8-eda9-4945-a392-6f3fb285dff4'::uuid,'e0c76438-9d25-4787-ae3e-0f3f3ce5c5ac'::uuid,'6f0ca424-832e-4e2f-af52-e5df37326f08'::uuid,'5968a80d-1272-4a11-a91f-6e7226f13e2b'::uuid,'6d0dadbf-369d-4fe9-aca1-ec198d6f4753'::uuid,'f8a2e349-a90d-43d2-ad0e-86db56cf8e12'::uuid,'48b1698f-17ec-473d-ad8d-57843b910b9e'::uuid,'607d02ea-34ac-4d4d-a77c-89dd5483aa76'::uuid,'5e9afebd-93a5-4102-a72b-1c829f3b3dbe'::uuid,'781b8dd4-c307-4e73-adf7-a488f6a54fb4'::uuid,'bda69dbe-c184-400d-a875-f25c64c6ac6a'::uuid,'7a32defe-2b24-4776-a43b-6d53b3b6de4e'::uuid,'a17ef161-08d3-4232-a8eb-f1af06a02796'::uuid,'6e2ef384-760b-48ab-ace6-23009a7ad37e'::uuid,'4fdc9e28-73d8-4662-a747-293eece730b6'::uuid,'a3a00af5-cb90-4b5b-a4be-2e78eac362c2'::uuid,'6c9c506d-db36-4174-a87d-bda8d9426cf6'::uuid,'992460bf-fdd2-41b0-a358-764c55045c32'::uuid,'b9826584-8927-4964-af16-572171c6b79c'::uuid,'1c69d9b3-4226-4e50-a745-c961c5401856'::uuid,'2d87fcd9-baa7-4880-aa96-102e3688dcad'::uuid,'9fd0f0a9-3e90-443e-aa82-a0cf3b242edf'::uuid,'72b12ea3-4d48-4bb1-a2f0-a0a3e4c26b7d'::uuid,'2620d688-2429-4838-a209-50709dc5a0ad'::uuid,'28177d52-b104-4cde-a918-424aaf0b37d3'::uuid,'cd73a17c-a5cd-48ae-a0be-dd166d039a04'::uuid,'da4a3a1e-c33d-4a2e-adba-94a5acd521ba'::uuid,'eb0bf91b-9893-4903-a2a8-06b492ecea61'::uuid,'183c16fb-bc9c-424e-a729-9bb826aabf78'::uuid,'760b6c00-afd7-4487-a94b-4bca0e722b28'::uuid,'a7af5865-0aff-456d-a39b-7bd081eed0d1'::uuid,'2975ec5f-8152-4c48-a328-a788d1e20956'::uuid,'c09f365a-67e1-4349-adaf-af376603900e'::uuid,'1c96e282-f3b7-4065-a8da-c374ff95fc14'::uuid,'8bc18393-ac42-4151-a062-6a817a761317'::uuid,'da9c9a01-4fd9-4b9e-aa48-92336dbc0f5a'::uuid,'7e2a715d-81e7-4a4b-a188-3ad4b4a49eae'::uuid,'3348dd9f-53b9-40a4-a061-0f28e83ae763'::uuid,'65ab7b57-d4dd-4fa8-a2c1-f7427cae2629'::uuid,'2f4e8cea-1dbd-4485-ae9f-2f75ef83f379'::uuid,'13fe4f92-5148-48c5-a07f-e861e4d3be17'::uuid,'d9f39d3e-7574-48e2-aae5-e91991cf16ca'::uuid,'d53a1d7b-24cf-436c-a112-8c032ce272ab'::uuid,'37e77169-0ef6-4c8d-96f5-8ba720c16e2f'::uuid,'5c7a8612-d5f4-444c-a14d-0eccd6cf8dc8'::uuid,'0968b752-2f57-45c1-a7ec-4cc1f7a5bc3f'::uuid,'23fd121a-2a74-42f9-aec7-ef321bee3014'::uuid,'c93a00a0-9526-4c56-ae49-852664a5e40a'::uuid,'4d37ff2f-b3d0-48df-a23c-6806cdab0064'::uuid,'91dcc238-6ea4-4ece-a77c-235215d210cd'::uuid,'6c781aa7-cc22-4146-a253-5e5f132009bb'::uuid,'6bd04e1a-1b86-4bb7-a495-3df3cd933f73'::uuid,'434ba651-4395-4041-ae4d-109f4839f9f2'::uuid,'94d11f10-4615-4b1c-af96-4d4892624b3a'::uuid,'2cc71a2b-258e-4d82-a9ad-662ca97aa72f'::uuid,'926d6f46-95b8-4cda-a222-fe5d4723c741'::uuid,'d51ed95e-6a6d-47e4-aa16-535845a082bb'::uuid,'994a7b2c-6151-4d74-ae1d-ac935a4e38f3'::uuid,'2a239857-5e1a-48fe-a4ca-0d561f243692'::uuid,'1d392c50-9cc2-4094-a2ad-9d648e45f1af'::uuid,'b287771e-c102-41fe-ad92-8fa492d78864'::uuid,'f0c00cc8-2035-4de0-abfa-d2e84772d1b0'::uuid,'51a72ff5-e8d4-4470-a40b-3df85757bb35'::uuid,'2c3c2e63-7148-4e91-ab4a-450d13922c94'::uuid,'47f9f50e-aa25-415f-a341-af7eed31a8ac'::uuid,'e985ddcc-7c5d-44f2-ad9e-a4eac497adf8'::uuid,'67b3bfdd-b599-4ef8-acd6-815d776956e2'::uuid,'5b1c814e-9ef8-43ab-a27c-8ea8803c5a81'::uuid,'b8e15430-61c1-43e2-a6cd-436b0eccaa92'::uuid,'261750e5-ca71-439e-add5-e02a8447071e'::uuid,'708a23b8-eda7-4715-a9e1-c0bdf1974fcc'::uuid,'d474bdc7-cb12-40ce-a6c8-403b4ef173cc'::uuid,'a1377715-a6ea-46c3-a11d-fed961da599d'::uuid,'2644c33f-328a-4cbf-a8d5-593482b263a2'::uuid,'cffe95cd-7388-44d5-a191-178c33f93cff'::uuid,'55f178f2-c430-4aec-a478-e25fdc6df019'::uuid,'f570c2c1-b0ef-4056-ac07-74429114448d'::uuid,'5e4c8c09-bc03-4970-a053-838067757f31'::uuid,'492ff54d-31fe-4ce4-a134-d0161d86e9a2'::uuid,'624b8989-318d-4a68-a7af-c1ef183857c6'::uuid,'3af1493c-1204-45e4-aeba-323c074529c9'::uuid,'a3169b9c-b63a-4fc4-a2cb-e766cd2dbb88'::uuid,'9cedce11-d8ae-4908-a62f-18931cceb8e7'::uuid,'4d94ddbc-fa8b-4621-aceb-eb4fd08a91bf'::uuid,'79cdc433-2690-4b8c-a01b-850eb7f92f7c'::uuid,'a97a9df4-d201-4f30-a641-87b93e8e47ec'::uuid,'9143f8c2-0603-422d-ac85-b49555c978d7'::uuid,'8d835067-fbef-45c6-a236-9f7d11c57e79'::uuid,'4cc50085-f972-470c-a3a7-d9c35fd7927d'::uuid,'37e4fef2-15ad-48ca-bcc9-0d139c664c64'::uuid]);
UPDATE public.attribute_definitions SET label = 'Nominal Tile Size (Short)', help_text = 'Quick tile size filter (e.g. 60x60 cm).' WHERE category_id = 'f51dda77-bd99-4644-9f3e-84d8754610d3' AND key = 'size';
UPDATE public.attribute_definitions SET label = 'Exact Tile Dimensions', help_text = 'Metric dimensions in cm if different from short size.' WHERE category_id = 'f51dda77-bd99-4644-9f3e-84d8754610d3' AND key = 'tile_size';
UPDATE public.attribute_definitions SET label = 'Tile Surface Material', help_text = 'Specific body classification (e.g. Glazed Porcelain, Full Body).' WHERE category_id = 'f51dda77-bd99-4644-9f3e-84d8754610d3' AND key = 'tile_material';

-- === 6. SEED DOMAIN-SPECIFIC ATTRIBUTES FOR ALL UNCOVERED SUBCATEGORIES & NICHES ===
DO $$
DECLARE
  v_sub_id uuid;
BEGIN
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127'::uuid, NULL, 'bathtubs_jacuzzis_tub_type', 'Bathtub Type', 'select', NULL, false, true, true, ARRAY['Freestanding Acrylic Bathtub', 'Built-In / Drop-In Tub', 'Whirlpool / Massage Jacuzzi', 'Corner Spa Bathtub'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127'::uuid, NULL, 'bathtubs_jacuzzis_tub_material', 'Body Material', 'select', NULL, false, true, true, ARRAY['Sanitary Grade Acrylic', 'Cast Iron Enamel', 'Composite Stone Resin', 'Fibreglass'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127'::uuid, NULL, 'bathtubs_jacuzzis_tub_length_cm', 'Length', 'measurement', 'cm', false, true, true, NULL::text[], 30, true, 'e.g. 150, 170, 180')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127'::uuid, NULL, 'bathtubs_jacuzzis_tub_width_cm', 'Width', 'measurement', 'cm', false, true, true, NULL::text[], 40, true, 'e.g. 75, 80, 120')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('70db7f5e-f0eb-4599-a790-135c63ea69b5', '23f2d842-a0cc-4ef8-9a28-84578d6c6127'::uuid, NULL, 'bathtubs_jacuzzis_jet_system', 'Hydromassage / Drain Features', 'multiselect', NULL, false, true, true, ARRAY['Water Hydro Jets', 'Air Bubble Jets', 'LED Chromotherapy Light', 'Heater & Ozone', 'Pop-Up Overflow Waste'], 50, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', (SELECT id FROM public.subcategories WHERE category_id = '249c3ead-f6b0-4547-a327-0eef86eb3dac' AND slug = 'blocks-bricks-pavers'), NULL, 'blocks_bricks_pavers_unit_type', 'Masonry / Paver Type', 'select', NULL, false, true, true, ARRAY['9-Inch Hollow Sandcrete Block', '6-Inch Hollow Sandcrete Block', 'Solid Concrete Block', 'Burnt Clay Brick', 'Interlocking Paving Stone', 'Roadside Concrete Kerb'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', (SELECT id FROM public.subcategories WHERE category_id = '249c3ead-f6b0-4547-a327-0eef86eb3dac' AND slug = 'blocks-bricks-pavers'), NULL, 'blocks_bricks_pavers_thickness_mm', 'Thickness / Width', 'measurement', 'mm', false, true, true, NULL::text[], 20, true, 'e.g. 150 (6 inch), 225 (9 inch), 60 or 80 for pavers')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', (SELECT id FROM public.subcategories WHERE category_id = '249c3ead-f6b0-4547-a327-0eef86eb3dac' AND slug = 'blocks-bricks-pavers'), NULL, 'blocks_bricks_pavers_compressive_grade', 'Strength / Usage Grade', 'select', NULL, false, true, true, ARRAY['Heavy Traffic / Driveway (80mm)', 'Residential / Walkway (60mm)', 'Load-Bearing Structural', 'Partition Wall'], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', (SELECT id FROM public.subcategories WHERE category_id = '249c3ead-f6b0-4547-a327-0eef86eb3dac' AND slug = 'blocks-bricks-pavers'), NULL, 'blocks_bricks_pavers_colour_finish', 'Colour / Finish', 'text', NULL, false, true, true, NULL::text[], 40, true, 'e.g. Natural Grey, Red Terracotta, Charcoal Mix')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', (SELECT id FROM public.subcategories WHERE category_id = '249c3ead-f6b0-4547-a327-0eef86eb3dac' AND slug = 'aggregates-sand'), NULL, 'aggregates_sand_agg_type', 'Material Type', 'select', NULL, false, true, true, ARRAY['Granite Chippings (3/4 Inch)', 'Granite Chippings (1/2 Inch)', 'Crushed Stone Dust', 'Hardcore / Boulders', 'Washed Sharp River Sand', 'Plaster / Soft Sand', 'Laterite Filling'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('249c3ead-f6b0-4547-a327-0eef86eb3dac', (SELECT id FROM public.subcategories WHERE category_id = '249c3ead-f6b0-4547-a327-0eef86eb3dac' AND slug = 'aggregates-sand'), NULL, 'aggregates_sand_supply_unit', 'Supply Quantity / Truck Size', 'select', NULL, false, true, true, ARRAY['Per Bag (25–50kg)', '10-Tonne Tipper Load', '20-Tonne Tipper Load', '30-Tonne Trailer Load', 'Per Cubic Metre (m³)'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('54b20531-ec59-4dfd-a329-d42e690ae717', (SELECT id FROM public.subcategories WHERE category_id = '54b20531-ec59-4dfd-a329-d42e690ae717' AND slug = 'door-locks-hardware'), NULL, 'door_locks_hardware_hw_type', 'Hardware Type', 'select', NULL, false, true, true, ARRAY['Mortise Lock & Lever Handle Set', 'Euro Profile Brass Cylinder', 'Concealed Door Closer', 'Heavy-Duty Ball Bearing Hinges', 'Tower Bolt / Security Chain'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('54b20531-ec59-4dfd-a329-d42e690ae717', (SELECT id FROM public.subcategories WHERE category_id = '54b20531-ec59-4dfd-a329-d42e690ae717' AND slug = 'door-locks-hardware'), NULL, 'door_locks_hardware_hw_material', 'Material & Finish', 'select', NULL, false, true, true, ARRAY['Stainless Steel 304', 'Solid Brass', 'Matte Black Alloy', 'Antique Bronze', 'Satin Nickel'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('2a02465d-3814-45c3-85d4-83855dcdbf3f', NULL, NULL, 'furn_living_room_furnit_primary_material', 'Frame / Material', 'select', NULL, false, true, true, ARRAY['Solid Hardwood', 'Kiln-Dried Timber + Foam', 'Engineered Wood / MDF', 'Genuine Leather', 'Fabric / Velvet Upholstery', 'Tempered Glass & Metal', 'Marble / Sintered Stone'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('2a02465d-3814-45c3-85d4-83855dcdbf3f', NULL, NULL, 'furn_living_room_furnit_colour_finish', 'Colour & Finish', 'text', NULL, false, true, true, NULL::text[], 20, true, 'e.g. Emerald Velvet, Walnut Veneer, Cream Boucle')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('2a02465d-3814-45c3-85d4-83855dcdbf3f', NULL, NULL, 'furn_living_room_furnit_dimensions_cm', 'Overall Dimensions (W × D × H)', 'text', NULL, false, true, true, NULL::text[], 30, true, 'e.g. 240 x 95 x 82 cm')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('2a02465d-3814-45c3-85d4-83855dcdbf3f', NULL, NULL, 'furn_living_room_furnit_seating_or_pieces', 'Seating Capacity / Pieces', 'text', NULL, false, true, true, NULL::text[], 40, true, 'e.g. 7-Seater (3+2+1+1) or 1 Piece')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('2a02465d-3814-45c3-85d4-83855dcdbf3f', NULL, NULL, 'furn_living_room_furnit_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Custom Made to Order', 'UK / Foreign Used', 'Refurbished'], 50, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b7241a7f-c793-48e2-84bf-6254d1e93926', NULL, NULL, 'furn_bedroom_furniture_bed_size', 'Bed / Mattress Size', 'select', NULL, false, true, true, ARRAY['Single (3 x 6 ft / 90x190 cm)', 'Twin / Student (3.5 x 6 ft)', 'Semi-Double (4 x 6 ft)', 'Double (4.5 x 6 ft)', 'Queen (5 x 6 ft / 150x200 cm)', 'King (6 x 6 ft / 180x200 cm)', 'Super King (6 x 7 ft / 200x200 cm)', 'Not Applicable'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b7241a7f-c793-48e2-84bf-6254d1e93926', NULL, NULL, 'furn_bedroom_furniture_material', 'Material / Core Construction', 'select', NULL, false, true, true, ARRAY['High-Density Orthopaedic Foam', 'Memory Foam & Pocket Spring', 'Velvet / Leather Upholstered Wood', 'Solid Timber', 'Laminated MDF / HDF', 'Metal Frame'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b7241a7f-c793-48e2-84bf-6254d1e93926', NULL, NULL, 'furn_bedroom_furniture_thickness_height_in', 'Thickness / Height', 'measurement', 'inches', false, true, true, NULL::text[], 30, true, 'Mattress height in inches (e.g. 8, 10, 12) or unit height')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b7241a7f-c793-48e2-84bf-6254d1e93926', NULL, NULL, 'furn_bedroom_furniture_colour_finish', 'Colour / Finish', 'text', NULL, false, true, true, NULL::text[], 40, true, 'e.g. Royal Beige, White Jacquard, Charcoal Grey')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b7241a7f-c793-48e2-84bf-6254d1e93926', NULL, NULL, 'furn_bedroom_furniture_condition', 'Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Custom Made to Order', 'Used'], 50, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('95f68cb0-53c0-481e-80d1-6ee060b33c78', NULL, NULL, 'furn_dining_room_furnit_material', 'Tabletop / Frame Material', 'select', NULL, false, true, true, ARRAY['Natural Marble', 'Sintered Stone / Ceramic Top', 'Solid Hardwood', 'Tempered Glass & Stainless Steel', 'Engineered Wood', 'Fabric / Leather Chair'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('95f68cb0-53c0-481e-80d1-6ee060b33c78', NULL, NULL, 'furn_dining_room_furnit_seating_capacity', 'Seating Capacity', 'select', NULL, false, true, true, ARRAY['2-Seater', '4-Seater', '6-Seater', '8-Seater', '10+ Seater', 'Single Item / Stool'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('95f68cb0-53c0-481e-80d1-6ee060b33c78', NULL, NULL, 'furn_dining_room_furnit_dimensions_cm', 'Dimensions (L × W × H)', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('95f68cb0-53c0-481e-80d1-6ee060b33c78', NULL, NULL, 'furn_dining_room_furnit_colour_finish', 'Colour & Finish', 'text', NULL, false, true, true, NULL::text[], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('683e2677-2ed3-49ed-8d74-35bf65055218', NULL, NULL, 'furn_kitchen_furniture__material', 'Core Material / Board Type', 'select', NULL, false, true, true, ARRAY['Water-Resistant HDF / Marine Board', 'High-Gloss Acrylic MDF', 'Stainless Steel Carcass', 'Quartz / Granite Countertop', 'Aluminium Profile & Glass'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('683e2677-2ed3-49ed-8d74-35bf65055218', NULL, NULL, 'furn_kitchen_furniture__finish_type', 'Surface Finish', 'select', NULL, false, true, true, ARRAY['High-Gloss UV', 'Matte Pet / Soft-Touch', 'Woodgrain Melamine', 'Natural Stone Polished'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('683e2677-2ed3-49ed-8d74-35bf65055218', NULL, NULL, 'furn_kitchen_furniture__dimensions_mm', 'Dimensions / Sheet Size', 'text', NULL, false, true, true, NULL::text[], 30, true, 'e.g. 1220 x 2440 x 18mm or Linear Metre')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('683e2677-2ed3-49ed-8d74-35bf65055218', NULL, NULL, 'furn_kitchen_furniture__colour_finish', 'Colour', 'text', NULL, false, true, true, NULL::text[], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('c882d738-596d-4a60-8196-aa60648ed05e', NULL, NULL, 'furn_office_commercial__material', 'Material / Upholstery', 'select', NULL, false, true, true, ARRAY['Breathable Mesh & Nylon', 'Genuine / PU Executive Leather', 'HDF / Melamine Board & Steel', 'Powder-Coated Steel'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('c882d738-596d-4a60-8196-aa60648ed05e', NULL, NULL, 'furn_office_commercial__ergonomic_features', 'Ergonomic / Functional Features', 'multiselect', NULL, false, true, true, ARRAY['Adjustable Height', 'Lumbar Support', 'Recline Lock', 'Armrests', 'Built-In Cable Grommets', 'Lockable Drawers'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('c882d738-596d-4a60-8196-aa60648ed05e', NULL, NULL, 'furn_office_commercial__dimensions_cm', 'Dimensions (W × D × H)', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('c882d738-596d-4a60-8196-aa60648ed05e', NULL, NULL, 'furn_office_commercial__colour', 'Colour', 'text', NULL, false, true, true, NULL::text[], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('c882d738-596d-4a60-8196-aa60648ed05e', NULL, NULL, 'furn_office_commercial__condition', 'Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Foreign Used (Tokunbo)', 'Locally Used'], 50, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('527cbcf8-548e-4975-a091-896abeb5a510', NULL, NULL, 'furn_outdoor_garden_fur_material', 'Weatherproof Material', 'select', NULL, false, true, true, ARRAY['PE Rattan / Wicker', 'Powder-Coated Aluminium', 'Treated Teak / Hardwood', 'Cast Iron / Steel', 'UV-Stabilized Polymer'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('527cbcf8-548e-4975-a091-896abeb5a510', NULL, NULL, 'furn_outdoor_garden_fur_weather_resistance', 'Outdoor Rating', 'select', NULL, false, true, true, ARRAY['All-Weather Waterproof & UV Resistant', 'Covered Patio Only'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('527cbcf8-548e-4975-a091-896abeb5a510', NULL, NULL, 'furn_outdoor_garden_fur_seating_pieces', 'Set Pieces / Seating', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('bc6cf85d-0b4c-409b-900c-7f34cecd07e7', NULL, NULL, 'furn_children_s_baby_fu_age_range', 'Recommended Age Group', 'select', NULL, false, true, true, ARRAY['Newborn & Infant (0–24m)', 'Toddler (2–5 yrs)', 'Kids (5–12 yrs)', 'Teens & Study'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('bc6cf85d-0b4c-409b-900c-7f34cecd07e7', NULL, NULL, 'furn_children_s_baby_fu_material', 'Material', 'select', NULL, false, true, true, ARRAY['Solid Pine / Hardwood', 'Non-Toxic Painted MDF', 'Metal Bunk Frame', 'Food-Grade BPA-Free Plastic'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('bc6cf85d-0b4c-409b-900c-7f34cecd07e7', NULL, NULL, 'furn_children_s_baby_fu_safety_features', 'Safety Features', 'multiselect', NULL, false, true, true, ARRAY['Rounded Corners', 'Anti-Tip Anchor Included', 'Convertible Guardrail', 'Non-Toxic Paint'], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b0370adf-0f99-4a99-9f24-30785a8e1e08', NULL, NULL, 'furn_bathroom_furniture_material', 'Cabinet Material', 'select', NULL, false, true, true, ARRAY['Waterproof PVC Board', 'Marine Plywood / Solid Wood', 'Sintered Stone Top', 'Tempered Glass & Aluminium'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b0370adf-0f99-4a99-9f24-30785a8e1e08', NULL, NULL, 'furn_bathroom_furniture_mounting', 'Installation Type', 'select', NULL, false, true, true, ARRAY['Floating Wall-Hung', 'Freestanding Floor Unit'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('b0370adf-0f99-4a99-9f24-30785a8e1e08', NULL, NULL, 'furn_bathroom_furniture_width_cm', 'Width', 'measurement', 'cm', false, true, true, NULL::text[], 30, true, 'e.g. 60, 80, 100, 120')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('1f6d976e-1903-4633-a52c-803a0ecbb673', NULL, NULL, 'furn_entryway_hallway_f_material', 'Material', 'select', NULL, false, true, true, ARRAY['Engineered Wood / MDF', 'Solid Wood', 'Metal & Sintered Stone', 'UPVC / Plastic'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('1f6d976e-1903-4633-a52c-803a0ecbb673', NULL, NULL, 'furn_entryway_hallway_f_capacity', 'Storage Capacity', 'text', NULL, false, true, true, NULL::text[], 20, true, 'e.g. 18 pairs of shoes, 3-tier flip drawers')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('1f6d976e-1903-4633-a52c-803a0ecbb673', NULL, NULL, 'furn_entryway_hallway_f_dimensions_cm', 'Dimensions (W × D × H)', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('98716cf1-d827-4c3c-87cb-21f978644b6d', NULL, NULL, 'furn_storage_organisati_material', 'Material', 'select', NULL, false, true, true, ARRAY['MDF / HDF Board', 'Solid Wood', 'Heavy-Duty Steel', 'Bamboo / Rattan'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('98716cf1-d827-4c3c-87cb-21f978644b6d', NULL, NULL, 'furn_storage_organisati_tiers_shelves', 'Tiers / Compartments', 'number', 'tiers', false, true, true, NULL::text[], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('98716cf1-d827-4c3c-87cb-21f978644b6d', NULL, NULL, 'furn_storage_organisati_dimensions_cm', 'Dimensions (W × D × H)', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('13ff16a3-a6b9-43b2-89aa-44aa37cd659e', NULL, NULL, 'furn_hospitality_instit_venue_use', 'Primary Venue Use', 'select', NULL, false, true, true, ARRAY['Hotel / Serviced Apartment', 'Restaurant / Lounge / Cafe', 'Auditorium / Worship Hall', 'Clinic / Hospital', 'Salon & Spa'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('13ff16a3-a6b9-43b2-89aa-44aa37cd659e', NULL, NULL, 'furn_hospitality_instit_material', 'Commercial Material', 'select', NULL, false, true, true, ARRAY['Commercial Grade Vinyl / Leather', 'Solid Hardwood & Steel', 'Powder-Coated Aluminium', 'Polypropylene'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('13ff16a3-a6b9-43b2-89aa-44aa37cd659e', NULL, NULL, 'furn_hospitality_instit_moq_units', 'Minimum Order Quantity', 'number', 'units', false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('238e034d-8769-4aab-bc98-8bb2214c6aed', NULL, NULL, 'furn_decorative_wall_ma_panel_material', 'Panel Material', 'select', NULL, false, true, true, ARRAY['WPC (Wood Plastic Composite)', 'SPC / PVC Marble Sheet', 'Carbon Crystal / Bamboo Charcoal Slate', 'UV High-Gloss Sheet', 'PU Stone / Artificial Brick', '3D Acoustic Polyester Felt + MDF'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('238e034d-8769-4aab-bc98-8bb2214c6aed', NULL, NULL, 'furn_decorative_wall_ma_panel_dimensions', 'Sheet / Panel Size', 'select', NULL, false, true, true, ARRAY['122 x 244 cm (4 x 8 ft UV Marble)', '122 x 280 cm (Carbon Slate)', '16 x 290 cm (WPC Fluted)', '60 x 240 cm (Acoustic Slat)', '50 x 50 cm (3D Tile)', '30 x 30 cm'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('238e034d-8769-4aab-bc98-8bb2214c6aed', NULL, NULL, 'furn_decorative_wall_ma_thickness_mm', 'Panel Thickness', 'measurement', 'mm', false, true, true, NULL::text[], 30, true, 'e.g. 3mm UV Sheet, 8mm Carbon Slate, 21mm Acoustic')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('238e034d-8769-4aab-bc98-8bb2214c6aed', NULL, NULL, 'furn_decorative_wall_ma_surface_finish', 'Surface Finish', 'select', NULL, false, true, true, ARRAY['High-Gloss Mirror UV', 'Fluted / Ribbed Timber', '3D Embossed Matte', 'Natural Stone Texture'], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('238e034d-8769-4aab-bc98-8bb2214c6aed', NULL, NULL, 'furn_decorative_wall_ma_is_waterproof', 'Waterproof & Termite Resistant', 'boolean', NULL, false, true, true, NULL::text[], 50, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('49965b77-93e1-4d61-9a73-c03f2718b3ca', NULL, NULL, 'furn_wallpapers_wall_co_material', 'Wallpaper Material', 'select', NULL, false, true, true, ARRAY['PVC Vinyl Textured', 'Non-Woven Linen / Fleece', '3D Foam Self-Adhesive PE', 'Fabric / Silk Wall Covering', 'Custom Seamless 3D Mural'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('49965b77-93e1-4d61-9a73-c03f2718b3ca', NULL, NULL, 'furn_wallpapers_wall_co_application_type', 'Application Backing', 'select', NULL, false, true, true, ARRAY['Peel & Stick (Self-Adhesive)', 'Paste-the-Wall', 'Requires Wallpaper Glue'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('49965b77-93e1-4d61-9a73-c03f2718b3ca', NULL, NULL, 'furn_wallpapers_wall_co_roll_coverage', 'Roll Dimensions & Coverage', 'select', NULL, false, true, true, ARRAY['0.53m x 10m (~5.3 sqm / roll)', '1.06m x 15.6m (~16.5 sqm / Korean roll)', '70 x 77 cm Foam Sheet', 'Custom Wall Mural (per sqm)'], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('49965b77-93e1-4d61-9a73-c03f2718b3ca', NULL, NULL, 'furn_wallpapers_wall_co_is_washable', 'Washable / Scrubbable', 'boolean', NULL, false, true, true, NULL::text[], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7d862a4e-6095-43cd-bc8b-edc499598774', NULL, NULL, 'furn_flooring_floor_fin_flooring_type', 'Flooring Construction', 'select', NULL, false, true, true, ARRAY['SPC Click-Lock Rigid Vinyl', 'WPC Waterproof Wood Plank', 'LVT Peel-and-Stick / Dryback', 'AC4/AC5 Laminate Wood', 'Engineered Oak Hardwood', 'Modular Carpet Tile / Broadloom'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7d862a4e-6095-43cd-bc8b-edc499598774', NULL, NULL, 'furn_flooring_floor_fin_thickness_mm', 'Total Thickness', 'measurement', 'mm', false, true, true, NULL::text[], 20, true, 'e.g. 4mm, 5mm, 6mm SPC or 8mm, 12mm Laminate')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7d862a4e-6095-43cd-bc8b-edc499598774', NULL, NULL, 'furn_flooring_floor_fin_wear_layer', 'Wear / Traffic Rating', 'select', NULL, false, true, true, ARRAY['0.3mm Residential Wear Layer', '0.5mm Commercial Wear Layer', 'AC3 Domestic', 'AC4 Heavy Residential', 'AC5 Heavy Commercial'], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7d862a4e-6095-43cd-bc8b-edc499598774', NULL, NULL, 'furn_flooring_floor_fin_coverage_sqm', 'Coverage per Carton / Pack', 'number', 'sqm', false, true, true, NULL::text[], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7d862a4e-6095-43cd-bc8b-edc499598774', NULL, NULL, 'furn_flooring_floor_fin_has_underlay', 'Built-In IXPE / EVA Underlay', 'boolean', NULL, false, true, true, NULL::text[], 50, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('ffd507c0-6bb4-481e-9ef3-444392246171', NULL, NULL, 'furn_interior_doors_par_door_material', 'Door / Partition Material', 'select', NULL, false, true, true, ARRAY['Solid Hardwood', 'HDF Moulded', 'MDF Veneered', 'Waterproof WPC', 'Tempered Glass & Aluminium'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('ffd507c0-6bb4-481e-9ef3-444392246171', NULL, NULL, 'furn_interior_doors_par_standard_size', 'Standard Opening Size', 'select', NULL, false, true, true, ARRAY['75 x 210 cm (2.5 ft)', '80 x 210 cm', '90 x 210 cm (3 ft)', '100 x 210 cm', '120 x 210 cm (Double)', 'Custom'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('ffd507c0-6bb4-481e-9ef3-444392246171', NULL, NULL, 'furn_interior_doors_par_finish_colour', 'Colour & Finish', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('71663749-1bce-4cd6-bec8-8cab52aac399', NULL, NULL, 'furn_lighting_decorativ_fixture_material', 'Body Material', 'select', NULL, false, true, true, ARRAY['K9 Crystal & Stainless Steel', 'Brushed Brass / Gold Alloy', 'Matte Black Aluminium', 'Handblown Glass', 'Rattan / Bamboo'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('71663749-1bce-4cd6-bec8-8cab52aac399', NULL, NULL, 'furn_lighting_decorativ_colour_temp', 'Light Colour / Kelvins', 'select', NULL, false, true, true, ARRAY['3-Tone Switchable (Warm/Neutral/Cool)', 'Warm White (3000K)', 'Neutral Daylight (4000K)', 'Cool White (6000K)', 'RGB / Smart App Control'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('71663749-1bce-4cd6-bec8-8cab52aac399', NULL, NULL, 'furn_lighting_decorativ_wattage_w', 'Power Rating', 'number', 'W', false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('71663749-1bce-4cd6-bec8-8cab52aac399', NULL, NULL, 'furn_lighting_decorativ_voltage_support', 'Voltage Support', 'select', NULL, false, true, true, ARRAY['220V–240V AC (Nigeria/UK/EU)', 'Universal 110V–240V AC', 'Low-Voltage 12V/24V DC / Solar'], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('cb0ebb77-1a7e-4853-b86b-ebc003aff8b3', NULL, NULL, 'furn_windows_curtains_b_treatment_type', 'Curtain / Blind Style', 'select', NULL, false, true, true, ARRAY['Blackout Eyelet Curtains', 'Pleated / Track Drapes', 'Day & Night Zebra Blinds', 'Waterproof Roller Blinds', 'Wooden / PVC Venetian Blinds', 'Curtain Track / Finial Rod'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('cb0ebb77-1a7e-4853-b86b-ebc003aff8b3', NULL, NULL, 'furn_windows_curtains_b_light_control', 'Light Filtering / Blackout', 'select', NULL, false, true, true, ARRAY['100% Full Blackout', '85%–95% Dim-Out', 'Day & Night Dual Layer', 'Sheer / Voile Light Filtering'], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('cb0ebb77-1a7e-4853-b86b-ebc003aff8b3', NULL, NULL, 'furn_windows_curtains_b_fabric_material', 'Fabric / Slat Material', 'select', NULL, false, true, true, ARRAY['Heavy Jacquard / Velvet', 'Turkish Blackout Linen', 'Coated Polyester', 'Basswood / Faux Wood', 'Aluminium Alloy'], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('cb0ebb77-1a7e-4853-b86b-ebc003aff8b3', NULL, NULL, 'furn_windows_curtains_b_width_cm', 'Standard / Window Width', 'measurement', 'cm', false, true, true, NULL::text[], 40, true, 'e.g. 150, 200, 300 or custom width')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('cb0ebb77-1a7e-4853-b86b-ebc003aff8b3', NULL, NULL, 'furn_windows_curtains_b_drop_cm', 'Drop / Height Length', 'measurement', 'cm', false, true, true, NULL::text[], 50, true, 'e.g. 260, 280, 300 cm floor-to-ceiling')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7b33d7f5-78d3-407f-93fa-c84329da7440', NULL, NULL, 'furn_home_d_cor_decorat_decor_material', 'Primary Material', 'select', NULL, false, true, true, ARRAY['Silk & UV Polymer (Faux Plants)', 'Tempered Mirror Glass', 'Woven Wool / Polypropylene (Rugs)', 'Ceramic / Porcelain', 'Resin & Brass', 'Stretched Canvas & Frame'], 10, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7b33d7f5-78d3-407f-93fa-c84329da7440', NULL, NULL, 'furn_home_d_cor_decorat_dimensions_cm', 'Dimensions / Height', 'text', NULL, false, true, true, NULL::text[], 20, true, 'e.g. 160x230 cm Rug or 150 cm Tall Plant or 60x160 cm Mirror')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7b33d7f5-78d3-407f-93fa-c84329da7440', NULL, NULL, 'furn_home_d_cor_decorat_colour_style', 'Colour & Decor Style', 'text', NULL, false, true, true, NULL::text[], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('7b33d7f5-78d3-407f-93fa-c84329da7440', NULL, NULL, 'furn_home_d_cor_decorat_placement', 'Placement / Room', 'select', NULL, false, true, true, ARRAY['Living Room / Lounge', 'Bedroom', 'Hallway / Foyer', 'Dining / Table Centerpiece', 'Office / Reception'], 40, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, NULL, 'kids_gender_group', 'Intended Wearer', 'select', NULL, false, true, true, ARRAY['Baby (0–24m)', 'Boys', 'Girls', 'Unisex Teens & Adults'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, NULL, 'kids_size_range', 'Size / Age Range', 'text', NULL, false, true, true, NULL::text[], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, NULL, 'kids_fabric_material', 'Fabric / Material', 'select', NULL, false, true, true, ARRAY['100% Organic Cotton', 'Cotton Blend', 'Fleece', 'Denim', 'Ankara / Native Print'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('c2efddb5-b57a-475f-b21d-8cf410d85761', NULL, NULL, 'kids_colour', 'Primary Colour', 'text', NULL, false, true, true, NULL::text[], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', NULL, NULL, 'fabrics_primary_material', 'Textile Fibre / Base', 'select', NULL, false, true, true, ARRAY['100% Cotton Wax Print', 'Swiss Voile Cotton', 'Guipure / Cord Lace', 'Silk / Satin Blend', 'Super Wool / Cashmere', 'Hand-Woven Aso-Oke'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('9dcb1b1f-8dca-434b-a670-f6f86f7ff0a0', NULL, NULL, 'fabrics_dominant_colour', 'Dominant Colour', 'text', NULL, false, true, true, NULL::text[], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('9d5353ae-e158-4d30-b1d7-d03761530165', (SELECT id FROM public.subcategories WHERE category_id = '9d5353ae-e158-4d30-b1d7-d03761530165' AND slug = 'loungewear-coords'), NULL, 'lounge_size', 'Available Sizes', 'select', NULL, false, true, true, ARRAY['XS / UK 6', 'S / UK 8', 'M / UK 10–12', 'L / UK 14', 'XL / UK 16', 'XXL / UK 18+'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('9d5353ae-e158-4d30-b1d7-d03761530165', (SELECT id FROM public.subcategories WHERE category_id = '9d5353ae-e158-4d30-b1d7-d03761530165' AND slug = 'loungewear-coords'), NULL, 'lounge_fabric', 'Fabric Type', 'select', NULL, false, true, true, ARRAY['Satin / Silk', 'Cotton Rib / Jersey', 'Ankara Cotton', 'Linen Blend', 'Crepe'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('9d5353ae-e158-4d30-b1d7-d03761530165', (SELECT id FROM public.subcategories WHERE category_id = '9d5353ae-e158-4d30-b1d7-d03761530165' AND slug = 'gele-headties-fascinators'), NULL, 'gele_style', 'Headgear Style', 'select', NULL, false, true, true, ARRAY['Pre-Tied Auto-Gele', 'Untied Aso-Oke / Sega', 'Bridal Damask Gele', 'Luxury Fascinator'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('34537d33-af4e-4193-b340-55836cd3e5ea', (SELECT id FROM public.subcategories WHERE category_id = '34537d33-af4e-4193-b340-55836cd3e5ea' AND slug = 'backpacks-school-bags'), NULL, 'bp_laptop_fit', 'Laptop Compartment Fit', 'select', NULL, false, true, true, ARRAY['No Laptop Sleeve (School/Mini)', 'Up to 14 Inches', 'Up to 15.6 Inches', 'Up to 17.3 Inches'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('34537d33-af4e-4193-b340-55836cd3e5ea', (SELECT id FROM public.subcategories WHERE category_id = '34537d33-af4e-4193-b340-55836cd3e5ea' AND slug = 'backpacks-school-bags'), NULL, 'bp_material', 'Exterior Material', 'select', NULL, false, true, true, ARRAY['Waterproof Oxford Nylon', 'Ballistic Nylon', 'PU / Faux Leather', 'Genuine Leather', 'Canvas'], 5, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('bc71bd1a-9fd1-48b0-b513-509e477393d2', NULL, NULL, 'cameras_photogra_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('bc71bd1a-9fd1-48b0-b513-509e477393d2', NULL, NULL, 'cameras_photogra_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('bc71bd1a-9fd1-48b0-b513-509e477393d2', NULL, NULL, 'cameras_photogra_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('f241fd70-339f-4fd6-baea-cf0e8f446cc1', NULL, NULL, 'smart_home_secur_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('f241fd70-339f-4fd6-baea-cf0e8f446cc1', NULL, NULL, 'smart_home_secur_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('f241fd70-339f-4fd6-baea-cf0e8f446cc1', NULL, NULL, 'smart_home_secur_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, NULL, 'home_appliances_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, NULL, 'home_appliances_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('e5f0b13f-9ae0-4520-bd13-b5cb8fa7e4a2', NULL, NULL, 'home_appliances_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('ce17ad39-a80a-46d7-8c35-59a9da85a379', NULL, NULL, 'computers_laptop_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('ce17ad39-a80a-46d7-8c35-59a9da85a379', NULL, NULL, 'computers_laptop_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('ce17ad39-a80a-46d7-8c35-59a9da85a379', NULL, NULL, 'computers_laptop_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('4d09212a-7f77-4c9b-a918-d682e4a2332c', NULL, NULL, 'tvs_home_audio_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('4d09212a-7f77-4c9b-a918-d682e4a2332c', NULL, NULL, 'tvs_home_audio_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('4d09212a-7f77-4c9b-a918-d682e4a2332c', NULL, NULL, 'tvs_home_audio_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('7e7ae9fa-88df-495a-8c3c-84a248bc7874', NULL, NULL, 'video_gaming_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('7e7ae9fa-88df-495a-8c3c-84a248bc7874', NULL, NULL, 'video_gaming_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('7e7ae9fa-88df-495a-8c3c-84a248bc7874', NULL, NULL, 'video_gaming_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', NULL, NULL, 'phone_accessorie_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', NULL, NULL, 'phone_accessorie_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', NULL, NULL, 'phone_accessorie_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('be76d023-c806-41f8-ba28-babf0a88e371', NULL, NULL, 'computer_accesso_brand', 'Brand / Manufacturer', 'text', NULL, false, true, true, NULL::text[], 50, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('be76d023-c806-41f8-ba28-babf0a88e371', NULL, NULL, 'computer_accesso_condition', 'Product Condition', 'select', NULL, false, true, true, ARRAY['Brand New', 'Open Box', 'UK / Foreign Used', 'Locally Used', 'Manufacturer Refurbished'], 60, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active)
  VALUES ('be76d023-c806-41f8-ba28-babf0a88e371', NULL, NULL, 'computer_accesso_warranty', 'Warranty Coverage', 'select', NULL, false, true, true, ARRAY['1 Year Manufacturer Warranty', '6 Months Seller Warranty', '3 Months Testing Warranty', '2+ Years Official Warranty', 'No Warranty'], 70, true)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', (SELECT id FROM public.subcategories WHERE category_id = '6688eccd-3237-43c6-8ef4-21bcf5045058' AND slug = 'power-stations-ups-stabilizers'), NULL, 'power_stations_ups_stabilize_capacity_wh', 'Battery / Load Capacity', 'text', NULL, false, true, true, NULL::text[], 10, true, 'e.g. 512Wh, 1024Wh, 2000VA Stabilizer, 10400mAh Mini UPS')
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', (SELECT id FROM public.subcategories WHERE category_id = '6688eccd-3237-43c6-8ef4-21bcf5045058' AND slug = 'power-stations-ups-stabilizers'), NULL, 'power_stations_ups_stabilize_ac_output_w', 'Rated Output Power', 'number', 'W', false, true, true, NULL::text[], 20, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
  INSERT INTO public.attribute_definitions (category_id, subcategory_id, family_id, key, label, data_type, unit, is_required, is_filterable, is_searchable, options, sort_order, is_active, help_text)
  VALUES ('6688eccd-3237-43c6-8ef4-21bcf5045058', (SELECT id FROM public.subcategories WHERE category_id = '6688eccd-3237-43c6-8ef4-21bcf5045058' AND slug = 'power-stations-ups-stabilizers'), NULL, 'power_stations_ups_stabilize_battery_chem', 'Battery Chemistry', 'select', NULL, false, true, true, ARRAY['LiFePO4 (Lithium Iron Phosphate)', 'Lithium-Ion', 'Lead-Acid / AGM', 'Transformer / AVR (No Battery)'], 30, true, NULL)
  ON CONFLICT (category_id, key) DO NOTHING;
END $$;

COMMIT;