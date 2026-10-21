-- Store an administrator-selected visual identity for each plan.
ALTER TABLE public.plans
  ADD COLUMN IF NOT EXISTS icon_key text NOT NULL DEFAULT 'package';

ALTER TABLE public.plans
  ADD CONSTRAINT plans_icon_key_check
  CHECK (icon_key IN (
    'package','boxes','package-check','building','gem','crown',
    'wrench','paintbrush','hard-hat','briefcase','sparkles','scissors'
  ));

COMMENT ON COLUMN public.plans.icon_key IS
  'Lucide icon key selected in Command Center; product plans use product icon keys and service plans use service icon keys.';


-- Public product cards may show a seller's current plan mark without exposing
-- subscription/payment records or granting public table access.
CREATE OR REPLACE FUNCTION public.public_active_seller_plan_marks(p_seller_ids uuid[])
RETURNS TABLE(seller_id uuid, plan_name text, icon_key text)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT DISTINCT ON (ss.seller_id)
    ss.seller_id, p.name, p.icon_key
  FROM public.seller_subscriptions ss
  JOIN public.plans p ON p.id = ss.plan_id
  WHERE ss.seller_id = ANY(coalesce(p_seller_ids, ARRAY[]::uuid[]))
    AND ss.status = 'active'
    AND ss.starts_at <= now()
    AND ss.expires_at > now()
    AND p.is_active = true
  ORDER BY ss.seller_id, ss.expires_at DESC, ss.created_at DESC;
$$;

REVOKE ALL ON FUNCTION public.public_active_seller_plan_marks(uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_active_seller_plan_marks(uuid[]) TO anon, authenticated, service_role;
