-- 0068_customer_service_agent_identity_whatsapp_intro.sql
-- PENDING: intended for drizzle/migrations/ after owner review; apply ONLY to production project rfpctudoprcavdgovqyf.
-- Customer-facing representative identity used in the WhatsApp introduction.
-- Additive only: new nullable column, a narrow write guard, and new RPCs.
-- Existing RPC signatures (admin_set_/admin_list_/my_customer_service_assignment) are untouched.

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS customer_service_display_name text;
COMMENT ON COLUMN public.profiles.customer_service_display_name IS
  'Customer-facing Customer Service Representative name. Written only by admin RPC admin_save_customer_service_representative.';

-- Ordinary API roles may not set or change this column directly (own-profile UPDATE policy stays as is
-- for every other column). SECURITY DEFINER RPCs run as the function owner and pass this guard.
CREATE OR REPLACE FUNCTION public.profiles_cs_identity_guard()
RETURNS trigger LANGUAGE plpgsql SET search_path = public, pg_temp
AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF TG_OP = 'INSERT' AND NEW.customer_service_display_name IS NOT NULL THEN
      RAISE EXCEPTION 'CS_DISPLAY_NAME_ADMIN_ONLY';
    ELSIF TG_OP = 'UPDATE' AND NEW.customer_service_display_name IS DISTINCT FROM OLD.customer_service_display_name THEN
      RAISE EXCEPTION 'CS_DISPLAY_NAME_ADMIN_ONLY';
    END IF;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS profiles_cs_identity_guard ON public.profiles;
CREATE TRIGGER profiles_cs_identity_guard
  BEFORE INSERT OR UPDATE OF customer_service_display_name ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.profiles_cs_identity_guard();

-- Atomic admin save: identity + coverage, wrapping the existing guarded assignment RPC (same transaction).
CREATE OR REPLACE FUNCTION public.admin_save_customer_service_representative(
  p_user uuid,
  p_display_name text,
  p_country_codes text[],
  p_region_ids uuid[] DEFAULT '{}',
  p_city_ids uuid[] DEFAULT '{}',
  p_note text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE v_name text; v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF p_user IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user) THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;
  v_name := btrim(regexp_replace(coalesce(p_display_name, ''), '\s+', ' ', 'g'));
  IF v_name = '' THEN RAISE EXCEPTION 'CS_DISPLAY_NAME_REQUIRED'; END IF;
  IF char_length(v_name) > 80 THEN RAISE EXCEPTION 'CS_DISPLAY_NAME_TOO_LONG'; END IF;

  UPDATE public.profiles SET customer_service_display_name = v_name WHERE id = p_user;
  v_id := public.admin_set_customer_service_assignment(p_user, p_country_codes, p_region_ids, p_city_ids, p_note);
  PERFORM public.write_audit('customer_service.identity', 'customer_service_assignment', v_id,
    jsonb_build_object('agent', p_user, 'display_name', v_name));
  RETURN v_id;
END $$;

-- Admin-only list of saved identities (keeps admin_list_customer_service_assignments signature unchanged).
CREATE OR REPLACE FUNCTION public.admin_list_customer_service_identities()
RETURNS TABLE (agent_user_id uuid, customer_service_display_name text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  RETURN QUERY
  SELECT a.agent_user_id, p.customer_service_display_name
    FROM public.customer_service_assignments a
    JOIN public.profiles p ON p.id = a.agent_user_id;
END $$;

-- Session representative's own saved identity. Identity derives from auth.uid() only; no arguments.
CREATE OR REPLACE FUNCTION public.my_customer_service_identity()
RETURNS TABLE (is_agent boolean, customer_service_display_name text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF auth.uid() IS NULL OR a.id IS NULL THEN
    RETURN QUERY SELECT false, NULL::text;
    RETURN;
  END IF;
  RETURN QUERY
  SELECT true, nullif(btrim(p.customer_service_display_name), '')
    FROM public.profiles p WHERE p.id = a.agent_user_id;
END $$;

REVOKE ALL ON FUNCTION public.admin_save_customer_service_representative(uuid, text, text[], uuid[], uuid[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_list_customer_service_identities() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.my_customer_service_identity() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_save_customer_service_representative(uuid, text, text[], uuid[], uuid[], text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_list_customer_service_identities() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.my_customer_service_identity() TO authenticated, service_role;

-- Every active assignment (including legacy admin_set_customer_service_assignment calls) requires a
-- nonblank customer-facing name. Disabled/revoked assignments remain allowed.
CREATE OR REPLACE FUNCTION public.customer_service_assignment_identity_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.is_enabled AND NEW.revoked_at IS NULL AND NOT EXISTS (
    SELECT 1 FROM public.profiles p
     WHERE p.id = NEW.agent_user_id
       AND btrim(coalesce(p.customer_service_display_name, '')) <> ''
  ) THEN
    RAISE EXCEPTION 'CS_DISPLAY_NAME_REQUIRED';
  END IF;
  RETURN NEW;
END $$;

REVOKE ALL ON FUNCTION public.customer_service_assignment_identity_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS customer_service_assignment_identity_guard ON public.customer_service_assignments;
CREATE TRIGGER customer_service_assignment_identity_guard
  BEFORE INSERT OR UPDATE OF agent_user_id, is_enabled, revoked_at ON public.customer_service_assignments
  FOR EACH ROW EXECUTE FUNCTION public.customer_service_assignment_identity_guard();
