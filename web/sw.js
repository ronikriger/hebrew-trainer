// Offline support for the Hebrew trainer.
// The page itself is fetched from the network first, so updates arrive as soon as you're online;
// everything else (icons, fonts) comes from the cache and refreshes in the background.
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
    event.respondWith(
      fetch(req)
        .then((res) => {
          const copy = res.clone();
          caches.open(CACHE).then((c) => c.put('./index.html', copy));
          return res;
        })
        .catch(() => caches.match('./index.html'))
    );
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
          caches.open(CACHE).then(async (c) => {
            for (const k of await c.keys()) if (new URL(k.url).pathname.endsWith('/' + file) && k.url !== req.url) await c.delete(k);
            await c.put(req, copy);
          });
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
