import { createServerFn } from '@tanstack/react-start';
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
 if (parsed.protocol !== 'https:' || endpoint.length > 2048) throw new Error('Invalid push endpoint');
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
  const { error } = await (supabaseAdmin as any).from('push_subscriptions').upsert({
   user_id: context.userId, endpoint: keys.endpoint, p256dh: keys.p256dh, auth: keys.auth,
   device_label: String(data.deviceLabel || 'Browser device').slice(0,80),
   platform: String(data.platform || 'unknown').slice(0,40),
   browser: String(data.browser || 'unknown').slice(0,60),
   user_agent: (typeof navigator === 'undefined' ? null : navigator.userAgent),
   is_active: true, last_seen_at: new Date().toISOString(), updated_at: new Date().toISOString(),
   failure_count: 0,
  }, { onConflict: 'endpoint' });
  if (error) throw new Error('Unable to save push subscription: ' + error.message);
  return { ok: true };
 });

export const listPushDevicesFn = createServerFn({ method: 'GET' })
 .middleware([requireSupabaseAuth])
 .handler(async ({ context }) => {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const { data, error } = await (supabaseAdmin as any).from('push_subscriptions')
   .select('id,device_label,platform,browser,is_active,last_seen_at,created_at,last_success_at')
   .eq('user_id', context.userId).order('last_seen_at', { ascending: false });
  if (error) throw new Error(error.message);
  return data || [];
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
  interestedCategoryIds?: string[]; interestedNicheIds?: string[];
 }) => input)
 .handler(async ({ context, data }) => {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server');
  const patch: Record<string, unknown> = { updated_at: new Date().toISOString() };
  if (data.marketingEnabled !== undefined) patch.marketing_enabled = data.marketingEnabled;
  if (data.pushEnabled !== undefined) patch.push_enabled = data.pushEnabled;
  if (data.subscriptionUpdatesEnabled !== undefined) patch.subscription_updates_enabled = data.subscriptionUpdatesEnabled;
  if (data.businessEnquiriesEnabled !== undefined) patch.business_enquiries_enabled = data.businessEnquiriesEnabled;
  if (data.ordersEnabled !== undefined) patch.orders_enabled = data.ordersEnabled;
  if (data.preferredCity !== undefined) patch.preferred_city = data.preferredCity?.slice(0,100) || null;
  if (data.preferredRegion !== undefined) patch.preferred_region = data.preferredRegion?.slice(0,100) || null;
  if (data.preferredCountry !== undefined) patch.preferred_country = data.preferredCountry?.slice(0,3).toUpperCase() || null;
  if (data.interestedCategoryIds !== undefined) patch.interested_category_ids = data.interestedCategoryIds.slice(0,100);
  if (data.interestedNicheIds !== undefined) patch.interested_niche_ids = data.interestedNicheIds.slice(0,100);
  const { error } = await (supabaseAdmin as any).from('notification_preferences').upsert({ user_id: context.userId, ...patch }, { onConflict: 'user_id' });
  if (error) throw new Error(error.message);
  return { ok: true };
 });
