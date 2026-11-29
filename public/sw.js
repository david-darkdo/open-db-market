// Zitro Market root-scoped PWA service worker with reliable background Web Push.
const CACHE_NAME = 'zitro-shell-v4';
const DIAGNOSTICS_PATH = '/api/push-diagnostics';
const ALLOWED_PATHS = new Set(['/', '/activity', '/settings', '/wallet', '/cart', '/search', '/services', '/subscription', '/support', '/referrals', '/saved', '/map', '/profile']);

self.addEventListener('install', (event) => {
  event.waitUntil((async () => { await self.skipWaiting(); })());
});
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter((key) => key.startsWith('zitro-') && key !== CACHE_NAME).map((key) => caches.delete(key)));
    await self.clients.claim();
  })());
});
self.addEventListener('message', (event) => {
  if (event.data?.type === 'ZITRO_SKIP_WAITING') self.skipWaiting();
});
self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  if (url.origin !== self.location.origin) return;
  event.respondWith(fetch(event.request).catch(() => caches.match(event.request)));
});

function safeDestination(value) {
  try {
    const u = new URL(typeof value === 'string' ? value : '/', self.location.origin);
    if (u.origin !== self.location.origin) return '/';
    const p = u.pathname;
    const allowed = ALLOWED_PATHS.has(p) ||
      /^\/(p|s|service)\/[A-Za-z0-9._~-]+$/.test(p) ||
      /^\/c\/[A-Za-z0-9._~-]+(?:\/[A-Za-z0-9._~-]+)?$/.test(p) ||
      /^\/conversation\/[A-Za-z0-9._~-]+\/[A-Za-z0-9._~-]+$/.test(p);
    return allowed ? p + u.search + u.hash : '/';
  } catch { return '/'; }
}
function safeAsset(value, fallback) {
  if (typeof value !== 'string' || !value.startsWith('/') || value.startsWith('//')) return fallback;
  try { const u = new URL(value, self.location.origin); return u.origin === self.location.origin ? u.pathname : fallback; } catch { return fallback; }
}
function report(type, notificationId, extra = {}) {
  const body = JSON.stringify({
    event: type,
    notificationId: /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(notificationId || '') ? notificationId : null,
    detail: extra.detail || undefined,
    at: Date.now()
  });
  return fetch(DIAGNOSTICS_PATH, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body, credentials: 'omit', cache: 'no-store', keepalive: true
  }).catch((error) => { console.warn('[Zitro Push] diagnostics unavailable', error?.message || error); });
}
self.addEventListener('push', (event) => {
  const task = (async () => {
    let payload = {};
    try {
      if (event.data) {
        const raw = event.data.text();
        try { payload = JSON.parse(raw); }
        catch { payload = { body: raw }; }
      }
    } catch (error) {
      console.warn('[Zitro Push] payload parsing failed', error);
    }
    if (!payload || typeof payload !== 'object' || Array.isArray(payload)) payload = {};
    const id = typeof payload.notificationId === 'string' ? payload.notificationId : null;
    const title = (typeof payload.title === 'string' && payload.title.trim() ? payload.title : 'Zitro Market').slice(0, 80);
    const options = {
      body: (typeof payload.body === 'string' && payload.body.trim() ? payload.body : 'You have a new update on Zitro Market.').slice(0, 180),
      // The installed PWA/browser supplies the single app identity icon.
      // Do not set `icon` here: Android can render it as a second logo inside the card.
      badge: '/notification-icon-v2.png',
      tag: (typeof payload.tag === 'string' ? payload.tag : id || 'zitro-update').slice(0, 100),
      renotify: false,
      data: { url: safeDestination(payload.url || payload.action_url), notificationId: id },
      timestamp: Number.isFinite(Number(payload.timestamp)) ? Number(payload.timestamp) : Date.now()
    };
    if (typeof payload.image === 'string') options.image = safeAsset(payload.image, undefined);
    // Display is attempted before telemetry and is never gated by telemetry success.
    const receipt = report('push_received', id);
    const attempted = report('notification_show_attempted', id);
    const display = self.registration.showNotification(title, options);
    try {
      await display;
      await Promise.allSettled([report('notification_show_succeeded', id), receipt, attempted]);
    } catch (error) {
      console.error('[Zitro Push] showNotification failed', error);
      await Promise.allSettled([report('notification_show_failed', id, { detail: String(error?.name || 'DisplayError').slice(0, 80) }), receipt, attempted]);
      throw error;
    }
  })();
  event.waitUntil(task);
});
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const id = event.notification.data?.notificationId;
  const target = safeDestination(event.notification.data?.url);
  event.waitUntil((async () => {
    const telemetry = report('notification_clicked', id);
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      if (new URL(client.url).origin !== self.location.origin) continue;
      if ('navigate' in client) await client.navigate(target);
      await client.focus();
      await telemetry;
      return;
    }
    await self.clients.openWindow(target);
    await telemetry;
  })());
});
self.addEventListener('pushsubscriptionchange', (event) => {
  event.waitUntil((async () => {
    try {
      let subscription = event.newSubscription || await self.registration.pushManager.getSubscription();
      if (!subscription && event.oldSubscription) {
        // Do not silently create a subscription outside the authenticated app lifecycle.
        const clients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
        for (const client of clients) client.postMessage({ type: 'ZITRO_PUSH_SUBSCRIPTION_CHANGED' });
        return;
      }
      const clients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      for (const client of clients) client.postMessage({ type: 'ZITRO_PUSH_SUBSCRIPTION_CHANGED' });
    } catch (error) { console.error('[Zitro Push] subscription change handler failed', error); }
  })());
});
