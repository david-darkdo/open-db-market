import { createServerFn } from '@tanstack/react-start';
import { z } from 'zod';
import { requireSupabaseAuth } from '@/integrations/supabase/auth-middleware';
import { cloudinaryStoragePath, isCloudinaryPath, referenceAwareDeleteAllowed, resourceTypeForMime, validateUploadRequest, validateUploadResult, type ResourceType } from '@/lib/media-policy';

const SETUP_REQUIRED = { ok: false as const, code: 'setup_required' as const, message: 'Cloudinary uploads are not configured yet.' };
const target = z.object({ kind: z.enum(['listing', 'service', 'showroom', 'category', 'attribute', 'receipt']), id: z.string().uuid() });

type Ctx = { supabase: any; userId: string };
async function resolveUploadOwner(ctx: Ctx, targetKind?: string): Promise<{ sellerId: string | null; ownerPrefix: string }> {
  const r = await ctx.supabase.from('sellers').select('id').eq('owner_id', ctx.userId).maybeSingle();
  if (r.data?.id) return { sellerId: r.data.id as string, ownerPrefix: r.data.id as string };
  if (targetKind === 'receipt') {
    return { sellerId: null, ownerPrefix: ctx.userId };
  }
  if (targetKind === 'category' || targetKind === 'attribute') {
    const admin = await ctx.supabase.rpc('is_admin');
    if (admin.data) {
      const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
      const anySeller = await (supabaseAdmin as any).from('sellers').select('id').order('created_at').limit(1).maybeSingle();
      if (anySeller.data?.id) return { sellerId: anySeller.data.id as string, ownerPrefix: anySeller.data.id as string };
    }
  }
  throw new Error('You need a seller identity to upload media.');
}
async function assertTargetOwned(ctx: Ctx, sellerId: string | null, t: z.infer<typeof target>) {
  if (t.kind === 'category' || t.kind === 'attribute') {
    const admin = await ctx.supabase.rpc('is_admin'); if (!admin.data) throw new Error('Administrator access required.');
    const row = await ctx.supabase.from(t.kind === 'category' ? 'categories' : 'attribute_definitions').select('id').eq('id',t.id).maybeSingle();
    if (!row.data) throw new Error('Catalogue item not found.'); return;
  }
  if (t.kind === 'receipt') {
    if (t.id !== ctx.userId && (!sellerId || t.id !== sellerId)) throw new Error('Receipt ownership mismatch.');
    return;
  }
  if (!sellerId) throw new Error('You need a seller identity to upload media.');
  if (t.kind === 'showroom' && t.id !== sellerId) throw new Error('Showroom ownership mismatch.');
  const table = t.kind === 'listing' ? 'listings' : t.kind === 'service' ? 'services' : 'storefronts';
  const col = t.kind === 'showroom' ? 'seller_id' : 'id';
  const value = t.kind === 'showroom' ? sellerId : t.id;
  const r = await ctx.supabase.from(table).select('seller_id').eq(col, value).maybeSingle();
  if (r.error || !r.data || r.data.seller_id !== sellerId) throw new Error('You can only add media to your own listings, services or showroom.');
}

export const cloudinaryStatus = createServerFn({ method: 'GET' }).middleware([requireSupabaseAuth]).handler(async () => {
  const { readCloudinaryConfig } = await import('@/lib/cloudinary.server');
  return { configured: readCloudinaryConfig() !== null };
});

export const signMediaUpload = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator(d => z.object({ target, mime: z.string().max(100), size: z.number().int().positive() }).parse(d))
  .handler(async ({ data, context }) => {
    const { readCloudinaryConfig, createSignedUpload } = await import('@/lib/cloudinary.server');
    const cfg = readCloudinaryConfig();
    if (!cfg) return SETUP_REQUIRED;
    const { sellerId, ownerPrefix } = await resolveUploadOwner(context, data.target.kind);
    await assertTargetOwned(context, sellerId, data.target);
    const resourceType = resourceTypeForMime(data.mime) as ResourceType;
    let existingListingImageCount: number | undefined;
    if (data.target.kind === 'listing' && resourceType === 'video') {
      const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
      const existingImages = await supabaseAdmin
        .from('listing_media')
        .select('id, media_assets!inner(resource_type)')
        .eq('listing_id', data.target.id)
        .eq('media_assets.resource_type', 'image');
      existingListingImageCount = existingImages.data?.length ?? 0;
      if (existingListingImageCount === 0) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'A valid product image must be uploaded before adding a video. The first product asset must be an image.',
        };
      }

      const entitlement = await (context.supabase as any).rpc('seller_entitlement', {
        _seller: sellerId,
        _seller_id: sellerId,
        _key: 'max_videos_per_listing',
      });
      const maxAllowed = entitlement.data != null ? Number(entitlement.data) : 0;
      if (maxAllowed <= 0) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'Your current plan does not include product video uploads. Upgrade your plan to add videos.',
        };
      }

      const existingVideos = await supabaseAdmin
        .from('listing_media')
        .select('id, media_assets!inner(resource_type)')
        .eq('listing_id', data.target.id)
        .eq('media_assets.resource_type', 'video');
      if ((existingVideos.data?.length ?? 0) >= maxAllowed) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: `Your plan allows a maximum of ${maxAllowed} video(s) per product.`,
        };
      }
    }
    if (data.target.kind === 'service' && resourceType === 'video') {
      const entitlement = await (context.supabase as any).rpc('seller_entitlement', {
        _seller: sellerId,
        _seller_id: sellerId,
        _key: 'max_service_videos',
      });
      const maxAllowed = entitlement.data != null ? Number(entitlement.data) : 0;
      if (maxAllowed <= 0) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'Your current plan does not include service video uploads. Upgrade your plan to add videos.',
        };
      }

      const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
      const existingVideos = await supabaseAdmin
        .from('service_media')
        .select('id, media_assets!inner(resource_type)')
        .eq('service_id', data.target.id)
        .eq('media_assets.resource_type', 'video');
      if ((existingVideos.data?.length ?? 0) >= maxAllowed) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: `Your plan allows a maximum of ${maxAllowed} video(s) per service.`,
        };
      }
    }
    const invalid = validateUploadRequest(
      data.target.kind,
      { type: data.mime, size: data.size },
      data.target.kind === 'listing' && resourceType === 'video'
        ? { existingImageCount: existingListingImageCount ?? 0 }
        : undefined,
    );
    if (invalid) return { ok: false as const, code: 'invalid' as const, message: invalid };
    const signed = await createSignedUpload(cfg, { publicId: `openmarkets/${ownerPrefix}/${crypto.randomUUID()}`, resourceType });
    return { ok: true as const, resourceType, ...signed };
  });

const uploadResult = z.object({
  public_id: z.string().max(300), asset_id: z.string().max(100).optional(), version: z.union([z.number(), z.string()]), signature: z.string().max(100),
  resource_type: z.string(), type: z.string(), bytes: z.number(), width: z.number().optional(), height: z.number().optional(), duration: z.number().optional(), format: z.string().optional(),
});

export const finalizeMediaUpload = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator(d => z.object({ target, mime: z.string(), role: z.enum(['primary', 'gallery', 'installation', 'avatar', 'cover']).optional(), position: z.number().int().min(0).default(0), result: uploadResult }).parse(d))
  .handler(async ({ data, context }) => {
    const { readCloudinaryConfig, verifyUploadSignature } = await import('@/lib/cloudinary.server');
    const cfg = readCloudinaryConfig();
    if (!cfg) return SETUP_REQUIRED;
    const { sellerId, ownerPrefix } = await resolveUploadOwner(context, data.target.kind);
    await assertTargetOwned(context, sellerId, data.target);
    const r = data.result;
    if (!(await verifyUploadSignature(cfg, r))) return { ok: false as const, code: 'invalid' as const, message: 'Upload could not be verified.' };
    if (!r.public_id.startsWith(`openmarkets/${ownerPrefix}/`) || r.type !== 'authenticated') return { ok: false as const, code: 'invalid' as const, message: 'Upload does not belong to your upload folder.' };
    const expected = resourceTypeForMime(data.mime);
    if (data.target.kind === 'listing' && (data.role === 'avatar' || data.role === 'cover')) throw new Error('Invalid product media role.');
    let existingListingImageCount: number | undefined;
    if (data.target.kind === 'listing' && expected === 'video') {
      if (data.role === 'primary') {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'A valid product image must be uploaded before adding a video. The first product asset must be an image.',
        };
      }
      const { supabaseAdmin: sbAdmin } = await import('@/integrations/supabase/client.server');
      const existingImages = await sbAdmin
        .from('listing_media')
        .select('id, media_assets!inner(resource_type)')
        .eq('listing_id', data.target.id)
        .eq('media_assets.resource_type', 'image');
      existingListingImageCount = existingImages.data?.length ?? 0;
      if (existingListingImageCount === 0) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'A valid product image must be uploaded before adding a video. The first product asset must be an image.',
        };
      }

      const entitlement = await (context.supabase as any).rpc('seller_entitlement', {
        _seller: sellerId,
        _seller_id: sellerId,
        _key: 'max_videos_per_listing',
      });
      const maxAllowed = entitlement.data != null ? Number(entitlement.data) : 0;
      if (maxAllowed <= 0) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'Your current plan does not include product video uploads. Upgrade your plan to add videos.',
        };
      }
      const existingVideos = await sbAdmin
        .from('listing_media')
        .select('id, media_assets!inner(resource_type)')
        .eq('listing_id', data.target.id)
        .eq('media_assets.resource_type', 'video');
      if ((existingVideos.data?.length ?? 0) >= maxAllowed) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: `Your plan allows a maximum of ${maxAllowed} video(s) per product.`,
        };
      }
    }
    if (data.target.kind === 'service' && expected === 'video') {
      const entitlement = await (context.supabase as any).rpc('seller_entitlement', {
        _seller: sellerId,
        _seller_id: sellerId,
        _key: 'max_service_videos',
      });
      const maxAllowed = entitlement.data != null ? Number(entitlement.data) : 0;
      if (maxAllowed <= 0) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: 'Your current plan does not include service video uploads. Upgrade your plan to add videos.',
        };
      }
      const { supabaseAdmin: sbAdmin } = await import('@/integrations/supabase/client.server');
      const existingVideos = await sbAdmin
        .from('service_media')
        .select('id, media_assets!inner(resource_type)')
        .eq('service_id', data.target.id)
        .eq('media_assets.resource_type', 'video');
      if ((existingVideos.data?.length ?? 0) >= maxAllowed) {
        return {
          ok: false as const,
          code: 'invalid' as const,
          message: `Your plan allows a maximum of ${maxAllowed} video(s) per service.`,
        };
      }
    }
    const invalidRequest = validateUploadRequest(
      data.target.kind,
      { type: data.mime, size: r.bytes },
      data.target.kind === 'listing' && expected === 'video'
        ? { existingImageCount: existingListingImageCount ?? 0 }
        : undefined,
    );
    if (invalidRequest) return { ok: false as const, code: 'invalid' as const, message: invalidRequest };
    const bad = !expected ? 'Unsupported file type.' : validateUploadResult(expected, r as any);
    if (bad || !expected) return { ok: false as const, code: 'invalid' as const, message: bad ?? 'Unsupported file type.' };
    const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
    const storage_path = cloudinaryStoragePath(ownerPrefix, r.public_id);
    const asset = await (supabaseAdmin as any).from('media_assets').insert({
      seller_id: sellerId, owner_user_id: context.userId, storage_path, kind: expected, mime_type: data.mime, size_bytes: r.bytes, provider: 'cloudinary',
      cloudinary_public_id: r.public_id, cloudinary_asset_id: r.asset_id ?? null, resource_type: expected, delivery_type: 'authenticated',
      width: r.width ?? null, height: r.height ?? null, duration_seconds: r.duration ?? null,
    }).select('id').single();
    if (asset.error) throw new Error('Could not register the uploaded media.');
    // Links are written as the user so ownership RLS and publication guards stay authoritative.
    const link = data.target.kind === 'listing'
      ? await (context.supabase as any).from('listing_media').insert({ listing_id: data.target.id, media_id: asset.data.id, role: data.role === 'primary' || data.role === 'installation' ? data.role : 'gallery', position: data.position })
      : data.target.kind === 'service'
        ? await (context.supabase as any).from('service_media').insert({ service_id: data.target.id, media_id: asset.data.id, position: data.position })
        : data.target.kind === 'showroom'
          ? await (context.supabase as any).from('storefronts').update(data.role === 'cover' ? { cover_media_id: asset.data.id } : { avatar_media_id: asset.data.id }).eq('seller_id', sellerId)
          : data.target.kind === 'receipt'
            ? { error: null }
            : await (context.supabase as any).from(data.target.kind === 'category' ? 'categories' : 'attribute_definitions').update({ image_media_id: asset.data.id }).eq('id', data.target.id);
    if (link.error) {
      await (supabaseAdmin as any).from('media_assets').delete().eq('id', asset.data.id);
      return { ok: false as const, code: 'invalid' as const, message: link.error.message };
    }
    return { ok: true as const, mediaId: asset.data.id as string, storagePath: storage_path };
  });

/** Signed owner/admin preview URLs; RLS limits rows to media the caller may see. Legacy paths are skipped. */
export const ownerMediaUrls = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator(d => z.object({ paths: z.array(z.string().max(400)).max(50), size: z.enum(['thumb', 'card', 'detail']).default('card') }).parse(d))
  .handler(async ({ data, context }) => {
    const paths = data.paths.filter(isCloudinaryPath);
    if (!paths.length) return {} as Record<string, string>;
    const { readCloudinaryConfig, signedDeliveryUrl } = await import('@/lib/cloudinary.server');
    const cfg = readCloudinaryConfig(); if (!cfg) return {} as Record<string, string>;
    const r = await (context.supabase as any).from('media_assets').select('storage_path,cloudinary_public_id,resource_type,delivery_type').in('storage_path', paths);
    const out: Record<string, string> = {};
    for (const m of (r.data ?? []) as any[]) if (m.cloudinary_public_id && m.resource_type) out[m.storage_path] = await signedDeliveryUrl(cfg, { publicId: m.cloudinary_public_id, resourceType: m.resource_type, size: data.size, deliveryType: m.delivery_type });
    return out;
  });

/** Reference-aware cleanup: refuses while any listing, service or showroom still uses the asset. */
export const deleteUnreferencedMedia = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator(d => z.object({ mediaId: z.string().uuid() }).parse(d))
  .handler(async ({ data, context }) => {
    const a = await (context.supabase as any).from('media_assets').select('id,seller_id,owner_user_id,provider,cloudinary_public_id,resource_type,delivery_type').eq('id', data.mediaId).maybeSingle();
    if (a.error || !a.data) return { ok: false as const, message: 'Media not found.' };
    const asset = a.data;
    const isOwner = asset.owner_user_id === context.userId || (asset.seller_id && (await resolveUploadOwner(context)).sellerId === asset.seller_id);
    if (!isOwner) throw new Error('You can only delete your own media.');
    const refs = await (context.supabase as any).rpc('media_reference_count', { _media: data.mediaId });
    if (refs.error || !referenceAwareDeleteAllowed(Number(refs.data))) return { ok: false as const, message: 'This media is still in use and was not deleted.' };
    const del = await (context.supabase as any).from('media_assets').delete().eq('id', data.mediaId);
    if (del.error) return { ok: false as const, message: del.error.message };
    if (asset.provider === 'cloudinary' && asset.cloudinary_public_id && asset.resource_type) {
      const { readCloudinaryConfig, destroyAsset } = await import('@/lib/cloudinary.server');
      const cfg = readCloudinaryConfig();
      if (cfg) await destroyAsset(cfg, { publicId: asset.cloudinary_public_id, resourceType: asset.resource_type as ResourceType, deliveryType: asset.delivery_type }).catch(() => console.error('Cloudinary destroy failed for an unreferenced asset'));
    }
    return { ok: true as const };
  });
