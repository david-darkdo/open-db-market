-- 0063_customer_service_inspection_phone_regex_correction.sql
-- Idempotent repair for the initial 0062 deployment's escaped E.164 pattern.
DO $$
DECLARE v_definition text;
BEGIN
  SELECT pg_get_functiondef('public.customer_service_record_inspection(uuid,jsonb,text[],text)'::regprocedure)
    INTO v_definition;
  v_definition := replace(v_definition, repeat(chr(92), 2) || '+[1-9]', chr(92) || '+[1-9]');
  EXECUTE v_definition;
END
$$;
DO $$
BEGIN
  IF NOT ('+2348031234567' ~ '^\+[1-9][0-9]{7,14}$') THEN
    RAISE EXCEPTION 'E164_VALIDATION_SELF_TEST_FAILED';
  END IF;
  IF ('08031234567' ~ '^\+[1-9][0-9]{7,14}$') THEN
    RAISE EXCEPTION 'LOCAL_PHONE_SHOULD_NOT_PASS_E164';
  END IF;
END
$$;
