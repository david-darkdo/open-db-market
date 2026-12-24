-- Add a dedicated fresh-food taxonomy for eggs and poultry products.
-- Idempotent: safe to apply more than once and does not alter existing listings.

DO $$
DECLARE
  v_niche_id uuid;
  v_category_id uuid;
  v_subcategory_id uuid;
  v_sort integer;
BEGIN
  SELECT id INTO v_niche_id
  FROM public.niches
  WHERE slug = 'food-groceries'
    AND is_active = true
  LIMIT 1;

  IF v_niche_id IS NULL THEN
    RAISE EXCEPTION 'Active Food & Groceries niche (food-groceries) not found';
  END IF;

  SELECT id INTO v_category_id
  FROM public.categories
  WHERE niche_id = v_niche_id
    AND slug = 'fresh-food-agricultural-produce'
  LIMIT 1;

  IF v_category_id IS NULL THEN
    SELECT COALESCE(MAX(sort_order), 0) + 1 INTO v_sort
    FROM public.categories
    WHERE niche_id = v_niche_id;

    INSERT INTO public.categories (niche_id, name, slug, is_active, sort_order)
    VALUES (
      v_niche_id,
      'Fresh Food & Agricultural Produce',
      'fresh-food-agricultural-produce',
      true,
      v_sort
    )
    RETURNING id INTO v_category_id;
  ELSE
    UPDATE public.categories
    SET name = 'Fresh Food & Agricultural Produce',
        is_active = true,
        updated_at = now()
    WHERE id = v_category_id;
  END IF;

  SELECT id INTO v_subcategory_id
  FROM public.subcategories
  WHERE category_id = v_category_id
    AND slug = 'eggs-poultry-products'
  LIMIT 1;

  IF v_subcategory_id IS NULL THEN
    SELECT COALESCE(MAX(sort_order), 0) + 1 INTO v_sort
    FROM public.subcategories
    WHERE category_id = v_category_id;

    INSERT INTO public.subcategories (category_id, name, slug, is_active, sort_order)
    VALUES (
      v_category_id,
      'Eggs & Poultry Products',
      'eggs-poultry-products',
      true,
      v_sort
    )
    RETURNING id INTO v_subcategory_id;
  ELSE
    UPDATE public.subcategories
    SET name = 'Eggs & Poultry Products',
        is_active = true,
        updated_at = now()
    WHERE id = v_subcategory_id;
  END IF;

  INSERT INTO public.catalogue_families
    (category_id, subcategory_id, name, slug, is_active, sort_order)
  VALUES
    (v_category_id, v_subcategory_id, 'Fresh Table Eggs', 'fresh-table-eggs', true, 1),
    (v_category_id, v_subcategory_id, 'Hatching & Fertile Eggs', 'hatching-fertile-eggs', true, 2),
    (v_category_id, v_subcategory_id, 'Processed Egg Products', 'processed-egg-products', true, 3),
    (v_category_id, v_subcategory_id, 'Chicken & Poultry Meat', 'chicken-poultry-meat', true, 4)
  ON CONFLICT (category_id, slug)
  DO UPDATE SET
    subcategory_id = EXCLUDED.subcategory_id,
    name = EXCLUDED.name,
    is_active = true,
    sort_order = EXCLUDED.sort_order,
    updated_at = now();
END $$;
