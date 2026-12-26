import { useCallback, useEffect, useRef, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { BellRing, MonitorSmartphone, RefreshCw, ShieldCheck, Trash2 } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { LocationSelector, type LocationValue } from '@/components/LocationSelector';
import { Switch } from '@/components/ui/switch';
import { useAuth } from '@/lib/auth';
import { fetchMyNotificationPreferences } from '@/lib/notifications';
import { getPushPublicKeyFn, listPushDevicesFn, listPushCampaignTaxonomyFn, registerPushSubscriptionFn, revokePushDeviceFn, sendPushTestNotificationFn, updatePushMarketingPreferencesFn } from '@/lib/push.functions';

function decodeKey(value: string) {
 const padded = value.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - value.length % 4) % 4);
 return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0));
}

let subscriptionCreationInFlight: Promise<PushSubscription> | null = null;

/** Serialize every UI entry point through one browser-wide subscription lock. */
async function getOrCreatePushSubscription(manager: PushManager, publicKey: string): Promise<PushSubscription> {
 const createOrRead = async () => {
  const current = await manager.getSubscription();
  return current || manager.subscribe({ userVisibleOnly: true, applicationServerKey: decodeKey(publicKey) as BufferSource });
 };
 if (navigator.locks?.request) {
  return navigator.locks.request('zitro-market-push-subscription', createOrRead);
 }
 if (subscriptionCreationInFlight) return subscriptionCreationInFlight;
 subscriptionCreationInFlight = createOrRead().finally(() => { subscriptionCreationInFlight = null; });
 return subscriptionCreationInFlight;
}

function browserName() {
 const ua = navigator.userAgent;
 if (/Edg\//.test(ua)) return 'Edge';
 if (/Firefox\//.test(ua)) return 'Firefox';
 if (/Chrome\//.test(ua)) return 'Chrome';
 if (/Safari\//.test(ua)) return 'Safari';
 return 'Browser';
}
function platformName() {
 const ua = navigator.userAgent;
 if (/iPhone|iPad|iPod/.test(ua)) return 'iOS';
 if (/Android/.test(ua)) return 'Android';
 if (/Windows/.test(ua)) return 'Windows';
 if (/Mac/.test(ua)) return 'macOS';
 return 'Other';
}

export function PushNotificationManager() {
 const { user } = useAuth();
 const syncInFlight = useRef(false);
 const qc = useQueryClient();
 const [busy, setBusy] = useState(false);
 const [permission, setPermission] = useState<NotificationPermission | 'unsupported'>('default');
 const [preferredLocation, setPreferredLocation] = useState<LocationValue>({ country: '', region: '', city: '' });
 const [categoryInterests, setCategoryInterests] = useState<string[]>([]);
 const [nicheInterests, setNicheInterests] = useState<string[]>([]);
 const { data: taxonomy } = useQuery({ queryKey: ['push-interest-taxonomy'], enabled: !!user?.id, queryFn: () => listPushCampaignTaxonomyFn() });
 const { data: prefs, refetch: refetchPrefs } = useQuery({ queryKey: ['notification-preferences', user?.id], enabled: !!user?.id, queryFn: () => fetchMyNotificationPreferences() });
 const supported = typeof window !== 'undefined' && 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
 const { data: devices = [], refetch } = useQuery({
  queryKey: ['push-devices', user?.id], enabled: !!user?.id && supported, queryFn: () => listPushDevicesFn(),
 });
 useEffect(() => {
  if (typeof window !== 'undefined') setPermission(supported ? Notification.permission : 'unsupported');
 }, [supported]);
 useEffect(() => { setPreferredLocation({ country: prefs?.preferred_country?.length === 2 ? prefs.preferred_country : '', region: prefs?.preferred_region_id || '', city: prefs?.preferred_city_id || '' }); setCategoryInterests(prefs?.interested_category_ids || []); setNicheInterests(prefs?.interested_niche_ids || []); }, [prefs?.preferred_country, prefs?.preferred_region_id, prefs?.preferred_city_id, prefs?.interested_category_ids, prefs?.interested_niche_ids]);

 const savePreference = async (patch: {
  marketingEnabled?: boolean;
  pushEnabled?: boolean;
  subscriptionUpdatesEnabled?: boolean;
  businessEnquiriesEnabled?: boolean;
  ordersEnabled?: boolean;
 }) => {
  try { await updatePushMarketingPreferencesFn({ data: patch }); await refetchPrefs(); toast.success('Notification settings saved.'); }
  catch (error) { toast.error(error instanceof Error ? error.message : 'Could not save settings.'); }
 };

 const syncDevice = useCallback(async (allowPermissionPrompt: boolean) => {
  if (!user?.id || !supported || syncInFlight.current) return;
  syncInFlight.current = true;
  try {
   const isAppleMobile = /iPhone|iPad|iPod/.test(navigator.userAgent);
   const isInstalled = window.matchMedia('(display-mode: standalone)').matches || (navigator as Navigator & { standalone?: boolean }).standalone === true;
   if (isAppleMobile && !isInstalled) {
    if (allowPermissionPrompt) throw new Error('On iPhone/iPad, first use Share → Add to Home Screen, then open Zitro Market from its Home Screen icon to enable push notifications.');
    return;
   }
   let result = Notification.permission;
   if (result === 'default' && allowPermissionPrompt) result = await Notification.requestPermission();
   setPermission(result);
   if (result !== 'granted') {
    if (allowPermissionPrompt) throw new Error(result === 'denied' ? 'Notifications are blocked. Enable them in your browser or site settings.' : 'Notification permission was not granted.');
    return;
   }
   const { publicKey } = await getPushPublicKeyFn();
   if (!publicKey) throw new Error('Push notifications are not configured on the server yet.');
   const registration = await navigator.serviceWorker.register('/sw.js', { scope: '/' });
   const ready = await navigator.serviceWorker.ready;
   const activeRegistration = ready.active ? ready : registration;
   if (!activeRegistration.active) throw new Error('Zitro service worker is not active yet. Refresh and try again.');
   if (!activeRegistration.pushManager) throw new Error('This browser does not expose PushManager for the active service worker.');
   const subscription = await getOrCreatePushSubscription(activeRegistration.pushManager, publicKey);
   const json = subscription.toJSON();
   if (!json.endpoint || !json.keys?.p256dh || !json.keys?.auth) throw new Error('The browser returned an incomplete push subscription.');
   await registerPushSubscriptionFn({ data: {
    endpoint: json.endpoint, expirationTime: json.expirationTime,
    keys: { p256dh: json.keys.p256dh, auth: json.keys.auth },
    deviceLabel: /iPhone|iPad/.test(navigator.userAgent) ? 'Apple device' : /Android/.test(navigator.userAgent) ? 'Android device' : 'Desktop browser',
    platform: platformName(), browser: browserName(),
   } });
   await refetch();
   if (allowPermissionPrompt) toast.success('This device is registered for Zitro Market notifications.');
  } catch (error) {
   console.error('[Zitro Push] Device registration/synchronization failed', {
    userId: user.id, permission: typeof Notification !== 'undefined' ? Notification.permission : 'unsupported',
    serviceWorkerSupported: 'serviceWorker' in navigator, pushManagerSupported: 'PushManager' in window, error,
   });
   if (allowPermissionPrompt) toast.error(error instanceof Error ? error.message : 'Could not enable notifications.');
  } finally { syncInFlight.current = false; }
 }, [user?.id, supported, refetch]);

 useEffect(() => {
  if (!user?.id || !supported) return;
  const refresh = () => {
   if (document.visibilityState === 'visible' && Notification.permission === 'granted') void syncDevice(false);
  };
  const onMessage = (event: MessageEvent) => {
   if (event.data?.type === 'ZITRO_PUSH_SUBSCRIPTION_CHANGED') void syncDevice(false);
  };
  document.addEventListener('visibilitychange', refresh);
  window.addEventListener('pageshow', refresh);
  navigator.serviceWorker.addEventListener('message', onMessage);
  return () => {
   document.removeEventListener('visibilitychange', refresh);
   window.removeEventListener('pageshow', refresh);
   navigator.serviceWorker.removeEventListener('message', onMessage);
  };
 }, [user?.id, supported, syncDevice]);

 const enable = async () => {
  if (busy) return;
  setBusy(true);
  try { await syncDevice(true); }
  finally { setBusy(false); }
 };

 const sendTest = async () => {
  setBusy(true);
  try { await sendPushTestNotificationFn(); toast.success('Test notification queued. Keep this device online and allow up to two minutes for the scheduled dispatcher.'); }
  catch (error) { toast.error(error instanceof Error ? error.message : 'Could not queue a test notification.'); }
  finally { setBusy(false); }
 };

 const revoke = async (id: string) => {
  try {
   await revokePushDeviceFn({ data: { id } });
   await qc.invalidateQueries({ queryKey: ['push-devices', user?.id] });
   toast.success('Device removed.');
  } catch (error) { toast.error(error instanceof Error ? error.message : 'Could not remove device.'); }
 };

 if (!user) return null;
 return <section className="rounded-2xl border bg-card p-5 space-y-4">
  <div className="flex items-center gap-2"><BellRing className="size-4 text-primary"/><div>
   <h2 className="font-display text-base font-extrabold">Phone &amp; Device Notifications</h2>
   <p className="text-xs text-muted-foreground">Receive important Zitro Market updates even when the app is closed.</p>
  </div></div>
  {!supported ? <p className="text-sm text-muted-foreground">This browser does not support Web Push. Try a supported browser. On iPhone/iPad, add Zitro Market to your Home Screen and open it there.</p> :
   <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border bg-background/60 p-3">
    <div className="flex items-center gap-2 text-sm"><ShieldCheck className="size-4 text-primary"/><span>{permission === 'granted' ? 'Browser permission granted' : permission === 'denied' ? 'Permission blocked in browser settings' : 'Permission has not been requested'}</span></div>
    <Button size="sm" onClick={() => void enable()} disabled={busy || permission === 'denied'}>{busy ? 'Enabling…' : <><BellRing className="mr-2 size-4"/>Enable on this device</>}</Button>
   </div>}
  <div className="space-y-3 rounded-xl border bg-background/60 p-3">
   <div className="flex items-center justify-between gap-3"><div><p className="text-sm font-semibold">Push notifications</p><p className="text-xs text-muted-foreground">Allow marketplace activity and account updates on this device.</p></div><Switch checked={prefs?.push_enabled !== false} onCheckedChange={value=>void savePreference({pushEnabled:value})}/></div>
   <div className="flex items-center justify-between gap-3"><div><p className="text-sm font-semibold">Subscription updates</p><p className="text-xs text-muted-foreground">Renewals, expirations and important plan changes.</p></div><Switch checked={prefs?.subscription_updates_enabled !== false} onCheckedChange={value=>void savePreference({subscriptionUpdatesEnabled:value})}/></div>
   <div className="flex items-center justify-between gap-3"><div><p className="text-sm font-semibold">Business enquiries &amp; service requests</p><p className="text-xs text-muted-foreground">Customer enquiries and new service requests.</p></div><Switch checked={prefs?.business_enquiries_enabled !== false} onCheckedChange={value=>void savePreference({businessEnquiriesEnabled:value})}/></div>
   <div className="flex items-center justify-between gap-3"><div><p className="text-sm font-semibold">Orders</p><p className="text-xs text-muted-foreground">New orders and important order status changes.</p></div><Switch checked={prefs?.orders_enabled !== false} onCheckedChange={value=>void savePreference({ordersEnabled:value})}/></div>
   <div className="flex items-center justify-between gap-3"><div><p className="text-sm font-semibold">Product recommendations &amp; offers</p><p className="text-xs text-muted-foreground">Optional product updates, marketplace announcements and special offers. This is a separate, explicit marketing choice; enabling it does not grant browser permission or register a device. Critical account and security alerts remain separate.</p></div><Switch checked={prefs?.marketing_enabled === true} onCheckedChange={value=>void savePreference({marketingEnabled:value})}/></div>
  </div>
  {prefs?.marketing_enabled===true && !devices.some((device:any)=>device.is_active) && <p role="status" className="rounded-lg border border-amber-500/30 bg-amber-500/5 p-3 text-xs text-amber-700 dark:text-amber-400">Marketing consent is saved, but this account is not campaign-ready yet. Enable notifications on this device and confirm that it appears under Registered devices.</p>}
  {prefs?.marketing_enabled!==true && <p className="text-xs text-muted-foreground">To receive promotional campaigns, turn on Product recommendations &amp; offers, enable Push notifications, and register at least one active device. Existing choices are never changed automatically.</p>}
  <div className="rounded-xl border bg-background/60 p-3 space-y-3"><div><p className="text-sm font-semibold">Relevant location</p><p className="text-xs text-muted-foreground">Choose a country, region and city to personalize nearby discovery and location-relevant offers. This saves canonical location IDs; precise GPS is not requested.</p></div><LocationSelector allowPartial value={preferredLocation} onChange={setPreferredLocation}/><div className="grid gap-2 sm:grid-cols-2"><div><label className="mb-1 block text-xs font-semibold">Product interests</label><select multiple size={4} className="w-full rounded-md border bg-background p-2 text-xs" value={categoryInterests} onChange={e=>setCategoryInterests(Array.from(e.target.selectedOptions).map(o=>o.value))}>{taxonomy?.categories.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></div><div><label className="mb-1 block text-xs font-semibold">Business interests</label><select multiple size={4} className="w-full rounded-md border bg-background p-2 text-xs" value={nicheInterests} onChange={e=>setNicheInterests(Array.from(e.target.selectedOptions).map(o=>o.value))}>{taxonomy?.niches.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></div></div><Button size="sm" variant="outline" onClick={()=>void updatePushMarketingPreferencesFn({data:{preferredCountry:preferredLocation.country || null,preferredRegionId:preferredLocation.region || null,preferredCityId:preferredLocation.city || null,interestedCategoryIds:categoryInterests,interestedNicheIds:nicheInterests}}).then(()=>{void refetchPrefs();toast.success('Location and interest preferences saved.');}).catch((error)=>toast.error(error instanceof Error?error.message:'Could not save preferences.'))}>Save targeting preferences</Button></div>
  {devices.length > 0 && <div className="space-y-2"><div className="flex flex-wrap items-center justify-between gap-2"><p className="text-xs font-bold uppercase tracking-wide text-muted-foreground">Registered devices</p><Button size="sm" variant="outline" disabled={busy} onClick={()=>void sendTest()}><RefreshCw className="mr-2 size-3.5"/>Send test notification</Button></div>
   {devices.map((device: any) => <div key={device.id} className="flex items-center justify-between gap-3 rounded-xl border p-3">
    <div className="flex min-w-0 items-center gap-2"><MonitorSmartphone className="size-4 shrink-0 text-muted-foreground"/><div className="min-w-0"><p className="truncate text-sm font-semibold">{device.device_label || device.browser || 'Browser device'}</p><p className="text-[11px] text-muted-foreground">{device.platform || 'Device'} · Last active {new Date(device.last_seen_at).toLocaleDateString()}</p></div></div>
    <Button size="icon" variant="ghost" aria-label="Remove device" onClick={() => void revoke(device.id)}><Trash2 className="size-4"/></Button>
   </div>)}
  </div>}
  {permission === 'denied' && <p className="text-xs text-muted-foreground">To enable later, open your browser's site settings for zitromarket.com and allow notifications.</p>}
  {typeof navigator !== 'undefined' && /iPhone|iPad|iPod/.test(navigator.userAgent) && <p className="text-xs text-muted-foreground">iPhone/iPad: first use Share → Add to Home Screen, then launch Zitro Market from its Home Screen icon and enable notifications here.</p>}
 </section>;
}

/**
 * Silent account-wide registration repair. This runs at the application root so
 * existing signed-in users are synchronized on any page, not only Settings.
 * It never prompts: the user must have already granted browser permission.
 */
export function PushNotificationAutoSync() {
 const { user, loading } = useAuth();
 const activeUser = useRef('');
 useEffect(() => {
  if (loading || !user?.id || !('serviceWorker' in navigator) || !('PushManager' in window) || !('Notification' in window)) return;
  if (Notification.permission !== 'granted') return;
  if (/iPhone|iPad|iPod/.test(navigator.userAgent)) {
   const installed = window.matchMedia('(display-mode: standalone)').matches || (navigator as Navigator & { standalone?: boolean }).standalone === true;
   if (!installed) return;
  }
  let cancelled = false;
  const synchronize = async () => {
   if (activeUser.current === user.id) return;
   activeUser.current = user.id;
   try {
    const { publicKey } = await getPushPublicKeyFn();
    if (!publicKey) throw new Error('VAPID public key missing');
    await navigator.serviceWorker.register('/sw.js', { scope: '/' });
    const registration = await navigator.serviceWorker.ready;
    if (!registration.active) throw new Error('Service worker is not active');
    const subscription = await getOrCreatePushSubscription(registration.pushManager, publicKey);
    const json = subscription.toJSON();
    if (!json.endpoint || !json.keys?.p256dh || !json.keys?.auth) throw new Error('Incomplete browser subscription');
    if (cancelled) return;
    await registerPushSubscriptionFn({ data: {
     endpoint: json.endpoint, expirationTime: json.expirationTime,
     keys: { p256dh: json.keys.p256dh, auth: json.keys.auth },
     deviceLabel: /iPhone|iPad/.test(navigator.userAgent) ? 'Apple device' : /Android/.test(navigator.userAgent) ? 'Android device' : 'Desktop browser',
     platform: platformName(), browser: browserName(),
    } });
   } catch (error) {
    activeUser.current = '';
    console.error('[Zitro Push] Automatic device sync failed', { userId: user.id, permission: Notification.permission, error });
   }
  };
  void synchronize();
  const retry = () => {
   if (document.visibilityState === 'visible') { activeUser.current = ''; void synchronize(); }
  };
  document.addEventListener('visibilitychange', retry);
  window.addEventListener('pageshow', retry);
  return () => {
   cancelled = true;
   document.removeEventListener('visibilitychange', retry);
   window.removeEventListener('pageshow', retry);
  };
 }, [user?.id, loading]);
 return null;
}

/** Two-minute, consent-first notification onboarding for every authenticated account. */
export function PushNotificationOnboarding() {
 const { user, loading } = useAuth();
 const [open, setOpen] = useState(false);
 const [busy, setBusy] = useState(false);
 const [error, setError] = useState('');
 const onboardingTimer = useRef<number | null>(null);
 const [state, setState] = useState<'unsupported'|'permission_required'|'permission_denied'|'service_worker_pending'|'subscription_pending'|'synchronization_pending'|'active'|'expired'|'error'>('unsupported');
 useEffect(() => {
  if (loading || !user?.id) { setOpen(false); return; }
  const supported = 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  if (!supported) { setState('unsupported'); return; }
  let cancelled = false;
  const syncGranted = async () => {
   try {
    setState('service_worker_pending');
    const { publicKey } = await getPushPublicKeyFn();
    if (!publicKey) throw new Error('Push notification keys are not configured.');
    await navigator.serviceWorker.register('/sw.js', { scope: '/' });
    const registration = await navigator.serviceWorker.ready;
    if (!registration.active) throw new Error('The Zitro service worker is not active yet.');
    setState('subscription_pending');
    let subscription = await registration.pushManager.getSubscription();
    if (!subscription) subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: decodeKey(publicKey) as BufferSource });
    const json = subscription.toJSON();
    if (!json.endpoint || !json.keys?.p256dh || !json.keys?.auth) throw new Error('The browser returned an incomplete subscription.');
    setState('synchronization_pending');
    await registerPushSubscriptionFn({ data: {
     endpoint: json.endpoint, expirationTime: json.expirationTime,
     keys: { p256dh: json.keys.p256dh, auth: json.keys.auth },
     deviceLabel: /iPhone|iPad/.test(navigator.userAgent) ? 'Apple device' : /Android/.test(navigator.userAgent) ? 'Android device' : 'Desktop browser',
     platform: platformName(), browser: browserName(),
    } });
    const saved = await listPushDevicesFn();
    if (!saved.some((device: any) => device.is_active)) throw new Error('The server did not confirm an active registered device.');
    if (!cancelled) { setState('active'); setError(''); setOpen(false); }
   } catch (e) {
    if (!cancelled) { setState('error'); setError(e instanceof Error ? e.message : 'Device registration failed.'); }
    console.error('[Zitro Push Onboarding] registration failed', { userId:user.id, permission:Notification.permission, error:e });
    toast.error('Could not restore Zitro Market notifications', { description: e instanceof Error ? e.message : 'Open Settings → Phone & Device Notifications to retry.' });
   }
  };
  const permission = Notification.permission;
  if (permission === 'granted') {
   setState('subscription_pending');
   void syncGranted();
  } else if (permission === 'denied') {
   setState('permission_denied');
  } else {
   setState('permission_required');
   const key = 'zitro-push-onboarding-dismissed:' + user.id;
   const dismissedAt = Number(localStorage.getItem(key) || 0);
   const remaining = Math.max(0, 14 * 24 * 60 * 60 * 1000 - (Date.now() - dismissedAt));
   const timer = window.setTimeout(() => {
    const elapsed = Date.now() - dismissedAt;
    if (!cancelled && Notification.permission === 'default' && elapsed >= 14 * 24 * 60 * 60 * 1000) setOpen(true);
   }, dismissedAt ? remaining : 120000);
   onboardingTimer.current = timer;
   return () => { cancelled = true; window.clearTimeout(timer); if (onboardingTimer.current === timer) onboardingTimer.current = null; };
  }
  return () => { cancelled = true; };
 }, [user?.id, loading]);
 const dismiss = () => {
  if (onboardingTimer.current !== null) { window.clearTimeout(onboardingTimer.current); onboardingTimer.current = null; }
  if (user?.id) localStorage.setItem('zitro-push-onboarding-dismissed:' + user.id, String(Date.now()));
  setOpen(false);
 };
 const enable = async () => {
  if (busy || !user?.id) return;
  setBusy(true); setError('');
  try {
   if (Notification.permission === 'denied') throw new Error('Notifications are blocked. Open Chrome site settings for zitromarket.com and allow notifications.');
   if (Notification.permission !== 'granted') {
    const permission = await Notification.requestPermission();
    if (permission !== 'granted') { setState(permission === 'denied' ? 'permission_denied' : 'permission_required'); throw new Error(permission === 'denied' ? 'Notifications were blocked. You can enable them later in browser settings.' : 'Notification permission was not granted.'); }
   }
   setState('service_worker_pending');
   const { publicKey } = await getPushPublicKeyFn();
   if (!publicKey) throw new Error('Push notification keys are not configured.');
   await navigator.serviceWorker.register('/sw.js', { scope: '/' });
   const registration = await navigator.serviceWorker.ready;
   if (!registration.active) throw new Error('The service worker is not active.');
   setState('subscription_pending');
   const subscription = await getOrCreatePushSubscription(registration.pushManager, publicKey);
   const json = subscription.toJSON();
   if (!json.endpoint || !json.keys?.p256dh || !json.keys?.auth) throw new Error('The browser returned an incomplete subscription.');
   setState('synchronization_pending');
   await registerPushSubscriptionFn({ data:{endpoint:json.endpoint,expirationTime:json.expirationTime,keys:{p256dh:json.keys.p256dh,auth:json.keys.auth},deviceLabel:/Android/.test(navigator.userAgent)?'Android device':'Browser device',platform:platformName(),browser:browserName()} });
   const saved = await listPushDevicesFn();
   if (!saved.some((device:any)=>device.is_active)) throw new Error('Supabase did not confirm an active device registration.');
   setState('active'); setOpen(false);
   if (onboardingTimer.current !== null) { window.clearTimeout(onboardingTimer.current); onboardingTimer.current = null; }
   localStorage.removeItem('zitro-push-onboarding-dismissed:' + user.id);
   toast.success('Zitro Market notifications are active on this device.');
  } catch (e) {
   setState('error'); setError(e instanceof Error?e.message:'Unable to enable notifications.');
  } finally { setBusy(false); }
 };
 if (!open || !user) return null;
 return <div className="fixed inset-0 z-[100] flex items-center justify-center bg-black/65 p-4" role="presentation">
  <section role="dialog" aria-modal="true" aria-labelledby="zitro-push-title" className="w-full max-w-sm rounded-3xl border bg-card p-6 shadow-2xl">
   <div className="mx-auto mb-4 grid size-14 place-items-center rounded-2xl bg-primary/10"><BellRing className="size-7 text-primary"/></div>
   <h2 id="zitro-push-title" className="text-center font-display text-xl font-extrabold">Stay connected to Zitro Market</h2>
   <p className="mt-2 text-center text-sm text-muted-foreground">Get important marketplace updates, relevant activity, account alerts and announcements—even when Zitro Market is closed.</p>
   <ul className="my-4 space-y-2 text-sm text-muted-foreground"><li>• Important marketplace updates</li><li>• Relevant product and service activity</li><li>• Account and security notifications</li></ul>
   {error && <p role="alert" className="mb-3 rounded-lg bg-destructive/10 p-3 text-xs text-destructive">{error}</p>}
   <Button className="w-full" onClick={()=>void enable()} disabled={busy}>{busy?'Activating…':'Enable Notifications'}</Button>
   <Button className="mt-2 w-full" variant="ghost" onClick={dismiss} disabled={busy}>Not Now</Button>
   <p className="mt-3 text-center text-[11px] text-muted-foreground">You can change notification preferences anytime in Settings.</p>
  </section>
 </div>;
}

/**
 * One PWA installation signal source for the whole app. "unknown" is deliberate:
 * browsers do not expose a universal way to detect an installed PWA from a tab.
 */
export function PwaInstallStateManager() {
 useEffect(() => {
  type InstallState = 'installed'|'installable'|'unavailable'|'unknown';
  let deferred: any = null;
  let installedEvent = false;
  const standalone = () => window.matchMedia('(display-mode: standalone)').matches ||
   window.matchMedia('(display-mode: fullscreen)').matches ||
   window.matchMedia('(display-mode: minimal-ui)').matches ||
   (navigator as Navigator & { standalone?: boolean }).standalone === true;
  const publish = async () => {
   let state: InstallState = standalone() || installedEvent ? 'installed' : deferred ? 'installable' : 'unknown';
   if (state !== 'installed' && 'getInstalledRelatedApps' in navigator) {
    try {
     const apps = await (navigator as Navigator & { getInstalledRelatedApps?: () => Promise<Array<{id?:string;url?:string}>> }).getInstalledRelatedApps?.();
     if (apps?.some(app => app.url?.startsWith(window.location.origin) || app.id?.toLowerCase().includes('zitro'))) state = 'installed';
    } catch { /* unsupported/blocked: preserve an honest unknown state */ }
   }
   if (state === 'unknown' && !('onbeforeinstallprompt' in window)) state = 'unavailable';
   (window as any).__ZITRO_PWA_INSTALL_STATE = state;
   window.dispatchEvent(new CustomEvent('zitro:pwa-install-state', { detail: { state, canPrompt: !!deferred && state !== 'installed' } }));
  };
  const onBeforeInstall = (event: Event) => {
   if (standalone()) { event.preventDefault(); return; }
   event.preventDefault();
   deferred = event;
   void publish();
  };
  const onInstalled = () => { installedEvent = true; deferred = null; void publish(); };
  const media = window.matchMedia('(display-mode: standalone)');
  media.addEventListener?.('change', () => void publish());
  window.addEventListener('beforeinstallprompt', onBeforeInstall);
  window.addEventListener('appinstalled', onInstalled);
  void publish();
  return () => {
   window.removeEventListener('beforeinstallprompt', onBeforeInstall);
   window.removeEventListener('appinstalled', onInstalled);
  };
 }, []);
 return null;
}
