-- Migration 0059: Google Authentication & User Profile Enhancement
-- Ensures new Google OAuth accounts receive full name in profiles, preserves existing data and wallet creation triggers

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
AS $function$
DECLARE
  v_ref_code text;
  v_method text;
  v_mkt_code text;
  v_mp public.marketer_profiles;
  v_contract public.marketer_contracts;
  v_existing_ref_user uuid;
  v_display_name text;
BEGIN
  -- Resolve display_name checking display_name, full_name, name (from Google OAuth), then email username
  v_display_name := coalesce(
    nullif(btrim(NEW.raw_user_meta_data->>'display_name'), ''),
    nullif(btrim(NEW.raw_user_meta_data->>'full_name'), ''),
    nullif(btrim(NEW.raw_user_meta_data->>'name'), ''),
    split_part(NEW.email, '@', 1)
  );

  INSERT INTO public.profiles (id, display_name)
  VALUES (
    NEW.id,
    v_display_name
  )
  ON CONFLICT (id) DO UPDATE
    SET display_name = EXCLUDED.display_name
    WHERE profiles.display_name IS NULL OR profiles.display_name = '';

  -- Preserve Phase 3 referral_code flow intact
  v_ref_code := btrim(coalesce(NEW.raw_user_meta_data->>'referral_code', ''));
  v_method := CASE WHEN NEW.raw_user_meta_data->>'referral_method' IN ('link', 'manual_code')
                   THEN NEW.raw_user_meta_data->>'referral_method'
                   ELSE 'link' END;

  IF v_ref_code <> '' THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.commit_referral_attribution(NEW.id, v_ref_code, v_method, NULL, NULL);
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  -- Phase 5 marketer attribution capture (isolated from referral_attributions)
  v_mkt_code := upper(btrim(coalesce(NEW.raw_user_meta_data->>'marketer_code', '')));
  IF v_mkt_code <> '' THEN
    BEGIN
      SELECT * INTO v_mp
      FROM public.marketer_profiles
      WHERE upper(acquisition_code) = v_mkt_code
        AND status = 'active';

      IF v_mp.id IS NOT NULL AND v_mp.user_id <> NEW.id THEN
        PERFORM public._sync_marketer_contract_expiry(v_mp.id);
        SELECT * INTO v_contract
        FROM public.marketer_contracts
        WHERE marketer_id = v_mp.id AND status = 'active' AND ends_at > now()
        ORDER BY period_number DESC
        LIMIT 1;

        SELECT referrer_user_id INTO v_existing_ref_user
        FROM public.referral_attributions
        WHERE referred_user_id = NEW.id;

        INSERT INTO public.marketer_user_attributions (
          user_id, marketer_id, contract_id, acquisition_code_used, source, state, separate_referrer_user_id
        ) VALUES (
          NEW.id,
          v_mp.id,
          v_contract.id,
          v_mp.acquisition_code,
          CASE WHEN NEW.raw_user_meta_data->>'marketer_source' = 'manual_code' THEN 'manual_code' ELSE 'link' END,
          'captured',
          v_existing_ref_user
        )
        ON CONFLICT (user_id) DO NOTHING;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  RETURN NEW;
END;
$function$;

NOTIFY pgrst, 'reload schema';
