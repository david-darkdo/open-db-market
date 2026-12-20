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
    const [{ data: coinAccess }, { supabaseAdmin }] = await Promise.all([
      (context.supabase as any).rpc('get_my_coin_admin_access'),
      import('@/integrations/supabase/client.server'),
    ]);

    const { data: asset, error: assetErr } = await (supabaseAdmin as any)
      .from('media_assets')
      .select('id, owner_user_id, seller_id, provider, storage_path, cloudinary_public_id, resource_type, delivery_type')
      .eq('id', data.mediaId)
      .maybeSingle();

    if (assetErr || !asset) {
      throw new Error('Receipt media asset not found.');
    }

    const isCoinStaff = Boolean(coinAccess?.is_owner || coinAccess?.is_payment_reviewer || coinAccess?.is_support);
    let authorized = isCoinStaff || asset.owner_user_id === context.userId;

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

    if (asset.storage_path) {
      const signedLegacy = await (supabaseAdmin as any).storage
        .from('media')
        .createSignedUrl(asset.storage_path, 300);
      if (!signedLegacy.error && signedLegacy.data?.signedUrl) {
        return { url: signedLegacy.data.signedUrl as string };
      }
    }

    throw new Error('Receipt preview URL could not be resolved.');
  });

const promotionTunerStepSchema = z.object({
  tuner_step_order: z.number().int().min(1).max(20),
  click_price_fiat: z.number().positive(),
  click_coin_cost: z.number().int().positive(),
  refresh_interval_hours: z.number().int().min(1).max(720),
  tier_code: z.string().trim().min(1),
  tier_label: z.string().trim().min(1),
  ring_key: z.enum([
    'none',
    'classic_gold',
    'brushed_gold',
    'champagne_gold',
    'rose_gold',
    'platinum',
    'gold_dark',
    'double_gold',
    'engraved_gold',
  ]),
  banner_label: z.string().trim(),
  is_active: z.boolean(),
});

/**
 * Owner-only server function to validate and atomically configure all 20
 * promotion tuner steps via `admin_configure_promotion_tuner_tiers`.
 * Always verifies authenticated platform-owner identity on the server and never
 * bypasses the database OWNER_REQUIRED guard.
 */
export const configurePromotionTunerTiersFn = createServerFn({ method: 'POST' })
  .middleware([requireSupabaseAuth])
  .inputValidator((input) =>
    z
      .object({
        countryCode: z.string().trim().min(2).max(4).default('NG'),
        reason: z.string().trim().min(5, 'Provide an audit reason of at least 5 characters'),
        tiers: z.array(promotionTunerStepSchema).length(20).optional(),
      })
      .parse(input)
  )
  .handler(async ({ data, context }) => {
    const { data: coinAccess, error: accessErr } = await (context.supabase as any).rpc('get_my_coin_admin_access');
    if (accessErr || !coinAccess?.is_owner) {
      throw new Error('OWNER_REQUIRED: Only the platform owner can configure listing promotion tiers.');
    }

    const { buildNigeriaPromotionTunerSpec } = await import('@/lib/coins');
    const country = data.countryCode.trim().toUpperCase();
    const tiers = data.tiers ?? (country === 'NG' ? buildNigeriaPromotionTunerSpec() : null);

    if (!tiers || tiers.length !== 20) {
      throw new Error(`No default 20-step configuration is defined for ${country}.`);
    }

    const stepSet = new Set(tiers.map((t) => t.tuner_step_order));
    if (stepSet.size !== 20) {
      throw new Error('Promotion tuner configuration must cover unique steps 1 through 20.');
    }

    const { data: rpcResult, error: rpcErr } = await (context.supabase as any).rpc(
      'admin_configure_promotion_tuner_tiers',
      {
        p_country_code: country,
        p_tiers: tiers,
        p_reason: data.reason.trim(),
      }
    );

    if (rpcErr) {
      throw new Error(rpcErr.message || 'Failed to configure promotion tuner tiers.');
    }

    return rpcResult as {
      success: boolean;
      country_code: string;
      total_steps: number;
      updated_count: number;
      unchanged_count: number;
    };
  });
