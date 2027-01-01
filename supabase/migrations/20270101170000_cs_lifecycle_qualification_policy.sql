-- Customer Service lifecycle qualification correction (2027-01-01)
-- Legacy seller_subscriptions are retired and must never grant lifecycle access.
-- Sleeping inventory does not satisfy Product Activation readiness.
-- Keep Showroom Active remains a valid explicit override while enabled.
-- Recalculate all existing accounts through the authoritative lifecycle evaluator.

DO $migration$
DECLARE
  v_def text;
  v_start integer;
  v_end integer;
  v_old text;
BEGIN
  v_def := pg_get_functiondef('public._cs_evaluate_account_state(uuid,jsonb)'::regprocedure);

  v_old := '  v_count_sleeping := coalesce((v_cfg->''product_activation''->>''count_sleeping_toward_readiness'')::boolean, true);';
  IF position(v_old in v_def) = 0 THEN RAISE EXCEPTION 'Expected sleeping-count evaluator clause not found; aborting'; END IF;
  v_def := replace(v_def, v_old, '  v_count_sleeping := false;');

  v_start := position(E'  SELECT EXISTS (\n    SELECT 1 FROM public.seller_subscriptions' in v_def);
  IF v_start = 0 THEN RAISE EXCEPTION 'Legacy subscription evaluator query not found; aborting'; END IF;
  v_end := position(E'  ) INTO v_has_legacy_paid_sub;' in substring(v_def from v_start));
  IF v_end = 0 THEN RAISE EXCEPTION 'Legacy subscription evaluator query terminator not found; aborting'; END IF;
  v_end := v_start + v_end + length(E'  ) INTO v_has_legacy_paid_sub;') - 1;
  v_def := overlay(v_def placing '  SELECT false INTO v_has_legacy_paid_sub;' from v_start for v_end - v_start + 1);

  v_old := '    OR (v_allow_legacy_exception AND (v_is_protected_sub OR v_has_legacy_paid_sub));';
  IF position(v_old in v_def) = 0 THEN RAISE EXCEPTION 'Legacy subscription wallet bypass clause not found; aborting'; END IF;
  v_def := replace(v_def, v_old, '    OR (v_allow_legacy_exception AND v_is_protected_sub);');
  EXECUTE v_def;
END
$migration$;

UPDATE public.cs_lifecycle_settings
SET config = jsonb_set(coalesce(config, '{}'::jsonb),
                       '{product_activation,count_sleeping_toward_readiness}',
                       'false'::jsonb, true),
    version = version + 1,
    updated_reason = 'Sleeping inventory excluded from Product Activation; legacy seller subscriptions retired'
WHERE is_active = true;

CREATE TABLE IF NOT EXISTS public.cs_lifecycle_trigger_errors (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  trigger_table text NOT NULL,
  operation text NOT NULL,
  owner_id uuid,
  sqlstate text,
  error_message text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.cs_lifecycle_trigger_errors ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cs_lifecycle_trigger_errors FROM anon, authenticated;
GRANT SELECT, INSERT ON public.cs_lifecycle_trigger_errors TO service_role;

DO $trigger$
DECLARE
  v_def text;
  v_old text := E'EXCEPTION WHEN OTHERS THEN\n  -- Never block a primary storefront/listing/payment transaction if CS async metrics hit a lock edge\n  RETURN NULL;';
  v_new text := E'EXCEPTION WHEN OTHERS THEN\n  BEGIN\n    INSERT INTO public.cs_lifecycle_trigger_errors (trigger_table, operation, owner_id, sqlstate, error_message)\n    VALUES (TG_TABLE_NAME, TG_OP, v_owner_id, SQLSTATE, SQLERRM);\n  EXCEPTION WHEN OTHERS THEN\n    NULL;\n  END;\n  RETURN NULL;';
BEGIN
  v_def := pg_get_functiondef('public.trg_cs_reeval_dispatch()'::regprocedure);
  IF position(v_old in v_def) = 0 THEN RAISE EXCEPTION 'Expected lifecycle trigger exception handler not found; aborting'; END IF;
  EXECUTE replace(v_def, v_old, v_new);
END
$trigger$;

BEGIN;
SELECT set_config('app.subscription_activation','true',true);
UPDATE public.seller_subscriptions
SET status='cancelled'::public.subscription_status,
    ended_at=now(),
    cancelled_at=coalesce(cancelled_at,now()),
    cancel_at_period_end=false,
    change_reason=concat_ws('; ', nullif(change_reason,''), 'Legacy subscription system retired 2027-01-01; no longer grants platform access')
WHERE status='active'::public.subscription_status;
COMMIT;

SELECT public.cs_evaluate_all_businesses(false, 'lifecycle_policy_correction_2027_01_01');
