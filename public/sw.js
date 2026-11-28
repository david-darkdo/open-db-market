// Zitro Market root-scoped PWA service worker with background Web Push.
const CACHE_NAME = 'openmarket-shell-v2';

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil(caches.keys().then((keys) =>
    Promise.all(keys.filter((key) => key !== CACHE_NAME).map((key) => caches.delete(key)))
  ).then(() => self.clients.claim()));
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  if (url.origin !== self.location.origin) return;
  event.respondWith(fetch(event.request).catch(() => caches.match(event.request)));
});

self.addEventListener('push', (event) => {
  let payload = {};
  try { payload = event.data ? event.data.json() : {}; } catch { payload = { body: event.data?.text?.() || '' }; }
  const title = String(payload.title || 'Zitro Market').slice(0, 80);
  const options = {
    body: String(payload.body || 'You have a new update on Zitro Market.').slice(0, 180),
    icon: payload.icon || '/icons/icon-192.png',
    badge: payload.badge || '/icons/icon-192.png',
    image: payload.image || undefined,
    tag: payload.tag || payload.notificationId || undefined,
    renotify: false,
    data: { url: safeDestination(payload.url || payload.action_url), notificationId: payload.notificationId || null },
    timestamp: payload.timestamp ? Number(payload.timestamp) : Date.now(),
  };
  event.waitUntil(self.registration.showNotification(title, options));
});

function safeDestination(value) {
  try {
    const url = new URL(value || '/activity', self.location.origin);
    return url.origin === self.location.origin ? url.pathname + url.search + url.hash : '/activity';
  } catch { return '/activity'; }
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const target = safeDestination(event.notification.data?.url);
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      if (new URL(client.url).origin !== self.location.origin) continue;
      if ('navigate' in client) await client.navigate(target);
      return client.focus();
    }
    return self.clients.openWindow(target);
  })());
});

self.addEventListener('pushsubscriptionchange', (event) => {
  // The next authenticated app session re-registers the browser's refreshed subscription.
  event.waitUntil(self.registration.pushManager.getSubscription().then((subscription) => {
    if (!subscription) return;
    return self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clients) => {
      clients.forEach((client) => client.postMessage({ type: 'ZITRO_PUSH_SUBSCRIPTION_CHANGED' }));
    });
  }));
});
