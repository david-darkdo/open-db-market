import { createServerFn } from '@tanstack/react-start';
import { z } from 'zod';
import { requireSupabaseAuth } from '@/integrations/supabase/auth-middleware';
import type { ResourceType } from '@/lib/media-policy';

/**
 * Generates a short-lived signed delivery URL for a coin purchase receipt
 * after verifying the caller is either the receipt uploader or an authorized
 * support/reviewer/owner staff member.
 */
export const getReceiptPreviewUrlFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input) => z.object({ mediaId: z.string().uuid(), orderId: z.string().uuid().optional() }).parse(input))
  .handler(async ({ data, context }) => {
    const [{ data: isSupportReader }, { supabaseAdmin }] = await Promise.all([
      (context.supabase as any).rpc('is_support_reader'),
      import('@/integrations/supabase/client.server'),
    ]);

    const { data: asset, error: assetErr } = await (supabaseAdmin as any)
      .from('media_assets')
      .select('id, owner_user_id, seller_id, provider, storage_path, public_url, cloudinary_public_id, resource_type, delivery_type')
      .eq('id', data.mediaId)
      .maybeSingle();

    if (assetErr || !asset) {
      throw new Error('Receipt media asset not found.');
    }

    let authorized = Boolean(isSupportReader) || asset.owner_user_id === context.userId;

    if (!authorized && asset.seller_id) {
      const { data: seller } = await (context.supabase as any)
        .from('sellers')
        .select('id')
        .eq('id', asset.seller_id)
        .eq('owner_id', context.userId)
        .maybeSingle();
      if (seller?.id) authorized = true;
    }

    if (!authorized && data.orderId) {
      const { data: ord } = await (supabaseAdmin as any)
        .from('coin_purchase_orders')
        .select('user_id, proof_media_id')
        .eq('id', data.orderId)
        .maybeSingle();
      if (ord?.user_id === context.userId && ord?.proof_media_id === data.mediaId) {
        authorized = true;
      }
    }

    if (!authorized) {
      throw new Error('You do not have permission to view this payment receipt.');
    }

    if (asset.provider === 'cloudinary' && asset.cloudinary_public_id && asset.resource_type) {
      const { readCloudinaryConfig, signedDeliveryUrl } = await import('@/lib/cloudinary.server');
      const cfg = readCloudinaryConfig();
      if (!cfg) throw new Error('Media signing configuration is unavailable.');
      const url = await signedDeliveryUrl(cfg, {
        publicId: asset.cloudinary_public_id,
        resourceType: asset.resource_type as ResourceType,
        size: 'detail',
        deliveryType: asset.delivery_type || 'authenticated',
      });
      return { url };
    }

    if (asset.public_url) {
      return { url: asset.public_url as string };
    }

    const baseUrl = process.env.VITE_SUPABASE_URL || process.env.SUPABASE_URL || '';
    if (baseUrl && asset.storage_path) {
      return { url: `${baseUrl.replace(/\/$/, '')}/storage/v1/object/public/media/${asset.storage_path}` };
    }

    throw new Error('Receipt preview URL could not be resolved.');
  });
