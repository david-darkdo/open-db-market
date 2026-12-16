-- 0099: Atomic listing + specification save; preserve published edits and attach attributes before validation.
-- Also expose Aluminium and Stainless Steel as distinct core-material choices while retaining
-- the combined legacy option for existing published listings.

UPDATE public.attribute_definitions
SET options = coalesce(options, ARRAY[]::text[])
  || CASE WHEN 'Stainless Steel' = ANY(coalesce(options, ARRAY[]::text[])) THEN ARRAY[]::text[] ELSE ARRAY['Stainless Steel']::text[] END
  || CASE WHEN 'Aluminium' = ANY(coalesce(options, ARRAY[]::text[])) THEN ARRAY[]::text[] ELSE ARRAY['Aluminium']::text[] END,
    updated_at = now()
WHERE id = 'e0ab223d-7bad-4778-8e77-9369b33cb519'::uuid;

CREATE OR REPLACE FUNCTION public.save_listing_with_attributes(
  p_listing_id uuid,
  p_payload jsonb,
  p_attributes jsonb DEFAULT '[]'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $function$
DECLARE
  v_listing public.listings;
  v_original_status public.listing_status;
  v_seller_id uuid;
BEGIN
  IF jsonb_typeof(coalesce(p_attributes, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_ATTRIBUTES_PAYLOAD';
  END IF;

  v_seller_id := nullif(p_payload->>'seller_id', '')::uuid;
  IF v_seller_id IS NULL OR NOT public.owns_seller(v_seller_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: not your listing';
  END IF;

  IF p_listing_id IS NULL THEN
    INSERT INTO public.listings (
      seller_id, title, description, category_id, subcategory_id, catalogue_family_id,
      location_country, location_city_id, city, state, address_line, origin_country,
      currency_code, amount, price_unit, is_starting_price, slug, status
    ) VALUES (
      v_seller_id,
      coalesce(p_payload->>'title', ''),
      coalesce(p_payload->>'description', ''),
      (p_payload->>'category_id')::uuid,
      nullif(p_payload->>'subcategory_id', '')::uuid,
      nullif(p_payload->>'catalogue_family_id', '')::uuid,
      nullif(p_payload->>'location_country', ''),
      nullif(p_payload->>'location_city_id', '')::uuid,
      nullif(p_payload->>'city', ''),
      nullif(p_payload->>'state', ''),
      nullif(p_payload->>'address_line', ''),
      nullif(p_payload->>'origin_country', ''),
      nullif(p_payload->>'currency_code', ''),
      nullif(p_payload->>'amount', '')::numeric,
      nullif(p_payload->>'price_unit', ''),
      coalesce((p_payload->>'is_starting_price')::boolean, false),
      '',
      'draft'
    ) RETURNING * INTO v_listing;
    v_original_status := 'draft';
  ELSE
    SELECT * INTO v_listing
    FROM public.listings
    WHERE id = p_listing_id
    FOR UPDATE;

    IF NOT FOUND OR v_listing.seller_id <> v_seller_id THEN
      RAISE EXCEPTION 'FORBIDDEN: listing does not belong to this seller';
    END IF;

    v_original_status := v_listing.status;

    -- Published attribute rows are protected by published_mutation_guard.
    -- Move to draft only inside this transaction, then restore publication after
    -- the new taxonomy and attribute values have been attached and validated.
    IF v_original_status = 'published' THEN
      UPDATE public.listings SET status = 'draft' WHERE id = p_listing_id;
    END IF;

    UPDATE public.listings
    SET title = coalesce(p_payload->>'title', title),
        description = coalesce(p_payload->>'description', description),
        category_id = (p_payload->>'category_id')::uuid,
        subcategory_id = nullif(p_payload->>'subcategory_id', '')::uuid,
        catalogue_family_id = nullif(p_payload->>'catalogue_family_id', '')::uuid,
        location_country = nullif(p_payload->>'location_country', ''),
        location_city_id = nullif(p_payload->>'location_city_id', '')::uuid,
        city = nullif(p_payload->>'city', ''),
        state = nullif(p_payload->>'state', ''),
        address_line = nullif(p_payload->>'address_line', ''),
        origin_country = nullif(p_payload->>'origin_country', ''),
        currency_code = nullif(p_payload->>'currency_code', ''),
        amount = nullif(p_payload->>'amount', '')::numeric,
        price_unit = nullif(p_payload->>'price_unit', ''),
        is_starting_price = coalesce((p_payload->>'is_starting_price')::boolean, false)
    WHERE id = p_listing_id
    RETURNING * INTO v_listing;
  END IF;

  DELETE FROM public.listing_attribute_values lav
  WHERE lav.listing_id = v_listing.id
    AND NOT EXISTS (
      SELECT 1
      FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb)) AS x(attribute_id uuid)
      WHERE x.attribute_id = lav.attribute_id
    );

  INSERT INTO public.listing_attribute_values (
    listing_id, attribute_id, value_text, value_number, value_bool
  )
  SELECT
    v_listing.id, x.attribute_id, x.value_text, x.value_number, x.value_bool
  FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb))
    AS x(attribute_id uuid, value_text text, value_number numeric, value_bool boolean)
  ON CONFLICT (listing_id, attribute_id) DO UPDATE
  SET value_text = EXCLUDED.value_text,
      value_number = EXCLUDED.value_number,
      value_bool = EXCLUDED.value_bool;

  IF v_original_status = 'published' THEN
    UPDATE public.listings SET status = 'published' WHERE id = v_listing.id;
  END IF;

  SELECT * INTO v_listing FROM public.listings WHERE id = v_listing.id;
  RETURN to_jsonb(v_listing);
END
$function$;

REVOKE ALL ON FUNCTION public.save_listing_with_attributes(uuid, jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_listing_with_attributes(uuid, jsonb, jsonb) TO authenticated, service_role;
