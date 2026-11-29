-- 0078: Correct known ISO identifiers and country-specific administrative labels while the global gazetteer import is pending.
UPDATE public.countries SET iso_alpha3='NGA',iso_numeric='566',dialing_code='+234',phone_code='+234' WHERE code='NG';
UPDATE public.countries SET iso_alpha3='GHA',iso_numeric='288',dialing_code='+233',phone_code='+233' WHERE code='GH';
UPDATE public.countries SET iso_alpha3='USA',iso_numeric='840',dialing_code='+1',phone_code='+1' WHERE code='US';
UPDATE public.countries SET iso_alpha3='GBR',iso_numeric='826',dialing_code='+44',phone_code='+44' WHERE code='GB';
UPDATE public.countries SET iso_alpha3='CAN',iso_numeric='124',dialing_code='+1',phone_code='+1' WHERE code='CA';
UPDATE public.countries SET iso_alpha3='ZAF',iso_numeric='710',dialing_code='+27',phone_code='+27' WHERE code='ZA';
UPDATE public.countries SET iso_alpha3='IND',iso_numeric='356',dialing_code='+91',phone_code='+91' WHERE code='IN';
UPDATE public.countries SET iso_alpha3='AUS',iso_numeric='036',dialing_code='+61',phone_code='+61' WHERE code='AU';
UPDATE public.regions SET admin_label=CASE country_code WHEN 'NG' THEN 'State' WHEN 'US' THEN 'State' WHEN 'CA' THEN 'Province / Territory' WHEN 'GH' THEN 'Region' WHEN 'ZA' THEN 'Province' WHEN 'IN' THEN 'State / Union Territory' WHEN 'GB' THEN 'Constituent Country / Administrative Area' WHEN 'AU' THEN 'State / Territory' WHEN 'DE' THEN 'State' WHEN 'AE' THEN 'Emirate' WHEN 'KE' THEN 'County' ELSE admin_label END;
UPDATE public.subregions s SET admin_label=CASE r.country_code WHEN 'NG' THEN 'Local Government Area' WHEN 'US' THEN 'County' WHEN 'CA' THEN 'Municipality / County' WHEN 'GH' THEN 'District / Municipality' WHEN 'ZA' THEN 'District Municipality' WHEN 'IN' THEN 'District' WHEN 'GB' THEN 'District / County' WHEN 'AU' THEN 'Local Government Area' WHEN 'KE' THEN 'Sub-county' ELSE s.admin_label END FROM public.regions r WHERE r.id=s.region_id;