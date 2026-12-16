// Offline support for the Hebrew trainer.
// The page itself is fetched from the network first, so updates arrive as soon as you're online. On a slow
// connection the saved copy opens after 3 seconds and the new version finishes downloading for the next launch,
// word list and sentences included, so an update never shows a blank screen.
// Everything else (icons, fonts) comes from the cache and refreshes in the background.
// Keep the CACHE name unless old files must go: renaming it also drops the saved word list.
const CACHE = 'hebrew-trainer-v4';
const CORE = ['./', './index.html', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png', './icons/apple-touch-icon.png'];
const FONTS = 'https://fonts.googleapis.com/css2?family=Frank+Ruhl+Libre:wght@500;700&family=Rubik:wght@400;500;600;700&display=swap';

// The first visit loads the fonts before this worker is running, so save them now as well:
// the stylesheet plus its Hebrew and Latin font files. If this fails, the app still works offline.
async function saveFonts(c) {
  try {
    const res = await fetch(FONTS, { mode: 'cors' });
    if (!res.ok) return;
    const css = await res.clone().text();
    await c.put(FONTS, res);
    const urls = [];
    for (const block of css.split('/* ').slice(1)) {
      if (!/^(hebrew|latin) \*\//.test(block)) continue;
      const m = block.match(/url\((https:[^)]+)\)/);
      if (m) urls.push(m[1]);
    }
    await Promise.all(urls.map((u) => fetch(u, { mode: 'cors' }).then((r) => r.ok && c.put(u, r)).catch(() => {})));
  } catch (e) { /* offline or blocked: fonts are cached on the next visit instead */ }
}

const WAIT_MS = 3000;

// Keeps one copy of the word list and of the sentences: the newest.
async function keepNewest(c, req, res) {
  const file = new URL(req.url || req).pathname.split('/').pop();
  for (const k of await c.keys()) if (new URL(k.url).pathname.endsWith('/' + file) && k.url !== (req.url || req)) await c.delete(k);
  await c.put(req, res);
}

// The word list and sentences a newly downloaded page asks for, fetched now so its first launch is instant.
async function prefetchData(c, html) {
  for (const m of html.matchAll(/(?:words|sents)\.js\?v=[0-9a-f]+/g)) {
    const url = new URL(m[0], self.registration.scope).href;
    if (await c.match(url)) continue;
    try {
      const res = await fetch(url);
      if (res.ok) await keepNewest(c, url, res);
    } catch (e) { /* offline: fetched when the page asks for it */ }
  }
}

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll(CORE).then(() => saveFonts(c))).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  const sameOrigin = url.origin === self.location.origin;
  const isFont = url.hostname === 'fonts.googleapis.com' || url.hostname === 'fonts.gstatic.com';
  if (!sameOrigin && !isFont) return;

  if (req.mode === 'navigate') {
    const net = fetch(req).then(async (res) => {
      if (res && res.ok) {
        const page = res.clone(), text = res.clone();
        const c = await caches.open(CACHE);
        await c.put('./index.html', page);
        await prefetchData(c, await text.text());
      }
      return res;
    });
    event.waitUntil(net.catch(() => {}));
    event.respondWith((async () => {
      const saved = await caches.match('./index.html');
      if (!saved) return net.catch(() => Response.error());
      const slow = new Promise((resolve) => setTimeout(() => resolve(null), WAIT_MS));
      return (await Promise.race([net.catch(() => null), slow])) || saved;
    })());
    return;
  }

  // The word list and the example sentences: their URLs carry a content hash, so a cached copy is always the
  // right one. Keep only the newest copy of each.
  const file = url.pathname.split('/').pop();
  if (sameOrigin && (file === 'words.js' || file === 'sents.js')) {
    event.respondWith(
      caches.match(req).then((hit) => hit || fetch(req).then((res) => {
        if (res && res.ok) {
          const copy = res.clone();
          caches.open(CACHE).then((c) => keepNewest(c, req, copy));
        }
        return res;
      }))
    );
    return;
  }

  event.respondWith(
    caches.match(req, { ignoreVary: isFont }).then((hit) => {
      const fresh = fetch(req)
        .then((res) => {
          if (res && (res.ok || res.type === 'opaque')) {
            const copy = res.clone();
            caches.open(CACHE).then((c) => c.put(req, copy));
          }
          return res;
        })
        .catch(() => hit);
      return hit || fresh;
    })
  );
});
