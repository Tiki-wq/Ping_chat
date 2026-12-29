// Shows Ping's notifications while Ping is closed.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

// Safari takes the permission away if a push shows nothing.
const isSafari = /^((?!chrome|android|crios|fxios).)*safari/i.test(navigator.userAgent);

// Written by Ping on this device: names you gave to people, and hidden chats.
async function settings() {
  try {
    const saved = await caches.match('/push/settings');
    return saved ? await saved.json() : {};
  } catch (_) {
    return {};
  }
}

const windows = () =>
  self.clients.matchAll({ type: 'window', includeUncontrolled: true });

self.addEventListener('push', (event) => event.waitUntil(show(event)));

async function show(event) {
  let push;
  try {
    push = event.data.json();
  } catch (_) {
    push = { type: 'message', name: 'Ping', text: 'New message', chat: '' };
  }
  const { names = {}, hidden = [] } = await settings();
  const isCall = push.type === 'call';
  const name = names[push.from] || push.name;
  let title = push.group || name;
  let body = push.group ? `${name}: ${push.text}` : push.text;
  if (hidden.includes(push.chat)) {
    title = 'Ping';
    body = isCall ? 'Incoming call' : 'New message';
  }

  const isOpen = (await windows()).some((w) => w.visibilityState === 'visible');
  if (isOpen && !isSafari) return; // Ping itself shows it.

  // A missed call takes the place of the ringing one.
  const ringing = `call ${push.chat}`;
  if (!isCall) {
    const old = await self.registration.getNotifications({ tag: ringing });
    old.forEach((n) => n.close());
  }
  const tag = isCall ? ringing : `chat ${push.chat}`;
  await self.registration.showNotification(title, {
    body,
    tag,
    renotify: true,
    icon: '/icons/Icon-192.png',
    data: { chat: push.chat, isCall },
    requireInteraction: isCall,
    vibrate: isCall ? [600, 300, 600, 300, 600, 300, 600] : [200],
  });
  if (isOpen) {
    const shown = await self.registration.getNotifications({ tag });
    shown.forEach((n) => n.close());
  }
}

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const { chat, isCall } = event.notification.data || {};
  event.waitUntil((async () => {
    // A call rings by itself once Ping is open.
    const open = isCall ? '' : chat || '';
    const [ping] = await windows();
    if (ping) {
      ping.postMessage({ openChat: open });
      return ping.focus();
    }
    return self.clients.openWindow(open ? `/?chat=${encodeURIComponent(open)}` : '/');
  })());
});
