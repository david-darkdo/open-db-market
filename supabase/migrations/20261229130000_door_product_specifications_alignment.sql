-- Align door product specifications to the seven fields used by the listing wizard.
-- Existing attribute IDs and saved listing values are preserved.
BEGIN;

DO $$
DECLARE
  v_category_id uuid := '54b20531-ec59-4dfd-a329-d42e690ae717'::uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.categories WHERE id = v_category_id AND slug = 'doors') THEN
    RAISE EXCEPTION 'Expected Doors & Entryways category was not found; migration aborted.';
  END IF;

  -- 1. Material dropdown
  UPDATE public.attribute_definitions
  SET label = 'Material', data_type = 'select',
      options = ARRAY['Steel','Wood','Aluminium','uPVC','Glass']::text[],
      unit = NULL, is_required = true, is_active = true, sort_order = 1,
      subcategory_id = NULL, family_id = NULL
  WHERE category_id = v_category_id AND key = 'material';

  -- Retire duplicate legacy material selector without deleting saved values.
  UPDATE public.attribute_definitions
  SET is_active = false
  WHERE category_id = v_category_id AND key = 'core_material';

  -- 2–3. Numeric dimensions in metres
  UPDATE public.attribute_definitions
  SET label = 'Door Width', data_type = 'measurement', unit = 'm',
      is_required = true, is_active = true, sort_order = 2,
      subcategory_id = NULL, family_id = NULL, options = NULL
  WHERE category_id = v_category_id AND key = 'width_cm';

  UPDATE public.attribute_definitions
  SET label = 'Door Height', data_type = 'measurement', unit = 'm',
      is_required = true, is_active = true, sort_order = 3,
      subcategory_id = NULL, family_id = NULL, options = NULL
  WHERE category_id = v_category_id AND key = 'height_cm';

  -- Retire the old preset-width dropdown; keep its historical values intact.
  UPDATE public.attribute_definitions
  SET is_active = false
  WHERE category_id = v_category_id AND key = 'door_width';

  -- 4–5. Locking system and opening direction dropdowns
  UPDATE public.attribute_definitions
  SET label = 'Lock System', data_type = 'select',
      is_active = true, sort_order = 4, subcategory_id = NULL, family_id = NULL
  WHERE category_id = v_category_id AND key = 'locking_system';

  UPDATE public.attribute_definitions
  SET label = 'Opening Direction', data_type = 'select',
      is_active = true, sort_order = 5, subcategory_id = NULL, family_id = NULL
  WHERE category_id = v_category_id AND key = 'opening_direction';

  -- 6. Optional typed Brand field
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

  -- 7. Optional Color dropdown, promoted from its old family-only text field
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
    WHERE category_id = v_category_id AND key = 'material' AND is_active
  ) OR NOT EXISTS (
    SELECT 1 FROM public.attribute_definitions
    WHERE category_id = v_category_id AND key = 'color' AND is_active
  ) THEN
    RAISE EXCEPTION 'Door Material or Color attribute is missing; migration aborted.';
  END IF;
END $$;

COMMIT;
