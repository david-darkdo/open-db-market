-- Complete the seven-field door listing specification set without deleting
-- historical attribute IDs or saved listing values.
BEGIN;
SELECT set_config('app.admin_taxonomy_repair', 'true', true);

DO $$
DECLARE
  v_category_id uuid := '54b20531-ec59-4dfd-a329-d42e690ae717'::uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.categories WHERE id = v_category_id AND slug = 'doors') THEN
    RAISE EXCEPTION 'Expected Doors & Entryways category was not found; migration aborted.';
  END IF;

  -- Existing category-wide Material, Door Width and Door Height definitions
  -- already have the required select/measurement types and metre units.
  UPDATE public.attribute_definitions
  SET label = 'Material', sort_order = 1, is_active = true
  WHERE category_id = v_category_id AND key = 'material'
    AND subcategory_id IS NULL AND family_id IS NULL;

  UPDATE public.attribute_definitions
  SET label = 'Door Width', unit = 'm', sort_order = 2, is_active = true
  WHERE category_id = v_category_id AND key = 'width_cm';

  UPDATE public.attribute_definitions
  SET label = 'Door Height', unit = 'm', sort_order = 3, is_active = true
  WHERE category_id = v_category_id AND key = 'height_cm';

  UPDATE public.attribute_definitions
  SET label = 'Lock System', sort_order = 4, is_active = true
  WHERE category_id = v_category_id AND key = 'locking_system';

  UPDATE public.attribute_definitions
  SET label = 'Opening Direction', sort_order = 5, is_active = true
  WHERE category_id = v_category_id AND key = 'opening_direction';

  -- Brand is a category-wide optional text input.
  INSERT INTO public.attribute_definitions
    (category_id, key, label, data_type, unit, is_required, is_filterable,
     is_active, sort_order, options, subcategory_id, family_id)
  VALUES
    (v_category_id, 'brand', 'Brand', 'text', NULL, false, true,
     true, 6, NULL, NULL, NULL)
  ON CONFLICT (category_id, key) DO UPDATE
  SET label = 'Brand', data_type = 'text', unit = NULL,
      is_required = false, is_active = true, sort_order = 6,
      options = NULL, subcategory_id = NULL, family_id = NULL;

  -- Color becomes a category-wide dropdown for every door family.
  -- Its existing attribute ID is retained so saved values are not orphaned.
  UPDATE public.attribute_definitions
  SET label = 'Color', data_type = 'select', unit = NULL,
      is_required = false, is_active = true, sort_order = 7,
      options = ARRAY[
        'Black','White','Grey','Silver','Brown','Beige','Cream',
        'Red','Blue','Green','Gold','Walnut','Natural Wood'
      ]::text[],
      subcategory_id = NULL, family_id = NULL
  WHERE category_id = v_category_id AND key = 'color';

  IF NOT EXISTS (
    SELECT 1 FROM public.attribute_definitions
    WHERE category_id = v_category_id AND key = 'material'
      AND is_active AND data_type = 'select'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.attribute_definitions
    WHERE category_id = v_category_id AND key = 'width_cm'
      AND is_active AND data_type = 'measurement' AND unit = 'm'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.attribute_definitions
    WHERE category_id = v_category_id AND key = 'height_cm'
      AND is_active AND data_type = 'measurement' AND unit = 'm'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.attribute_definitions
    WHERE category_id = v_category_id AND key = 'brand'
      AND is_active AND data_type = 'text' AND NOT is_required
  ) OR NOT EXISTS (
    SELECT 1 FROM public.attribute_definitions
    WHERE category_id = v_category_id AND key = 'color'
      AND is_active AND data_type = 'select'
      AND subcategory_id IS NULL AND family_id IS NULL
  ) THEN
    RAISE EXCEPTION 'Door specification verification failed; migration aborted.';
  END IF;
END $$;
COMMIT;
