CREATE TABLE IF NOT EXISTS public.customer_service_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  is_enabled boolean NOT NULL DEFAULT true,
  country_codes text[] NOT NULL CHECK (cardinality(country_codes) > 0),
  region_ids uuid[] NOT NULL DEFAULT '{}',
  city_ids uuid[] NOT NULL DEFAULT '{}',
  note text,
  created_by uuid,
  updated_by uuid,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_cs_assignments_enabled ON public.customer_service_assignments (agent_user_id) WHERE is_enabled;
GRANT SELECT ON public.customer_service_assignments TO authenticated;
GRANT ALL ON public.customer_service_assignments TO service_role;
ALTER TABLE public.customer_service_assignments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_assignments_read ON public.customer_service_assignments;
CREATE POLICY cs_assignments_read ON public.customer_service_assignments FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR public.is_admin());

CREATE TABLE IF NOT EXISTS public.customer_service_contact_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL,
  target_user_id uuid NOT NULL,
  directory text NOT NULL CHECK (directory IN ('service_provider','product_merchant','customer')),
  channel text NOT NULL CHECK (channel IN ('whatsapp_chat','whatsapp_call','phone_call','email','other')),
  template_key text,
  outcome text NOT NULL CHECK (outcome IN ('attempted','reached','no_answer','follow_up','resolved','declined','wrong_number')),
  note text CHECK (note IS NULL OR length(note) <= 1000),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_cs_logs_target_created ON public.customer_service_contact_logs (target_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_cs_logs_agent_created ON public.customer_service_contact_logs (agent_user_id, created_at DESC);
GRANT SELECT ON public.customer_service_contact_logs TO authenticated;
GRANT ALL ON public.customer_service_contact_logs TO service_role;
ALTER TABLE public.customer_service_contact_logs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_logs_read ON public.customer_service_contact_logs;
CREATE POLICY cs_logs_read ON public.customer_service_contact_logs FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR public.is_admin());

CREATE OR REPLACE FUNCTION public._cs_account_location(p_user uuid)
RETURNS TABLE (country_code text, region_id uuid, city_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
  SELECT x.country_code, x.region_id, x.city_id FROM (
    SELECT st.country_code, c.region_id, st.city_id, 0 AS pri, st.updated_at AS ts
      FROM public.sellers s JOIN public.storefronts st ON st.seller_id = s.id
      LEFT JOIN public.cities c ON c.id = st.city_id
     WHERE s.owner_id = p_user
    UNION ALL
    SELECT r.country_code, c.region_id, a.city_id, 1, a.created_at
      FROM public.addresses a JOIN public.cities c ON c.id = a.city_id
      JOIN public.regions r ON r.id = c.region_id
     WHERE a.user_id = p_user
  ) x ORDER BY x.pri, x.ts DESC LIMIT 1
$$;
REVOKE ALL ON FUNCTION public._cs_account_location(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cs_in_scope(a public.customer_service_assignments, p_country text, p_region uuid, p_city uuid)
RETURNS boolean LANGUAGE sql IMMUTABLE
AS $$
  SELECT coalesce(p_country IS NOT NULL AND p_country = ANY (a.country_codes)
     AND ((cardinality(a.region_ids) = 0 AND cardinality(a.city_ids) = 0)
       OR (p_region IS NOT NULL AND p_region = ANY (a.region_ids))
       OR (p_city IS NOT NULL AND p_city = ANY (a.city_ids))), false)
$$;
REVOKE ALL ON FUNCTION public._cs_in_scope(public.customer_service_assignments, text, uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cs_my_assignment()
RETURNS public.customer_service_assignments
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
  SELECT * FROM public.customer_service_assignments
   WHERE agent_user_id = auth.uid() AND is_enabled AND revoked_at IS NULL
$$;
REVOKE ALL ON FUNCTION public._cs_my_assignment() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_set_customer_service_assignment(
  p_user uuid, p_country_codes text[], p_region_ids uuid[] DEFAULT '{}', p_city_ids uuid[] DEFAULT '{}', p_note text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE v_id uuid; v_countries text[]; v_bad int;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user) THEN RAISE EXCEPTION 'USER_NOT_FOUND'; END IF;
  SELECT array_agg(DISTINCT upper(btrim(c))) INTO v_countries FROM unnest(coalesce(p_country_codes, '{}')) c WHERE btrim(c) <> '';
  IF v_countries IS NULL THEN RAISE EXCEPTION 'COUNTRY_REQUIRED'; END IF;
  SELECT count(*) INTO v_bad FROM unnest(v_countries) c WHERE NOT EXISTS (SELECT 1 FROM public.countries k WHERE k.code = c);
  IF v_bad > 0 THEN RAISE EXCEPTION 'UNKNOWN_COUNTRY'; END IF;
  SELECT count(*) INTO v_bad FROM unnest(coalesce(p_region_ids, '{}')) r
   WHERE NOT EXISTS (SELECT 1 FROM public.regions g WHERE g.id = r AND g.country_code = ANY (v_countries));
  IF v_bad > 0 THEN RAISE EXCEPTION 'REGION_OUTSIDE_COUNTRIES'; END IF;
  SELECT count(*) INTO v_bad FROM unnest(coalesce(p_city_ids, '{}')) ci
   WHERE NOT EXISTS (SELECT 1 FROM public.cities x JOIN public.regions g ON g.id = x.region_id WHERE x.id = ci AND g.country_code = ANY (v_countries));
  IF v_bad > 0 THEN RAISE EXCEPTION 'CITY_OUTSIDE_COUNTRIES'; END IF;
  INSERT INTO public.customer_service_assignments AS a (agent_user_id, is_enabled, country_codes, region_ids, city_ids, note, created_by, updated_by)
  VALUES (p_user, true, v_countries, coalesce(p_region_ids, '{}'), coalesce(p_city_ids, '{}'), nullif(btrim(p_note), ''), auth.uid(), auth.uid())
  ON CONFLICT (agent_user_id) DO UPDATE SET is_enabled = true, revoked_at = NULL, country_codes = EXCLUDED.country_codes,
    region_ids = EXCLUDED.region_ids, city_ids = EXCLUDED.city_ids, note = EXCLUDED.note, updated_by = auth.uid(), updated_at = now()
  RETURNING a.id INTO v_id;
  PERFORM public.write_audit('customer_service.assign', 'customer_service_assignment', v_id,
    jsonb_build_object('agent', p_user, 'countries', v_countries, 'regions', coalesce(p_region_ids, '{}'), 'cities', coalesce(p_city_ids, '{}')));
  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.admin_revoke_customer_service_assignment(p_user uuid, p_reason text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  UPDATE public.customer_service_assignments SET is_enabled = false, revoked_at = now(), updated_by = auth.uid(), updated_at = now()
   WHERE agent_user_id = p_user RETURNING id INTO v_id;
  IF v_id IS NULL THEN RAISE EXCEPTION 'ASSIGNMENT_NOT_FOUND'; END IF;
  PERFORM public.write_audit('customer_service.revoke', 'customer_service_assignment', v_id, jsonb_build_object('agent', p_user, 'reason', p_reason));
END $$;

CREATE OR REPLACE FUNCTION public.admin_list_customer_service_assignments()
RETURNS TABLE (agent_user_id uuid, display_name text, email text, is_enabled boolean, country_codes text[], region_ids uuid[], city_ids uuid[],
  region_names text[], city_names text[], note text, updated_at timestamptz, contacts_30d bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  RETURN QUERY
  SELECT a.agent_user_id, p.display_name, u.email::text, a.is_enabled, a.country_codes, a.region_ids, a.city_ids,
         ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (a.region_ids) ORDER BY g.name),
         ARRAY(SELECT c.name FROM public.cities c WHERE c.id = ANY (a.city_ids) ORDER BY c.name),
         a.note, a.updated_at,
         (SELECT count(*) FROM public.customer_service_contact_logs l WHERE l.agent_user_id = a.agent_user_id AND l.created_at > now() - interval '30 days')
    FROM public.customer_service_assignments a
    JOIN public.profiles p ON p.id = a.agent_user_id
    LEFT JOIN auth.users u ON u.id = a.agent_user_id
   ORDER BY a.is_enabled DESC, a.updated_at DESC;
END $$;

CREATE OR REPLACE FUNCTION public.my_customer_service_assignment()
RETURNS TABLE (is_agent boolean, country_codes text[], region_names text[], city_names text[])
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF auth.uid() IS NULL OR a.id IS NULL THEN RETURN QUERY SELECT false, '{}'::text[], '{}'::text[], '{}'::text[]; RETURN; END IF;
  RETURN QUERY SELECT true, a.country_codes,
    ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (a.region_ids) ORDER BY g.name),
    ARRAY(SELECT c.name FROM public.cities c WHERE c.id = ANY (a.city_ids) ORDER BY c.name);
END $$;

CREATE OR REPLACE FUNCTION public.customer_service_directory(p_directory text, p_q text DEFAULT NULL, p_limit integer DEFAULT 30, p_offset integer DEFAULT 0)
RETURNS TABLE (user_id uuid, directory text, display_name text, email text, phone text, store_name text, store_slug text,
  seller_status text, is_verified boolean, country_code text, region_name text, city_name text,
  has_bio boolean, has_avatar boolean, has_cover boolean, has_location boolean,
  published_count bigint, draft_count bigint, rejected_count bigint,
  joined_at timestamptz, last_contact_at timestamptz, last_outcome text, last_channel text, total_count bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
DECLARE a public.customer_service_assignments; v_q text := nullif(btrim(coalesce(p_q, '')), '');
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_directory IS NULL OR p_directory NOT IN ('service_provider','product_merchant','customer') THEN RAISE EXCEPTION 'INVALID_DIRECTORY'; END IF;
  p_limit := least(greatest(coalesce(p_limit, 30), 1), 100);
  p_offset := greatest(coalesce(p_offset, 0), 0);
  IF p_directory <> 'customer' THEN
    RETURN QUERY
    WITH base AS (
      SELECT s.owner_id AS uid, s.id AS sid, s.mode, s.status::text AS sstatus, s.is_verified AS verified, s.whatsapp_e164, s.created_at AS joined,
             st.display_name AS store, st.slug, st.bio, st.avatar_media_id, st.cover_media_id, st.country_code AS cc, st.city_id AS cid,
             c.name AS cname, g.name AS rname
        FROM public.sellers s
        JOIN public.storefronts st ON st.seller_id = s.id
        LEFT JOIN public.cities c ON c.id = st.city_id
        LEFT JOIN public.regions g ON g.id = c.region_id
       WHERE s.mode = (CASE WHEN p_directory = 'service_provider' THEN 'service' ELSE 'product' END)::public.seller_mode
         AND public._cs_in_scope(a, st.country_code, g.id, st.city_id)
         AND s.owner_id <> a.agent_user_id
    ), filtered AS (
      SELECT b.*, p.display_name AS pname, u.email::text AS uemail
        FROM base b JOIN public.profiles p ON p.id = b.uid LEFT JOIN auth.users u ON u.id = b.uid
       WHERE v_q IS NULL OR b.store ILIKE '%'||v_q||'%' OR p.display_name ILIKE '%'||v_q||'%' OR u.email ILIKE '%'||v_q||'%'
          OR b.cname ILIKE '%'||v_q||'%' OR b.slug ILIKE '%'||v_q||'%'
    )
    SELECT f.uid, p_directory, coalesce(nullif(f.pname, ''), f.store), f.uemail, f.whatsapp_e164, f.store, f.slug, f.sstatus, f.verified,
           f.cc, f.rname, f.cname, coalesce(btrim(f.bio), '') <> '', f.avatar_media_id IS NOT NULL, f.cover_media_id IS NOT NULL, f.cid IS NOT NULL,
           CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'published')
                ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'published') END,
           CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'draft')
                ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'draft') END,
           CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'rejected')
                ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'rejected') END,
           f.joined, lc.created_at, lc.outcome, lc.channel, count(*) OVER ()
      FROM filtered f
      LEFT JOIN LATERAL (SELECT l.created_at, l.outcome, l.channel FROM public.customer_service_contact_logs l
                          WHERE l.target_user_id = f.uid ORDER BY l.created_at DESC LIMIT 1) lc ON true
     ORDER BY lc.created_at NULLS FIRST, f.joined DESC
     LIMIT p_limit OFFSET p_offset;
  ELSE
    RETURN QUERY
    WITH base AS (
      SELECT p.id AS uid, p.display_name AS pname, p.phone AS pphone, p.created_at AS joined, loc.country_code AS cc, loc.region_id AS rid, loc.city_id AS cid
        FROM public.profiles p
        CROSS JOIN LATERAL public._cs_account_location(p.id) loc
       WHERE NOT EXISTS (SELECT 1 FROM public.sellers s WHERE s.owner_id = p.id)
         AND NOT EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p.id)
         AND p.id <> a.agent_user_id
         AND public._cs_in_scope(a, loc.country_code, loc.region_id, loc.city_id)
    ), filtered AS (
      SELECT b.*, u.email::text AS uemail, c.name AS cname, g.name AS rname
        FROM base b LEFT JOIN auth.users u ON u.id = b.uid
        LEFT JOIN public.cities c ON c.id = b.cid LEFT JOIN public.regions g ON g.id = b.rid
       WHERE v_q IS NULL OR b.pname ILIKE '%'||v_q||'%' OR u.email ILIKE '%'||v_q||'%' OR c.name ILIKE '%'||v_q||'%'
    )
    SELECT f.uid, p_directory, coalesce(nullif(f.pname, ''), split_part(f.uemail, '@', 1)), f.uemail, f.pphone,
           NULL::text, NULL::text, NULL::text, NULL::boolean, f.cc, f.rname, f.cname,
           false, false, false, f.cid IS NOT NULL, 0::bigint, 0::bigint, 0::bigint,
           f.joined, lc.created_at, lc.outcome, lc.channel, count(*) OVER ()
      FROM filtered f
      LEFT JOIN LATERAL (SELECT l.created_at, l.outcome, l.channel FROM public.customer_service_contact_logs l
                          WHERE l.target_user_id = f.uid ORDER BY l.created_at DESC LIMIT 1) lc ON true
     ORDER BY lc.created_at NULLS FIRST, f.joined DESC
     LIMIT p_limit OFFSET p_offset;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public._cs_target_directory(a public.customer_service_assignments, p_target uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE v_mode public.seller_mode; v_cc text; v_rid uuid; v_cid uuid;
BEGIN
  IF p_target IS NULL OR p_target = a.agent_user_id THEN RETURN NULL; END IF;
  SELECT s.mode INTO v_mode FROM public.sellers s WHERE s.owner_id = p_target LIMIT 1;
  IF v_mode IS NULL AND EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p_target) THEN RETURN NULL; END IF;
  SELECT l.country_code, l.region_id, l.city_id INTO v_cc, v_rid, v_cid FROM public._cs_account_location(p_target) l;
  IF NOT public._cs_in_scope(a, v_cc, v_rid, v_cid) THEN RETURN NULL; END IF;
  RETURN CASE v_mode WHEN 'service' THEN 'service_provider' WHEN 'product' THEN 'product_merchant' ELSE 'customer' END;
END $$;
REVOKE ALL ON FUNCTION public._cs_target_directory(public.customer_service_assignments, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.customer_service_log_contact(p_target uuid, p_channel text, p_outcome text, p_template text DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments; v_dir text; v_id uuid;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;
  INSERT INTO public.customer_service_contact_logs (agent_user_id, target_user_id, directory, channel, template_key, outcome, note)
  VALUES (a.agent_user_id, p_target, v_dir, p_channel, nullif(btrim(p_template), ''), p_outcome, nullif(left(btrim(coalesce(p_note, '')), 1000), ''))
  RETURNING id INTO v_id;
  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.customer_service_contact_history(p_target uuid, p_limit integer DEFAULT 20)
RETURNS TABLE (id uuid, agent_name text, channel text, template_key text, outcome text, note text, created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF public._cs_target_directory(a, p_target) IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;
  RETURN QUERY
  SELECT l.id, p.display_name, l.channel, l.template_key, l.outcome, l.note, l.created_at
    FROM public.customer_service_contact_logs l LEFT JOIN public.profiles p ON p.id = l.agent_user_id
   WHERE l.target_user_id = p_target ORDER BY l.created_at DESC LIMIT least(greatest(coalesce(p_limit, 20), 1), 100);
END $$;

REVOKE ALL ON FUNCTION public.admin_set_customer_service_assignment(uuid, text[], uuid[], uuid[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_revoke_customer_service_assignment(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_list_customer_service_assignments() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.my_customer_service_assignment() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_directory(text, text, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_log_contact(uuid, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_contact_history(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_customer_service_assignment(uuid, text[], uuid[], uuid[], text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_revoke_customer_service_assignment(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_list_customer_service_assignments() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.my_customer_service_assignment() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_directory(text, text, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_log_contact(uuid, text, text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_contact_history(uuid, integer) TO authenticated, service_role;