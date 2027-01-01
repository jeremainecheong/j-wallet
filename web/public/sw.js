// The wallet's service worker. It makes the app open at once and stay honest without a connection.
//
// It shows notifications too, in the words jwallet sent, and keeps nothing of them.
//
// It keeps two things, neither of them private: the wallet page as it looks before anyone's money is on it, and the
// code and fonts that page needs. It never keeps an answer about money, and never holds a payment to send later.
// A changed offline.html needs the next number here, or whoever has the app keeps the old one.
const PAGE = "jw-page-2";
const FILES = "jw-files-1";
const WALLET = "/wallet";
const OFFLINE = "/offline.html";
// How long a fresh page may take before the kept one opens instead.
const PATIENCE_MS = 300;

self.addEventListener("install", (event) => {
  event.waitUntil(
    (async () => {
      const page = await caches.open(PAGE);
      await page.add(new Request(OFFLINE, { cache: "reload" }));
      const wallet = await fetch(WALLET);
      if (isPage(wallet)) await keep(wallet);
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) if (name.startsWith("jw-") && name !== PAGE && name !== FILES) await caches.delete(name);
      await self.registration.navigationPreload?.enable();
      await self.clients.claim();
    })(),
  );
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname.startsWith("/_next/static/")) event.respondWith(file(request));
  else if (request.mode === "navigate") event.respondWith(url.pathname === WALLET ? walletPage(event) : page(event));
});

const isPage = (response) => response.ok && !response.redirected && (response.headers.get("content-type") ?? "").startsWith("text/html");

async function fromNetwork(event) {
  return (await event.preloadResponse) ?? fetch(event.request);
}

// Any page but the wallet needs a connection. Without one, say so, and that nothing was paid from here.
async function page(event) {
  try {
    return await fromNetwork(event);
  } catch {
    return (await caches.match(OFFLINE)) ?? Response.error();
  }
}

// The newest wallet page if it comes quickly, else the kept one, while the newest is kept for next time.
async function walletPage(event) {
  const kept = await caches.match(WALLET, { cacheName: PAGE });
  const fresh = fromNetwork(event);
  event.waitUntil(
    fresh
      .then((response) => (isPage(response) ? keep(response.clone()) : undefined))
      .catch(() => {}),
  );
  if (!kept) return fresh.catch(async () => (await caches.match(OFFLINE)) ?? Response.error());
  const late = new Promise((resolve) => setTimeout(resolve, PATIENCE_MS, kept));
  const usable = fresh.then((response) => (response.status < 500 ? response : kept)).catch(() => kept);
  return Promise.race([usable, late]);
}

// Built files never change under their name.
async function file(request) {
  const kept = await caches.match(request, { cacheName: FILES });
  if (kept) return kept;
  const response = await fetch(request);
  if (response.ok) {
    const copy = response.clone();
    caches
      .open(FILES)
      .then((files) => files.put(request, copy))
      .catch(() => {}); // A full disk only costs speed.
  }
  return response;
}

// Keeps the page together with every file it names, so it can open on its own. When a new version of the app names other
// files, the old version's go.
async function keep(response) {
  const html = await response.clone().text();
  const named = new Set([...html.matchAll(/\/_next\/static\/[^"'\\\s<>)]+/g)].map(([path]) => path));
  const page = await caches.open(PAGE);
  const files = await caches.open(FILES);
  const before = await page.match(WALLET);
  const missing = [];
  for (const path of named) if (!(await files.match(path))) missing.push(path);
  await Promise.all(missing.map((path) => files.add(path)));
  await page.put(WALLET, response);
  if (before && missing.length > 0) {
    for (const request of await files.keys()) {
      const { pathname, search } = new URL(request.url);
      if (!named.has(pathname + search) && !named.has(pathname)) await files.delete(request);
    }
  }
}

// The words are ours (ruby/mailer, Push::Notifications): no amounts or names unless the owner of this device asked for
// them. A browser takes the permission away from a page that receives something and shows nothing, so there is always
// something to show. Newer Safari can read the same message without this file.
self.addEventListener("push", (event) => {
  let told = {};
  try {
    told = event.data?.json().notification ?? {};
  } catch {
    // Not from us, or cut short.
  }
  event.waitUntil(notify(told));
});

async function notify({ title = "jwallet", body = "Open jwallet to see what is new.", tag, navigate = "/" }) {
  await self.registration.showNotification(title, {
    body,
    // The same tag takes the older one's place, and still makes itself heard.
    ...(tag ? { tag, renotify: true } : {}),
    icon: "/brand/icon-192.png",
    badge: "/brand/badge-96.png",
    data: { url: navigate },
  });
  const shown = await self.registration.getNotifications();
  await self.navigator.setAppBadge?.(shown.length);
}

// Opens what it is about. A window that shows something else is left alone: someone may be paying in it.
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const wanted = new URL(event.notification.data?.url ?? "/", self.location.origin);
  const url = wanted.origin === self.location.origin ? wanted.href : self.location.origin;
  event.waitUntil(
    (async () => {
      const open = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
      const there = open.find((client) => client.url === url);
      return there ? there.focus() : self.clients.openWindow(url);
    })(),
  );
});
