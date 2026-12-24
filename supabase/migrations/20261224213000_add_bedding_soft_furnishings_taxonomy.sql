-- Bedding & soft furnishings taxonomy and category-specific product attributes.
-- Idempotent. Adds catalogue data only; does not alter existing listings or business logic.

DO $$
DECLARE
  v_niche uuid;
  v_category uuid;
  v_sub uuid;
  v_sort integer;
  r record;
BEGIN
  SELECT id INTO v_niche FROM public.niches
  WHERE slug = 'furniture-home' AND is_active = true LIMIT 1;
  IF v_niche IS NULL THEN
    RAISE EXCEPTION 'Active Furniture & Home Decor niche (furniture-home) not found';
  END IF;

  SELECT id INTO v_category FROM public.categories
  WHERE niche_id = v_niche AND slug = 'bedding-bed-linen' LIMIT 1;

  IF v_category IS NULL THEN
    SELECT COALESCE(MAX(sort_order),0)+1 INTO v_sort FROM public.categories WHERE niche_id=v_niche;
    INSERT INTO public.categories(niche_id,name,slug,is_active,sort_order)
    VALUES(v_niche,'Bedding & Bed Linen','bedding-bed-linen',true,v_sort)
    RETURNING id INTO v_category;
  ELSE
    UPDATE public.categories SET name='Bedding & Bed Linen',is_active=true,updated_at=now()
    WHERE id=v_category;
  END IF;

  FOR r IN SELECT * FROM (VALUES
    ('Duvets & Duvet Inserts','duvets-duvet-inserts',1),
    ('Duvet Covers','duvet-covers',2),
    ('Comforters & Bed Covers','comforters-bed-covers',3),
    ('Quilts & Coverlets','quilts-coverlets',4),
    ('Bedspreads & Bed Runners','bedspreads-bed-runners',5),
    ('Blankets & Throws','blankets-throws',6),
    ('Pillows & Cushions','pillows-cushions',7),
    ('Pillowcases & Pillow Covers','pillowcases-pillow-covers',8),
    ('Bedsheets & Sheet Sets','bedsheets-sheet-sets',9),
    ('Mattress & Pillow Protectors','mattress-pillow-protectors',10),
    ('Bedside & Bedroom Mats','bedside-bedroom-mats',11)
  ) AS x(name,slug,sort_order)
  LOOP
    SELECT id INTO v_sub FROM public.subcategories
    WHERE category_id=v_category AND slug=r.slug LIMIT 1;
    IF v_sub IS NULL THEN
      INSERT INTO public.subcategories(category_id,name,slug,is_active,sort_order)
      VALUES(v_category,r.name,r.slug,true,r.sort_order) RETURNING id INTO v_sub;
    ELSE
      UPDATE public.subcategories SET name=r.name,is_active=true,sort_order=r.sort_order,updated_at=now()
      WHERE id=v_sub;
    END IF;
  END LOOP;

  -- Family groups: meaningful product distinctions, not seller fulfilment modes.
  INSERT INTO public.catalogue_families(category_id,subcategory_id,name,slug,is_active,sort_order)
  SELECT v_category,s.id,f.name,f.slug,true,f.pos
  FROM (VALUES
    ('duvets-duvet-inserts','Cotton-Filled Duvets','cotton-filled-duvets',1),
    ('duvets-duvet-inserts','Polyester & Microfiber Duvets','polyester-microfiber-duvets',2),
    ('duvets-duvet-inserts','Down, Feather & Wool Duvets','down-feather-wool-duvets',3),
    ('duvet-covers','Cotton Duvet Covers','cotton-duvet-covers',1),
    ('duvet-covers','Satin & Microfiber Duvet Covers','satin-microfiber-duvet-covers',2),
    ('duvet-covers','Printed & Reversible Duvet Covers','printed-reversible-duvet-covers',3),
    ('comforters-bed-covers','Filled Comforters','filled-comforters',1),
    ('comforters-bed-covers','Quilted Comforters','quilted-comforters',2),
    ('comforters-bed-covers','Reversible & Decorative Bed Covers','reversible-decorative-bed-covers',3),
    ('quilts-coverlets','Cotton & Patchwork Quilts','cotton-patchwork-quilts',1),
    ('quilts-coverlets','Embroidered & Decorative Quilts','embroidered-decorative-quilts',2),
    ('quilts-coverlets','Coverlets','coverlets',3),
    ('bedspreads-bed-runners','Bedspreads','bedspreads',1),
    ('bedspreads-bed-runners','Bed Runners','bed-runners',2),
    ('blankets-throws','Cotton & Woven Blankets','cotton-woven-blankets',1),
    ('blankets-throws','Fleece & Microfiber Blankets','fleece-microfiber-blankets',2),
    ('blankets-throws','Throws & Decorative Blankets','throws-decorative-blankets',3),
    ('pillows-cushions','Sleeping Pillows','sleeping-pillows',1),
    ('pillows-cushions','Decorative Cushions','decorative-cushions',2),
    ('pillows-cushions','Body, Bolster & Specialty Pillows','body-bolster-specialty-pillows',3),
    ('pillowcases-pillow-covers','Standard Pillowcases','standard-pillowcases',1),
    ('pillowcases-pillow-covers','Oxford Pillowcases & Shams','oxford-pillowcases-shams',2),
    ('pillowcases-pillow-covers','Decorative Pillow Covers','decorative-pillow-covers',3),
    ('bedsheets-sheet-sets','Flat & Fitted Sheets','flat-fitted-sheets',1),
    ('bedsheets-sheet-sets','Cotton & Printed Sheet Sets','cotton-printed-sheet-sets',2),
    ('bedsheets-sheet-sets','Luxury Sheet Sets','luxury-sheet-sets',3),
    ('mattress-pillow-protectors','Mattress Protectors','mattress-protectors',1),
    ('mattress-pillow-protectors','Pillow Protectors','pillow-protectors',2),
    ('mattress-pillow-protectors','Mattress Toppers','mattress-toppers',3),
    ('bedside-bedroom-mats','Bedside & Foot Mats','bedside-foot-mats',1),
    ('bedside-bedroom-mats','Non-Slip & Memory Foam Mats','non-slip-memory-foam-mats',2),
    ('bedside-bedroom-mats','Bedroom Rugs','bedroom-rugs',3)
  ) AS f(sub_slug,name,slug,pos)
  JOIN public.subcategories s ON s.category_id=v_category AND s.slug=f.sub_slug
  ON CONFLICT(category_id,slug) DO UPDATE SET
    subcategory_id=EXCLUDED.subcategory_id,name=EXCLUDED.name,is_active=true,
    sort_order=EXCLUDED.sort_order,updated_at=now();

  -- Attribute definitions are scoped to subcategory so the listing form can render
  -- only relevant fields. Optional fields remain optional for made-to-order listings.
  FOR r IN SELECT * FROM (VALUES
    ('duvets-duvet-inserts','bed_size','Bed size','select',ARRAY['Single','Double','Queen','King','Super King','Custom'],NULL,true,1,'Standard bed size; choose Custom when made to measure.'),
    ('duvets-duvet-inserts','filling_material','Filling material','select',ARRAY['Cotton','Polyester Fiber','Microfiber','Down','Feather','Wool','Other'],NULL,true,2,'Material inside the duvet.'),
    ('duvets-duvet-inserts','outer_fabric','Outer fabric','select',ARRAY['Cotton','Polyester','Microfiber','Cotton Blend','Other'],NULL,false,3,NULL),
    ('duvets-duvet-inserts','filling_weight','Filling weight','number',NULL,'g',false,4,'Numeric weight of filling; enter grams.'),
    ('duvets-duvet-inserts','warmth_level','Warmth level','select',ARRAY['Lightweight','Medium','Warm','Extra Warm'],NULL,false,5,NULL),
    ('duvets-duvet-inserts','construction','Construction','select',ARRAY['Quilted','Box-Stitched','Channel-Stitched','Other'],NULL,false,6,NULL),
    ('duvets-duvet-inserts','season','Season','select',ARRAY['Summer/Lightweight','All-Season','Cold Weather'],NULL,false,7,NULL),
    ('duvets-duvet-inserts','hypoallergenic','Hypoallergenic','boolean',NULL,NULL,false,8,NULL),
    ('duvet-covers','bed_size','Bed size','select',ARRAY['Single','Double','Queen','King','Super King','Custom'],NULL,true,1,NULL),
    ('duvet-covers','fabric','Fabric material','select',ARRAY['Cotton','Satin','Polyester','Microfiber','Linen','Cotton Blend','Other'],NULL,true,2,NULL),
    ('duvet-covers','thread_count','Thread count','number',NULL,'threads/in²',false,3,'Optional; use only when supplied by manufacturer.'),
    ('duvet-covers','closure','Closure type','select',ARRAY['Zipper','Buttons','Ties','Envelope'],NULL,false,4,NULL),
    ('duvet-covers','reversible','Reversible','boolean',NULL,NULL,false,5,NULL),
    ('duvet-covers','set_contents','Set contents','select',ARRAY['Cover Only','Cover + 1 Pillowcase','Cover + 2 Pillowcases','Complete Bedding Set'],NULL,false,6,NULL),
    ('comforters-bed-covers','bed_size','Bed size','select',ARRAY['Single','Double','Queen','King','Super King','Custom'],NULL,true,1,NULL),
    ('comforters-bed-covers','outer_fabric','Outer fabric','select',ARRAY['Cotton','Polyester','Microfiber','Satin','Cotton Blend','Other'],NULL,false,2,NULL),
    ('comforters-bed-covers','filling_material','Filling material','select',ARRAY['Cotton','Polyester Fiber','Microfiber','Down','Feather','Wool','None','Other'],NULL,false,3,NULL),
    ('comforters-bed-covers','thickness','Thickness','select',ARRAY['Light','Medium','Thick'],NULL,false,4,NULL),
    ('comforters-bed-covers','reversible','Reversible','boolean',NULL,NULL,false,5,NULL),
    ('quilts-coverlets','bed_size','Bed size','select',ARRAY['Single','Double','Queen','King','Super King','Custom'],NULL,true,1,NULL),
    ('quilts-coverlets','fabric','Fabric material','select',ARRAY['Cotton','Polyester','Cotton Blend','Other'],NULL,false,2,NULL),
    ('quilts-coverlets','filling_material','Filling material','select',ARRAY['Cotton','Polyester','Wool','None','Other'],NULL,false,3,NULL),
    ('quilts-coverlets','stitching_style','Stitching style','select',ARRAY['Patchwork','Quilted','Embroidered','Channel-Stitched','Other'],NULL,false,4,NULL),
    ('bedspreads-bed-runners','bed_size','Bed size','select',ARRAY['Single','Double','Queen','King','Super King','Custom'],NULL,false,1,NULL),
    ('bedspreads-bed-runners','fabric','Fabric material','select',ARRAY['Cotton','Polyester','Satin','Velvet','Cotton Blend','Other'],NULL,false,2,NULL),
    ('bedspreads-bed-runners','piece_type','Piece type','select',ARRAY['Bedspread','Bed Runner'],NULL,true,3,NULL),
    ('blankets-throws','size','Size','select',ARRAY['Throw','Single','Double','Queen','King','Custom'],NULL,true,1,NULL),
    ('blankets-throws','material','Material','select',ARRAY['Cotton','Fleece','Microfiber','Wool','Acrylic','Knitted','Other'],NULL,true,2,NULL),
    ('blankets-throws','weight_gsm','Fabric weight','number',NULL,'GSM',false,3,'Grams per square metre, if known.'),
    ('blankets-throws','thickness','Thickness','select',ARRAY['Light','Medium','Thick'],NULL,false,4,NULL),
    ('pillows-cushions','pillow_type','Pillow type','select',ARRAY['Sleeping','Decorative','Body','Bolster','Baby','Other'],NULL,true,1,NULL),
    ('pillows-cushions','filling_material','Filling material','select',ARRAY['Cotton','Polyester Fiber','Memory Foam','Down','Feather','Latex','Other'],NULL,true,2,NULL),
    ('pillows-cushions','pillow_size','Pillow size','select',ARRAY['Standard','Queen','King','Square','Rectangular','Body','Custom'],NULL,false,3,NULL),
    ('pillows-cushions','firmness','Firmness','select',ARRAY['Soft','Medium','Firm'],NULL,false,4,NULL),
    ('pillows-cushions','cover_removable','Removable cover','boolean',NULL,NULL,false,5,NULL),
    ('pillowcases-pillow-covers','pillow_size','Pillow size','select',ARRAY['Standard','Queen','King','Square','Rectangular','Body','Custom'],NULL,true,1,NULL),
    ('pillowcases-pillow-covers','fabric','Fabric material','select',ARRAY['Cotton','Satin','Polyester','Microfiber','Linen','Other'],NULL,true,2,NULL),
    ('pillowcases-pillow-covers','closure','Closure type','select',ARRAY['Envelope','Zipper','Buttons','Open End'],NULL,false,3,NULL),
    ('pillowcases-pillow-covers','case_style','Case style','select',ARRAY['Standard','Oxford','Pillow Sham','Decorative Cover'],NULL,false,4,NULL),
    ('bedsheets-sheet-sets','bed_size','Bed size','select',ARRAY['Single','Double','Queen','King','Super King','Custom'],NULL,true,1,NULL),
    ('bedsheets-sheet-sets','sheet_type','Sheet type','select',ARRAY['Flat','Fitted','Sheet Set'],NULL,true,2,NULL),
    ('bedsheets-sheet-sets','fabric','Fabric material','select',ARRAY['Cotton','Polyester','Microfiber','Satin','Linen','Cotton Blend','Other'],NULL,true,3,NULL),
    ('bedsheets-sheet-sets','thread_count','Thread count','number',NULL,'threads/in²',false,4,NULL),
    ('bedsheets-sheet-sets','mattress_depth','Mattress depth','number',NULL,'cm',false,5,'Relevant to fitted sheets.'),
    ('bedsheets-sheet-sets','pieces_in_set','Pieces in set','number',NULL,'pieces',false,6,NULL),
    ('mattress-pillow-protectors','protector_type','Protector type','select',ARRAY['Mattress Protector','Pillow Protector','Mattress Topper'],NULL,true,1,NULL),
    ('mattress-pillow-protectors','size','Size','select',ARRAY['Single','Double','Queen','King','Super King','Standard Pillow','King Pillow','Custom'],NULL,true,2,NULL),
    ('mattress-pillow-protectors','material','Material','select',ARRAY['Cotton','Polyester','Microfiber','Bamboo Blend','Memory Foam','Other'],NULL,false,3,NULL),
    ('mattress-pillow-protectors','waterproof','Waterproof','boolean',NULL,NULL,false,4,NULL),
    ('bedside-bedroom-mats','mat_type','Mat type','select',ARRAY['Bedside Mat','Foot Mat','Bedroom Rug'],NULL,true,1,NULL),
    ('bedside-bedroom-mats','length','Length','number',NULL,'cm',true,2,NULL),
    ('bedside-bedroom-mats','width','Width','number',NULL,'cm',true,3,NULL),
    ('bedside-bedroom-mats','thickness','Thickness','number',NULL,'cm',false,4,NULL),
    ('bedside-bedroom-mats','material','Material','select',ARRAY['Cotton','Polyester','Microfiber','Memory Foam','Other'],NULL,true,5,NULL),
    ('bedside-bedroom-mats','backing','Backing','select',ARRAY['Non-Slip','Rubber','Fabric','None'],NULL,false,6,NULL),
    ('bedside-bedroom-mats','shape','Shape','select',ARRAY['Rectangular','Round','Oval','Custom'],NULL,false,7,NULL)
  ) AS a(sub_slug,attr_key,label,data_type,options,unit,is_required,sort_order,help_text)
  LOOP
    SELECT id INTO v_sub FROM public.subcategories
    WHERE category_id=v_category AND slug=r.sub_slug LIMIT 1;
    INSERT INTO public.attribute_definitions
      (category_id,subcategory_id,key,label,data_type,options,unit,is_required,is_filterable,sort_order,help_text,is_active)
    VALUES
      (v_category,v_sub,replace(r.sub_slug,'-','_') || '_' || r.attr_key,r.label,r.data_type::public.attr_type,r.options,r.unit,r.is_required,
       r.attr_key IN ('bed_size','fabric','material','filling_material','pillow_type','sheet_type','mat_type'),
       r.sort_order,r.help_text,true)
    ON CONFLICT (category_id,key)
    DO UPDATE SET label=EXCLUDED.label,data_type=EXCLUDED.data_type,options=EXCLUDED.options,
      unit=EXCLUDED.unit,is_required=EXCLUDED.is_required,is_filterable=EXCLUDED.is_filterable,
      sort_order=EXCLUDED.sort_order,help_text=EXCLUDED.help_text,is_active=true,updated_at=now();
  END LOOP;
END $$;

-- Common listing fulfilment fields are stored as subcategory attributes to keep
-- the catalogue's existing dynamic attribute pipeline in use.
DO $$
DECLARE v_category uuid; v_sub uuid; r record;
BEGIN
  SELECT id INTO v_category FROM public.categories WHERE slug='bedding-bed-linen' LIMIT 1;
  FOR r IN SELECT * FROM (VALUES
    ('duvets-duvet-inserts'),('duvet-covers'),('comforters-bed-covers'),
    ('quilts-coverlets'),('bedspreads-bed-runners'),('blankets-throws'),
    ('pillows-cushions'),('pillowcases-pillow-covers'),('bedsheets-sheet-sets'),
    ('mattress-pillow-protectors'),('bedside-bedroom-mats')
  ) AS x(slug)
  LOOP
    SELECT id INTO v_sub FROM public.subcategories WHERE category_id=v_category AND slug=r.slug LIMIT 1;
    INSERT INTO public.attribute_definitions
      (category_id,subcategory_id,key,label,data_type,options,is_required,is_filterable,sort_order,help_text,is_active)
    VALUES
      (v_category,v_sub,replace(r.slug,'-','_') || '_fulfilment_type','Fulfilment type','text',
       ARRAY['Ready-Made','Made-to-Order','Custom-Made'],false,false,90,
       'Whether this item is in stock, produced after ordering, or made to customer specifications.',true),
      (v_category,v_sub,replace(r.slug,'-','_') || '_production_time','Production time','text',
       ARRAY['Same Day','1–2 Days','3–5 Days','1 Week','Custom'],false,false,91,
       'Expected production lead time for made-to-order or custom products.',true),
      (v_category,v_sub,replace(r.slug,'-','_') || '_customisation_available','Customisation available','boolean',
       NULL,false,false,92,'Whether the buyer can select custom size, fabric, colour or design.',true)
    ON CONFLICT (category_id,key)
    DO UPDATE SET label=EXCLUDED.label,data_type=EXCLUDED.data_type,options=EXCLUDED.options,
      is_required=false,is_active=true,sort_order=EXCLUDED.sort_order,help_text=EXCLUDED.help_text,updated_at=now();
  END LOOP;
END $$;
