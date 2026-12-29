-- Door product specification alignment for Zitro Market.
-- Non-destructive: preserves existing attribute IDs and saved listing values.
BEGIN;

DO $$
DECLARE
  v_category_id uuid;
BEGIN
  SELECT id INTO v_category_id
  FROM public.categories
  WHERE slug = 'doors'
  LIMIT 1;

  IF v_category_id IS NULL THEN
    RAISE EXCEPTION 'Doors category was not found; door specification migration aborted.';
  END IF;

  UPDATE public.attribute_definitions
  SET label = 'Material', data_type = 'select', is_required = true, sort_order = 1, is_active = true
  WHERE category_id = v_category_id AND key = 'core_material';

  UPDATE public.attribute_definitions
  SET label = 'Door Width', data_type = 'measurement', unit = 'm', sort_order = 2, is_active = true
  WHERE id = '6d31ff35-e210-40b1-bab4-4fb149757952'::uuid;

  UPDATE public.attribute_definitions
  SET label = 'Door Height', data_type = 'measurement', unit = 'm', sort_order = 3, is_active = true
  WHERE id = '90c834d6-2b6f-4630-9e36-d42e53166166'::uuid;

  UPDATE public.attribute_definitions
  SET label = 'Lock System', data_type = 'select', sort_order = 4, is_active = true
  WHERE category_id = v_category_id AND key = 'locking_system';

  UPDATE public.attribute_definitions
  SET label = 'Opening Direction', data_type = 'select', sort_order = 5, is_active = true
  WHERE category_id = v_category_id AND key = 'opening_direction';

  INSERT INTO public.attribute_definitions
    (category_id, key, label, data_type, unit, is_required, is_filterable, is_active, sort_order, options)
  VALUES
    (v_category_id, 'brand', 'Brand', 'text', NULL, false, true, true, 6, NULL)
  ON CONFLICT (category_id, key) DO UPDATE
  SET label = EXCLUDED.label, data_type = 'text', unit = NULL,
      is_required = false, is_active = true, sort_order = 6;

  INSERT INTO public.attribute_definitions
    (category_id, key, label, data_type, unit, is_required, is_filterable, is_active, sort_order, options)
  VALUES
    (v_category_id, 'color', 'Color', 'select', NULL, false, true, true, 7,
     ARRAY['Black','White','Grey','Silver','Brown','Beige','Cream','Red','Blue','Green','Gold','Walnut','Natural Wood']::text[])
  ON CONFLICT (category_id, key) DO UPDATE
  SET label = EXCLUDED.label, data_type = 'select', unit = NULL,
      options = EXCLUDED.options, is_required = false, is_active = true, sort_order = 7;
END $$;

COMMIT;
