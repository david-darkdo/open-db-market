-- 0110_widen_sink_stainless_material_option.sql
-- Purpose: Add general 'Stainless Steel' material option to sink family materials
-- so stainless sinks without verified steel grade (e.g. SUS 304 vs 201) are never forced to guess.

UPDATE public.attribute_definitions
SET options = array_append(options, 'Stainless Steel')
WHERE category_id = '70db7f5e-f0eb-4599-a790-135c63ea69b5'
  AND key IN ('ssink_material', 'dsink_material', 'tsink_material', 'smsink_material')
  AND NOT ('Stainless Steel' = ANY(options));
