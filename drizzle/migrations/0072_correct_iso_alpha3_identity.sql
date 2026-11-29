-- 0072: ISO alpha-3 values must never be inferred from alpha-2 country codes.
UPDATE public.countries SET iso_alpha3 = NULL
WHERE iso_alpha3 IS NOT NULL AND length(iso_alpha3) <> 3;