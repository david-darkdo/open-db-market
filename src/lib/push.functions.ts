import { createServerFn } from '@tanstack/react-start';
import { getRequest } from '@tanstack/react-start/server';
import { requireSupabaseAuth } from '@/integrations/supabase/auth-middleware';

type SubscriptionInput = {
 endpoint: string;
 expirationTime?: number | null;
 keys: { p256dh: string; auth: string };
 deviceLabel?: string;
 platform?: string;
 browser?: string;
};

function validateSubscription(input: SubscriptionInput) {
 const endpoint = String(input?.endpoint || '');
 const p256dh = String(input?.keys?.p256dh || '');
 const auth = String(input?.keys?.auth || '');
 let parsed: URL;
 try { parsed = new URL(endpoint); } catch { throw new Error('Invalid push endpoint'); }
 const host = parsed.hostname.toLowerCase();
 const allowedHost = host === 'fcm.googleapis.com' || host === 'web.push.apple.com' || host.endsWith('.push.services.mozilla.com') || host.endsWith('.notify.windows.com') || host.endsWith('.push.apple.com');
 if (parsed.protocol !== 'https:' || endpoint.length > 2048 || !allowedHost) throw new Error('Unsupported or invalid browser push endpoint');
 if (!/^[A-Za-z0-9_-]{40,200}$/.test(p256dh) || !/^[A-Za-z0-9_-]{16,100}$/.test(auth)) throw new Error('Invalid push encryption keys');
 return { endpoint, p256dh, auth };
}

export const getPushPublicKeyFn = createServerFn({ method: 'GET' }).handler(async () => ({
 publicKey: process.env['VAPID_PUBLIC_KEY'] || '',
}));

export const registerPushSubscriptionFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: SubscriptionInput) => input)
 .handler(async ({ context, data }) => {
  const keys = validateSubscription(data);
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const { data: existing } = await (supabaseAdmin as any).from('push_subscriptions').select('id').eq('user_id', context.userId).eq('endpoint', keys.endpoint).maybeSingle();
  if (!existing) {
   const { count } = await (supabaseAdmin as any).from('push_subscriptions').select('id', { count: 'exact', head: true }).eq('user_id', context.userId).eq('is_active', true);
   if ((count || 0) >= 10) throw new Error('A maximum of 10 active devices can be registered per account. Remove an older device first.');
  }
  const { error } = await (supabaseAdmin as any).from('push_subscriptions').upsert({
   user_id: context.userId, endpoint: keys.endpoint, p256dh: keys.p256dh, auth: keys.auth,
   device_label: String(data.deviceLabel || 'Browser device').slice(0,80),
   platform: String(data.platform || 'unknown').slice(0,40),
   browser: String(data.browser || 'unknown').slice(0,60),
   user_agent: getRequest()?.headers.get('user-agent')?.slice(0,500) || null,
   is_active: true, last_seen_at: new Date().toISOString(), updated_at: new Date().toISOString(),
   failure_count: 0,
  }, { onConflict: 'endpoint' });
  if (error) throw new Error('Unable to save push subscription: ' + error.message);
  // A welcome notification may have been persisted before the user granted permission.
  // Re-queue only recent, not-yet-delivered welcome pushes for this authenticated account.
  const { error: welcomeError } = await (supabaseAdmin as any).rpc('requeue_pending_welcome_push_for_user', { p_user_id: context.userId });
  if (welcomeError) console.error('[Zitro Push] welcome push requeue failed', welcomeError);
  return { ok: true };
 });

export const listPushDevicesFn = createServerFn({ method: 'GET' })
 .middleware([requireSupabaseAuth])
 .handler(async ({ context }) => {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const { data, error } = await (supabaseAdmin as any).from('push_subscriptions')
   .select('id,endpoint,device_label,platform,browser,is_active,last_seen_at,created_at,last_success_at')
   .eq('user_id', context.userId).order('last_seen_at', { ascending: false });
  if (error) throw new Error(error.message);
  return data || [];
 });


export const deactivatePushSubscriptionFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: { endpoint: string }) => input)
 .handler(async ({ context, data }) => {
  const endpoint = String(data.endpoint || '');
  if (!endpoint || endpoint.length > 2048) throw new Error('Invalid device endpoint');
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const { error } = await (supabaseAdmin as any).from('push_subscriptions')
   .update({ is_active: false, updated_at: new Date().toISOString() })
   .eq('user_id', context.userId).eq('endpoint', endpoint);
  if (error) throw new Error(error.message);
  return { ok: true };
 });

export const revokePushDeviceFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: { id: string }) => input)
 .handler(async ({ context, data }) => {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const { error } = await (supabaseAdmin as any).from('push_subscriptions')
   .delete().eq('id', data.id).eq('user_id', context.userId);
  if (error) throw new Error(error.message);
  return { ok: true };
 });

export const updatePushMarketingPreferencesFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: {
  marketingEnabled?: boolean; pushEnabled?: boolean; subscriptionUpdatesEnabled?: boolean;
  businessEnquiriesEnabled?: boolean; ordersEnabled?: boolean; preferredCity?: string | null;
  preferredRegion?: string | null; preferredCountry?: string | null;
  preferredRegionId?: string | null; preferredCityId?: string | null; preferredLocalityId?: string | null;
  interestedCategoryIds?: string[]; interestedNicheIds?: string[];
 }) => input)
 .handler(async ({ context, data }) => {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const countryCode = data.preferredCountry?.trim().toUpperCase() || null;
  if (countryCode && countryCode.length !== 2) throw new Error('Choose a valid ISO alpha-2 country.');
  if (countryCode) {
   const { data: country, error } = await (supabaseAdmin as any).from('countries').select('code').eq('code', countryCode).maybeSingle();
   if (error || !country) throw new Error('Selected country is not in the geographic registry.');
  }
  if (data.preferredRegionId) {
   const { data: region, error } = await (supabaseAdmin as any).from('regions').select('id,country_code').eq('id', data.preferredRegionId).maybeSingle();
   if (error || !region) throw new Error('Selected region is not in the geographic registry.');
   if (countryCode && countryCode !== region.country_code) throw new Error('Selected region does not belong to the chosen country.');
  }
  if (data.preferredCityId) {
   const { data: city, error } = await (supabaseAdmin as any).from('cities').select('id,region_id').eq('id', data.preferredCityId).maybeSingle();
   if (error || !city) throw new Error('Selected city is not in the geographic registry.');
   if (data.preferredRegionId && data.preferredRegionId !== city.region_id) throw new Error('Selected city does not belong to the chosen region.');
   if (!data.preferredRegionId) {
    const { data: region, error: regionError } = await (supabaseAdmin as any).from('regions').select('country_code').eq('id', city.region_id).maybeSingle();
    if (regionError || !region || (countryCode && region.country_code !== countryCode)) throw new Error('Selected city does not belong to the chosen country.');
   }
  }
  if (data.preferredLocalityId) {
   const { data: locality, error } = await (supabaseAdmin as any).from('geo_localities').select('id,city_id').eq('id', data.preferredLocalityId).maybeSingle();
   if (error || !locality) throw new Error('Selected locality is not in the geographic registry.');
   if (data.preferredCityId && data.preferredCityId !== locality.city_id) throw new Error('Selected locality does not belong to the chosen city.');
   if (!data.preferredCityId) throw new Error('Choose a city before selecting a locality.');
  }
  const patch: Record<string, unknown> = { updated_at: new Date().toISOString() };
  if (data.marketingEnabled !== undefined) patch.marketing_enabled = data.marketingEnabled;
  if (data.pushEnabled !== undefined) patch.push_enabled = data.pushEnabled;
  if (data.subscriptionUpdatesEnabled !== undefined) patch.subscription_updates_enabled = data.subscriptionUpdatesEnabled;
  if (data.businessEnquiriesEnabled !== undefined) patch.business_enquiries_enabled = data.businessEnquiriesEnabled;
  if (data.ordersEnabled !== undefined) patch.orders_enabled = data.ordersEnabled;
  if (data.preferredCity !== undefined) patch.preferred_city = data.preferredCity?.slice(0,100) || null;
  if (data.preferredRegion !== undefined) patch.preferred_region = data.preferredRegion?.slice(0,100) || null;
  if (data.preferredCountry !== undefined) patch.preferred_country = countryCode;
  if (data.preferredRegionId !== undefined) patch.preferred_region_id = data.preferredRegionId || null;
  if (data.preferredCityId !== undefined) patch.preferred_city_id = data.preferredCityId || null;
  if (data.preferredLocalityId !== undefined) patch.preferred_locality_id = data.preferredLocalityId || null;
  if (data.interestedCategoryIds !== undefined) patch.interested_category_ids = data.interestedCategoryIds.slice(0,100);
  if (data.interestedNicheIds !== undefined) patch.interested_niche_ids = data.interestedNicheIds.slice(0,100);
  const { error } = await (supabaseAdmin as any).from('notification_preferences').upsert({ user_id: context.userId, ...patch }, { onConflict: 'user_id' });
  if (error) throw new Error(error.message);
  return { ok: true };
 });

export const previewPushCampaignFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: {
  categoryId?: string | null; nicheId?: string | null; city?: string | null; region?: string | null;
  countryCode?: string | null; accountType?: string | null; campaignKind?: 'announcement' | 'promotional'; regionId?: string | null; cityId?: string | null;
  localityId?: string | null; latitude?: number | null; longitude?: number | null; radiusKm?: number | null;
 }) => input)
 .handler(async ({ context, data }) => {
  const { data: count, error } = await (context.supabase as any).rpc('admin_push_campaign_preview_geo', {
   p_category_id: data.categoryId || null, p_niche_id: data.nicheId || null, p_campaign_kind: data.campaignKind || 'promotional',
   p_city: data.city || null, p_region: data.region || null, p_country_code: data.countryCode || null,
   p_account_type: data.accountType || null, p_region_id: data.regionId || null, p_city_id: data.cityId || null,
   p_locality_id: data.localityId || null, p_target_latitude: data.latitude ?? null,
   p_target_longitude: data.longitude ?? null, p_target_radius_km: data.radiusKm ?? null,
  });
  if (error) throw new Error(error.message);
  return { audienceEstimate: Number(count || 0) };
 });

export const createPushCampaignFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: {
  title: string; body: string; destinationUrl: string; imageUrl?: string | null;
  categoryId?: string | null; nicheId?: string | null; city?: string | null; region?: string | null;
  countryCode?: string | null; confirm: boolean; accountType?: string | null; campaignKind?: 'announcement' | 'promotional'; regionId?: string | null;
  cityId?: string | null; localityId?: string | null; latitude?: number | null; longitude?: number | null; radiusKm?: number | null;
 }) => input)
 .handler(async ({ context, data }) => {
  const { data: id, error } = await (context.supabase as any).rpc('admin_create_push_campaign_geo', {
   p_title: data.title, p_body: data.body, p_destination_url: data.destinationUrl, p_campaign_kind: data.campaignKind || 'promotional',
   p_image_url: data.imageUrl || null, p_category_id: data.categoryId || null,
   p_niche_id: data.nicheId || null, p_city: data.city || null, p_region: data.region || null,
   p_country_code: data.countryCode || null, p_confirm: data.confirm, p_account_type: data.accountType || null,
   p_region_id: data.regionId || null, p_city_id: data.cityId || null, p_locality_id: data.localityId || null,
   p_target_latitude: data.latitude ?? null, p_target_longitude: data.longitude ?? null, p_target_radius_km: data.radiusKm ?? null,
  });
  if (error) throw new Error(error.message);
  return { id };
});

export const listPushCampaignTaxonomyFn = createServerFn({ method: 'GET' })
 .middleware([requireSupabaseAuth])
 .handler(async ({ context }) => {
  const [{ data: categories, error: categoryError }, { data: niches, error: nicheError }] = await Promise.all([
   context.supabase.from('categories').select('id,name').eq('is_active', true).order('name'),
   context.supabase.from('niches').select('id,name').order('name'),
  ]);
  if (categoryError) throw new Error(categoryError.message);
  if (nicheError) throw new Error(nicheError.message);
  return { categories: categories || [], niches: niches || [] };
});

export const getPushCampaignReportsFn = createServerFn({ method: 'GET' })
 .middleware([requireSupabaseAuth])
 .handler(async ({ context }) => {
  const { data, error } = await (context.supabase as any).rpc('admin_push_campaign_reports');
  if (error) throw new Error(error.message);
  return Array.isArray(data) ? data : [];
 });

export const getPushCampaignReportFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .inputValidator((input: { campaignId: string }) => input)
 .handler(async ({ context, data }) => {
  const { data: report, error } = await (context.supabase as any).rpc('admin_push_campaign_report', { p_campaign_id: data.campaignId });
  if (error) throw new Error(error.message);
  return report || {};
 });

export const sendPushTestNotificationFn = createServerFn({ method: 'POST' })
 .middleware([requireSupabaseAuth])
 .handler(async ({ context }) => {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const { data, error } = await (supabaseAdmin as any).rpc('emit_user_notification', {
   p_user_id: context.userId, p_type: 'push_test', p_category: 'social',
   p_title: 'Zitro Market test notification',
   p_body: 'Your device is registered for Zitro Market push notifications.',
   p_action_url: '/settings', p_is_mandatory: false,
   p_metadata: { source: 'user_initiated_device_test' },
   p_idempotency_key: 'push-test:' + context.userId + ':' + Date.now(),
  });
  if (error) throw new Error(error.message);
  if (!data) throw new Error('The test notification was not created. Check your notification preferences.');
  return { notificationId: data };
});

export const getPushSystemOverviewFn = createServerFn({ method: 'GET' })
 .middleware([requireSupabaseAuth])
 .handler(async ({ context }) => {
  const { data, error } = await (context.supabase as any).rpc('admin_push_system_overview');
  if (error) throw new Error(error.message);
  return data || {};
 });
