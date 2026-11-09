-- Keep showroom profile edits independent from product publication requirements.
-- listings_guard previously revalidated required product attributes on every authenticated
-- update to an already-published listing. storefront_reindex updates listing timestamps
-- after showroom edits, which incorrectly blocked profile saves for older/incomplete listings.
DO $$
DECLARE
  v_definition text;
  v_old text := 'if becoming_published or auth.uid() is not null then';
  v_new text := 'if becoming_published or (auth.uid() is not null and (new.category_id is distinct from old.category_id or new.subcategory_id is distinct from old.subcategory_id or new.catalogue_family_id is distinct from old.catalogue_family_id)) then';
BEGIN
  SELECT pg_get_functiondef('public.listings_guard()'::regprocedure) INTO v_definition;
  IF position(v_old in v_definition) = 0 THEN
    RAISE EXCEPTION 'Expected listings_guard validation condition was not found; refusing unsafe patch';
  END IF;
  v_definition := replace(v_definition, v_old, v_new);
  EXECUTE v_definition;
END $$;
