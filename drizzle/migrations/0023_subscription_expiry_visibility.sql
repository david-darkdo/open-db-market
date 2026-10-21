-- Subscription validity is exactly 30 days from activation, including upgrades.
-- Do not carry the old plan's remaining days into the newly purchased plan.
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
  v_definition := replace(v_definition, v_old, '');
  EXECUTE v_definition;
END;
$$;

-- Public discovery must stop showing inventory when its seller has no active
-- plan entitlement. Drafts and saved listing records remain untouched/editable.
DO $$
DECLARE
  v_definition text;
  v_old text := $old$where l.status = 'published'$old$;
  v_new text := $new$where l.status = 'published'
      AND public.seller_entitlement(
        s.id,
        CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
      ) > 0$new$;
BEGIN
  SELECT pg_get_functiondef(p.oid)
    INTO v_definition
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname = 'search_listings'
  LIMIT 1;
  IF v_definition IS NULL OR position(v_old in v_definition) = 0 THEN
    RAISE EXCEPTION 'Expected search_listings publication filter was not found; refusing to alter discovery';
  END IF;
  v_definition := replace(v_definition, v_old, v_new);
  EXECUTE v_definition;
END;
$$;
