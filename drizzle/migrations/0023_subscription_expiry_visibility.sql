-- New subscription purchases always start a fresh 30-day term.
-- Upgrading does not carry unused days from the previous plan forward.
DO $$
DECLARE
  v_definition text;
  v_old text := $old$IF v_current_expiry IS NOT NULL AND v_current_expiry > now() THEN
    v_expires_at := v_current_expiry + interval '30 days';
  END IF;$old$;
BEGIN
  SELECT pg_get_functiondef('public.activate_subscription_submission(uuid,uuid,text)'::regprocedure)
    INTO v_definition;
  IF position(v_old in v_definition) = 0 THEN
    RAISE EXCEPTION 'Expected subscription extension block was not found; refusing to alter activation logic';
  END IF;
  EXECUTE replace(v_definition, v_old, '');
END;
$$;

-- Preserve the existing ranked search implementation, but make subscription
-- entitlement a mandatory public-discovery condition.
CREATE OR REPLACE FUNCTION public.search_listings_active(
  q text DEFAULT NULL,
  p_niche text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_subcategory text DEFAULT NULL,
  p_state text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_min numeric DEFAULT NULL,
  p_max numeric DEFAULT NULL,
  p_kind public.seller_mode DEFAULT NULL,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  listing_id uuid,
  slug text,
  title text,
  price_ngn numeric,
  price_unit text,
  is_starting_price boolean,
  city text,
  state text,
  category_name text,
  subcategory_name text,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  primary_path text,
  score real,
  match_reason text,
  total_count bigint
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT r.*
  FROM public.search_listings(
    q, p_niche, p_category, p_subcategory, p_state, p_city,
    p_min, p_max, p_kind, p_limit, p_offset
  ) r
  JOIN public.storefronts st ON st.slug = r.seller_slug
  JOIN public.sellers s ON s.id = st.seller_id
  WHERE public.seller_entitlement(
    s.id,
    CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
  ) > 0;
$$;

REVOKE ALL ON FUNCTION public.search_listings_active(text,text,text,text,text,text,numeric,numeric,public.seller_mode,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_listings_active(text,text,text,text,text,text,numeric,numeric,public.seller_mode,integer,integer) TO anon, authenticated, service_role;
