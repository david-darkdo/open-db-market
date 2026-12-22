-- Product-card promotion visuals are owned exclusively by the PPC tuner.
-- Subscription plans remain intact for entitlements and account UI, but never
-- contribute product-card badges/rings. Keep the existing RPC signature so
-- all current product-feed callers remain compatible.
CREATE OR REPLACE FUNCTION public.public_active_seller_plan_marks(p_seller_ids uuid[])
RETURNS TABLE(seller_id uuid, plan_name text, icon_key text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  WITH target_ids AS (
    SELECT DISTINCT unnest(coalesce(p_seller_ids, ARRAY[]::uuid[])) AS seller_id
  ),
  promo_badges AS (
    SELECT
      sap.seller_id,
      sap.tier_label AS plan_name,
      coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key,
      sap.updated_at AS sort_at
    FROM public.seller_account_promotions sap
    JOIN public.sellers s ON s.id = sap.seller_id
    JOIN public.wallets w ON w.user_id = sap.user_id
    WHERE sap.seller_id IN (SELECT seller_id FROM target_ids)
      AND s.status = 'active'
      AND sap.status = 'active'
      AND w.status = 'active'
      AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
      AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
  )
  SELECT DISTINCT ON (p.seller_id)
    p.seller_id, p.plan_name, p.icon_key
  FROM promo_badges p
  ORDER BY p.seller_id, p.sort_at DESC;
$function$;

REVOKE ALL ON FUNCTION public.public_active_seller_plan_marks(uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.public_active_seller_plan_marks(uuid[]) TO anon, authenticated, service_role;
