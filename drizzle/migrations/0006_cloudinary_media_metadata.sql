ALTER TABLE public.media_assets
  ADD COLUMN IF NOT EXISTS provider text NOT NULL DEFAULT 'storage' CHECK (provider IN ('storage','cloudinary')),
  ADD COLUMN IF NOT EXISTS cloudinary_public_id text,
  ADD COLUMN IF NOT EXISTS cloudinary_asset_id text,
  ADD COLUMN IF NOT EXISTS resource_type text CHECK (resource_type IS NULL OR resource_type IN ('image','video')),
  ADD COLUMN IF NOT EXISTS delivery_type text NOT NULL DEFAULT 'authenticated' CHECK (delivery_type IN ('authenticated','private','upload')),
  ADD COLUMN IF NOT EXISTS width integer CHECK (width IS NULL OR width > 0),
  ADD COLUMN IF NOT EXISTS height integer CHECK (height IS NULL OR height > 0),
  ADD COLUMN IF NOT EXISTS duration_seconds numeric CHECK (duration_seconds IS NULL OR duration_seconds >= 0),
  ADD COLUMN IF NOT EXISTS moderation_state text NOT NULL DEFAULT 'pending' CHECK (moderation_state IN ('pending','approved','rejected')),
  ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

ALTER TABLE public.media_assets ADD CONSTRAINT media_assets_cloudinary_shape CHECK (
  provider = 'storage' OR (cloudinary_public_id IS NOT NULL AND resource_type IS NOT NULL AND storage_path = seller_id::text || '/cloudinary/' || cloudinary_public_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS media_assets_cloudinary_public_id_key ON public.media_assets (cloudinary_public_id) WHERE cloudinary_public_id IS NOT NULL;
COMMENT ON COLUMN public.media_assets.provider IS 'storage = legacy private storage bucket object; cloudinary = binary in Cloudinary, row holds metadata only';

-- Cloudinary rows may only be created by the trusted server after verifying the signed upload response.
CREATE OR REPLACE FUNCTION public.guard_cloudinary_media_insert() RETURNS trigger
LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF NEW.provider = 'cloudinary' AND current_user NOT IN ('service_role','postgres','supabase_admin') THEN
    RAISE EXCEPTION 'Cloudinary media must be registered by the verified upload service' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'UPDATE' AND (NEW.provider IS DISTINCT FROM OLD.provider OR NEW.cloudinary_public_id IS DISTINCT FROM OLD.cloudinary_public_id OR NEW.storage_path IS DISTINCT FROM OLD.storage_path) THEN
    RAISE EXCEPTION 'Media identity is immutable' USING ERRCODE = '42501';
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS media_assets_cloudinary_guard ON public.media_assets;
CREATE TRIGGER media_assets_cloudinary_guard BEFORE INSERT OR UPDATE ON public.media_assets
  FOR EACH ROW EXECUTE FUNCTION public.guard_cloudinary_media_insert();

-- Reference count used by reference-aware cleanup.
CREATE OR REPLACE FUNCTION public.media_reference_count(_media uuid) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT (SELECT count(*) FROM public.listing_media WHERE media_id = _media)::int
       + (SELECT count(*) FROM public.service_media WHERE media_id = _media)::int
       + (SELECT count(*) FROM public.storefronts st JOIN public.media_assets m ON m.id = _media WHERE st.logo_path = m.storage_path)::int
$$;
REVOKE ALL ON FUNCTION public.media_reference_count(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.media_reference_count(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.guard_referenced_media_delete() RETURNS trigger
LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF public.media_reference_count(OLD.id) > 0 THEN
    RAISE EXCEPTION 'Media is still referenced and cannot be deleted' USING ERRCODE = '23503';
  END IF;
  RETURN OLD;
END $$;
DROP TRIGGER IF EXISTS media_assets_reference_guard ON public.media_assets;
CREATE TRIGGER media_assets_reference_guard BEFORE DELETE ON public.media_assets
  FOR EACH ROW EXECUTE FUNCTION public.guard_referenced_media_delete();