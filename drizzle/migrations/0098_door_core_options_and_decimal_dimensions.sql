-- 0098: Add Glass & Stainless Steel / Aluminium core options (7 total) and allow decimal meter door dimensions (e.g. 1.2 x 2.4 m)

-- Permit safe non-destructive numeric widening (number -> decimal/measurement) while keeping strict published integrity guards.
CREATE OR REPLACE FUNCTION public.attribute_definition_integrity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_widening_numeric boolean := false;
BEGIN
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

    IF (
      (
        to_jsonb(NEW)
        - 'label'
        - 'help_text'
        - 'sort_order'
        - 'updated_at'
        - 'is_filterable'
        - 'min_value'
        - 'max_value'
        - 'validation'
        - 'options'
        - CASE WHEN v_widening_numeric THEN 'data_type' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'unit' ELSE '' END
      )
      IS DISTINCT FROM
      (
        to_jsonb(OLD)
        - 'label'
        - 'help_text'
        - 'sort_order'
        - 'updated_at'
        - 'is_filterable'
        - 'min_value'
        - 'max_value'
        - 'validation'
        - 'options'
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

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END $function$;

-- 1. Expand Doors & Entryways core_material to 7 specification options (preserving all 5 existing options)
UPDATE public.attribute_definitions
SET options = options || ARRAY['Glass']::text[]
WHERE id = 'e0ab223d-7bad-4778-8e77-9369b33cb519'::uuid
  AND NOT ('Glass' = ANY(coalesce(options, ARRAY[]::text[])));

UPDATE public.attribute_definitions
SET options = options || ARRAY['Stainless Steel / Aluminium']::text[]
WHERE id = 'e0ab223d-7bad-4778-8e77-9369b33cb519'::uuid
  AND NOT ('Stainless Steel / Aluminium' = ANY(coalesce(options, ARRAY[]::text[])));

-- 2. Allow decimal door width & height inputs (e.g. 1.2 x 2.4 m or 1.2 x 2.1 m) instead of integer-only cm
UPDATE public.attribute_definitions
SET data_type = 'measurement',
    unit = 'm',
    help_text = 'Enter door width in meters (e.g. 0.9, 1.2, 1.5, 2.1)'
WHERE id = '6d31ff35-e210-40b1-bab4-4fb149757952'::uuid;

UPDATE public.attribute_definitions
SET data_type = 'measurement',
    unit = 'm',
    help_text = 'Enter door height in meters (e.g. 2.1, 2.4)'
WHERE id = '90c834d6-2b6f-4630-9e36-d42e53166166'::uuid;
