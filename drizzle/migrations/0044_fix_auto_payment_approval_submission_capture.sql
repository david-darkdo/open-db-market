-- 0044_fix_auto_payment_approval_submission_capture.sql
-- Ensure every newly inserted payment submission captures the authoritative
-- automatic-approval setting at creation time. The previous implementation
-- created every submission with the default approval_source='manual' and left
-- auto_approval_eligible_at NULL, so the worker correctly ignored it.

CREATE OR REPLACE FUNCTION public.capture_payment_auto_approval_settings()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cfg jsonb;
  v_enabled boolean;
  v_duration integer;
  v_started_at timestamptz;
BEGIN
  v_cfg := public.get_payment_auto_approval_config();
  v_enabled := coalesce((v_cfg->>'enabled')::boolean, false);
  v_duration := coalesce((v_cfg->>'duration_seconds')::integer, 70);
  v_started_at := coalesce(NEW.processing_started_at, now());

  IF v_enabled THEN
    IF v_duration <= 0 OR v_duration > 604800 THEN
      RAISE EXCEPTION 'INVALID_AUTO_APPROVAL_DURATION';
    END IF;

    NEW.processing_started_at := v_started_at;
    NEW.approval_source := 'automatic';
    NEW.auto_approval_duration_seconds := v_duration;
    NEW.auto_approval_eligible_at := v_started_at + make_interval(secs => v_duration);
    NEW.auto_activate_at := NEW.auto_approval_eligible_at;
  ELSE
    NEW.approval_source := 'manual';
    NEW.auto_approval_duration_seconds := NULL;
    NEW.auto_approval_eligible_at := NULL;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_capture_payment_auto_approval_settings
  ON public.payment_submissions;

CREATE TRIGGER trg_capture_payment_auto_approval_settings
BEFORE INSERT ON public.payment_submissions
FOR EACH ROW
EXECUTE FUNCTION public.capture_payment_auto_approval_settings();

REVOKE ALL ON FUNCTION public.capture_payment_auto_approval_settings() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.capture_payment_auto_approval_settings() TO service_role;

-- The administrator requested a 30-second test configuration.
UPDATE public.app_settings
SET value = jsonb_set(
  jsonb_set(
    jsonb_set(
      jsonb_set(
        jsonb_set(coalesce(value, '{}'::jsonb), '{enabled}', 'true'::jsonb, true),
        '{duration_seconds}', '30'::jsonb, true
      ),
      '{hours}', '0'::jsonb, true
    ),
    '{minutes}', '0'::jsonb, true
  ),
  '{seconds}', '30'::jsonb, true
) || jsonb_build_object('updated_at', now()),
updated_at = now()
WHERE key = 'payment_auto_approval';

-- Reclassify the known latest test submission created before the trigger existed.
UPDATE public.payment_submissions
SET approval_source = 'automatic',
    auto_approval_duration_seconds = 30,
    auto_approval_eligible_at = coalesce(processing_started_at, created_at) + interval '30 seconds',
    auto_activate_at = coalesce(processing_started_at, created_at) + interval '30 seconds',
    updated_at = now()
WHERE id = 'cc72b58f-08ee-459e-87da-6154202e12de'
  AND status IN ('processing', 'pending', 'awaiting_approval')
  AND approval_source = 'manual';

NOTIFY pgrst, 'reload schema';
