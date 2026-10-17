CREATE INDEX storefronts_name_fuzzy ON public.storefronts USING gin (lower(display_name) extensions.gin_trgm_ops);
CREATE INDEX services_title_fuzzy ON public.services USING gin (lower(title) extensions.gin_trgm_ops);
CREATE INDEX services_description_search ON public.services USING gin (to_tsvector('simple',coalesce(description,'')));
CREATE FUNCTION public.search_directory(p_query text DEFAULT '',p_kind text DEFAULT 'all',p_category text DEFAULT '',p_niche text DEFAULT '',p_city text DEFAULT '',p_limit integer DEFAULT 20,p_offset integer DEFAULT 0) RETURNS TABLE(kind text,id uuid,title text,slug text,seller_slug text,description text,city text,state text,amount numeric,currency_code text,score real,total_count bigint) LANGUAGE sql STABLE SET search_path=public,extensions AS $$
 WITH candidates AS (
 SELECT 'seller'::text kind,s.id,st.display_name title,st.slug,st.slug seller_slug,coalesce(st.bio,st.tagline,'') description,st.city,st.state,NULL::numeric amount,NULL::text currency_code,n.slug niche,''::text category,lower(concat_ws(' ',st.display_name,st.bio,st.city,st.state,st.country_code,n.name)) corpus,lower(st.display_name) key FROM public.storefronts st JOIN public.sellers s ON s.id=st.seller_id JOIN public.niches n ON n.id=s.niche_id WHERE s.status='active'
 UNION ALL SELECT 'service',sv.id,sv.title,sv.slug,st.slug,sv.description,sv.city,sv.state,sv.amount,sv.currency_code,n.slug,c.slug,lower(concat_ws(' ',sv.title,sv.description,st.display_name,sv.city,sv.state,sv.country_code,c.name,n.name)),lower(sv.title) FROM public.services sv JOIN public.sellers s ON s.id=sv.seller_id JOIN public.storefronts st ON st.seller_id=s.id JOIN public.categories c ON c.id=sv.category_id JOIN public.niches n ON n.id=c.niche_id WHERE sv.status='published' AND s.status='active'
 ), ranked AS (
 SELECT *, (CASE WHEN key=lower(btrim(p_query)) THEN 100 ELSE 0 END + CASE WHEN key LIKE lower(btrim(p_query))||'%' THEN 30 ELSE 0 END + 20*word_similarity(lower(btrim(p_query)),corpus))::real ranking FROM candidates WHERE (p_kind='all' OR kind=p_kind) AND (p_category='' OR category=p_category) AND (p_niche='' OR niche=p_niche) AND (p_city='' OR lower(city)=lower(p_city)) AND (btrim(p_query)='' OR corpus LIKE '%'||lower(btrim(p_query))||'%' OR lower(btrim(p_query)) <% corpus OR to_tsvector('simple',corpus) @@ websearch_to_tsquery('simple',p_query))
 ) SELECT kind,id,title,slug,seller_slug,description,city,state,amount,currency_code,ranking,count(*) OVER() FROM ranked ORDER BY ranking DESC,title,id LIMIT greatest(1,least(p_limit,50)) OFFSET greatest(0,p_offset)
$$;
REVOKE ALL ON FUNCTION public.search_directory(text,text,text,text,text,integer,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_directory(text,text,text,text,text,integer,integer) TO anon,authenticated,service_role;
CREATE FUNCTION public.catalogue_search_enrichment() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$ DECLARE family_text text; BEGIN
 SELECT name INTO family_text FROM public.catalogue_families WHERE id=NEW.catalogue_family_id;
 NEW.search_text := concat_ws(' ',NEW.search_text,lower(NEW.description),lower(family_text),NEW.origin_country,array_to_string(NEW.ships_to,' '));
 NEW.search_tsv := NEW.search_tsv || to_tsvector('simple',concat_ws(' ',NEW.description,family_text,NEW.origin_country,array_to_string(NEW.ships_to,' ')));
 RETURN NEW; END $$;
CREATE TRIGGER z_catalogue_search BEFORE INSERT OR UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.catalogue_search_enrichment();
CREATE FUNCTION public.taxonomy_image_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN IF NEW.image_media_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.media_assets WHERE id=NEW.image_media_id AND kind='image' AND provider='cloudinary') THEN RAISE EXCEPTION 'INVALID_CATALOGUE_IMAGE'; END IF; RETURN NEW; END $$;
CREATE TRIGGER categories_image_guard BEFORE INSERT OR UPDATE ON public.categories FOR EACH ROW EXECUTE FUNCTION public.taxonomy_image_guard();
CREATE TRIGGER attributes_image_guard BEFORE INSERT OR UPDATE ON public.attribute_definitions FOR EACH ROW EXECUTE FUNCTION public.taxonomy_image_guard();